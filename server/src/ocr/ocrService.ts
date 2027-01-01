import type { FastifyBaseLogger } from 'fastify';
import { type Db, transaction } from '../db/database.js';
import type { FileStore } from '../files/fileStore.js';
import type { SyncRecord } from '../sync/merge.js';
import type { RecordStore } from '../sync/recordStore.js';
import type { OcrEngine, PdfTextExtractor } from '../tools/pdf.js';
import { NATIVE_TEXT_MIN_CHARS, nonSpaceLength, TEXT_LAYER_MIME, tsvToLines, type TextLayer, type TextLayerPage } from './textLayer.js';

/**
 * Most scanned pages one job recognises. Jobs run one at a time and a page takes seconds
 * to a minute on a Pi, so a PDF with tens of thousands of blank pages would hold the queue
 * for days; 2000 pages covers the thickest real books.
 */
export const MAX_OCR_PAGES = 2000;

/** Persisted job states. `failed` is a server addition to the states in SYNC.md. */
export type OcrJobStatus = 'queued' | 'running' | 'done' | 'not_needed' | 'failed';

/** A persisted OCR job. */
export interface OcrJob {
  /** Owner. */
  userId: string;
  /** sha256 of the source PDF. */
  hash: string;
  /** Current state. */
  status: OcrJobStatus;
  /** Pages processed so far. */
  pagesDone: number;
  /** Total pages, 0 until known. */
  pagesTotal: number;
  /** Hash of the produced text layer file, once done. */
  textLayerHash: string | null;
  /** Failure reason for `failed` jobs. */
  error: string | null;
}

interface JobRow {
  user_id: string;
  hash: string;
  status: OcrJobStatus;
  pages_done: number;
  pages_total: number;
  text_layer_hash: string | null;
  error: string | null;
}

/** Dependencies of {@link OcrService}; tools are injectable so tests can mock them. */
export interface OcrServiceDeps {
  /** Database handle. */
  db: Db;
  /** File storage. */
  files: FileStore;
  /** Record storage, used to stamp `textLayerHash` on books. */
  records: RecordStore;
  /** Native text extractor, `null` if poppler is missing. */
  pdfText: PdfTextExtractor | null;
  /** OCR engine, `null` if tesseract or pdftoppm is missing. */
  engine: OcrEngine | null;
  /** Tesseract language list. */
  langs: string;
  /** Logger. */
  log: FastifyBaseLogger;
}

/**
 * Persistent background queue that adds OCR text layers to scanned PDFs (SYNC.md §7).
 *
 * Jobs live in SQLite so they survive restarts; exactly one job runs at a time because
 * tesseract at 300 dpi already saturates a small host.
 */
export class OcrService {
  private worker: Promise<void> | null = null;
  private wanted = false;
  private stopped = false;
  private readonly abort = new AbortController();

  /**
   * @param deps - Database, storage and tools.
   */
  constructor(private readonly deps: OcrServiceDeps) {}

  /** True when both text extraction and OCR tools are available. */
  get available(): boolean {
    return this.deps.pdfText !== null && this.deps.engine !== null;
  }

  /**
   * Re-queues jobs interrupted by a shutdown and starts the worker.
   */
  start(): void {
    this.deps.db.prepare("UPDATE ocr_jobs SET status = 'queued', pages_done = 0 WHERE status = 'running'").run();
    this.kick();
  }

  /**
   * Stops the worker, aborting a running tool; the job is resumed on next start.
   */
  async stop(): Promise<void> {
    this.stopped = true;
    this.abort.abort();
    await this.worker;
  }

  /**
   * Resolves once the queue is empty (used by tests and shutdown).
   */
  async idle(): Promise<void> {
    while (this.worker) {
      await this.worker;
    }
  }

  /**
   * Loads a job.
   *
   * @param userId - Owner.
   * @param hash - Source PDF hash.
   * @returns The job or `null`.
   */
  get(userId: string, hash: string): OcrJob | null {
    const row = this.deps.db.prepare('SELECT * FROM ocr_jobs WHERE user_id = ? AND hash = ?').get(userId, hash) as JobRow | undefined;
    return row ? toJob(row) : null;
  }

  /**
   * Queues OCR for a PDF unless an up-to-date job exists.
   *
   * @param userId - Owner.
   * @param hash - Source PDF hash (file must exist).
   * @param force - Re-run even if the job is done or not needed.
   * @returns The job after queuing.
   */
  enqueue(userId: string, hash: string, force: boolean): OcrJob {
    const existing = this.get(userId, hash);
    const keep = existing && !force && existing.status !== 'failed';
    if (!keep) {
      const now = Date.now();
      this.deps.db
        .prepare(
          `INSERT INTO ocr_jobs (user_id, hash, status, pages_done, pages_total, text_layer_hash, error, created_at, updated_at)
           VALUES (?, ?, 'queued', 0, 0, NULL, NULL, ?, ?)
           ON CONFLICT(user_id, hash) DO UPDATE SET status = 'queued', pages_done = 0, pages_total = 0,
             text_layer_hash = NULL, error = NULL, created_at = excluded.created_at, updated_at = excluded.updated_at`,
        )
        .run(userId, hash, now, now);
      this.kick();
    }
    return this.get(userId, hash) as OcrJob;
  }

  /**
   * File listener: queues OCR for a freshly stored PDF (SYNC.md §7: automatic trigger).
   *
   * @param userId - Owner.
   * @param hash - Hash of the stored PDF.
   */
  onPdfStored(userId: string, hash: string): void {
    if (this.available) {
      this.enqueue(userId, hash, false);
    }
  }

  /**
   * Record observer: books synced after OCR finished still get the text layer.
   *
   * @param userId - Owner.
   * @param record - The changed record.
   */
  onRecordChanged(userId: string, record: SyncRecord): void {
    if (record.type !== 'book' || record.fields.deleted === true || typeof record.fields.fileHash !== 'string') {
      return;
    }
    const job = this.get(userId, record.fields.fileHash);
    if (job?.status === 'done' && job.textLayerHash && record.fields.textLayerHash !== job.textLayerHash) {
      this.deps.records.writeServerFields(userId, 'book', record.id, { textLayerHash: job.textLayerHash });
    }
  }

  private kick(): void {
    // Remembered even while a worker runs: a job queued after the worker's last empty
    // poll but before it finished would otherwise wait for the next trigger.
    this.wanted = true;
    if (this.worker || this.stopped || !this.available) {
      return;
    }
    // Deferred by one tick so the request that queued the job answers `queued` and is
    // not slowed down by the first synchronous steps of the job.
    this.worker = new Promise<void>((resolve) => setImmediate(resolve))
      .then(() => this.drain())
      .finally(() => {
        this.worker = null;
        if (this.wanted) {
          this.kick();
        }
      });
  }

  private async drain(): Promise<void> {
    while (!this.stopped) {
      this.wanted = false;
      const row = this.deps.db
        .prepare("SELECT * FROM ocr_jobs WHERE status = 'queued' ORDER BY created_at LIMIT 1")
        .get() as JobRow | undefined;
      if (!row) {
        return;
      }
      await this.process(toJob(row));
    }
  }

  private update(job: OcrJob, changes: Partial<Pick<OcrJob, 'status' | 'pagesDone' | 'pagesTotal' | 'textLayerHash' | 'error'>>): void {
    Object.assign(job, changes);
    this.deps.db
      .prepare(
        `UPDATE ocr_jobs SET status = ?, pages_done = ?, pages_total = ?, text_layer_hash = ?, error = ?, updated_at = ?
         WHERE user_id = ? AND hash = ?`,
      )
      .run(job.status, job.pagesDone, job.pagesTotal, job.textLayerHash, job.error, Date.now(), job.userId, job.hash);
  }

  private async process(job: OcrJob): Promise<void> {
    const { files, log } = this.deps;
    const pdfText = this.deps.pdfText as PdfTextExtractor;
    const engine = this.deps.engine as OcrEngine;
    const signal = this.abort.signal;
    let workDir: string | null = null;
    this.update(job, { status: 'running', pagesDone: 0, error: null });

    try {
      if (!files.get(job.userId, job.hash)) {
        throw new Error('Source file is missing');
      }
      workDir = await files.createWorkDir('-ocr');
      const pdfPath = files.pathOf(job.userId, job.hash);
      const texts = await pdfText.pageTexts(pdfPath, workDir, signal);
      const needsOcr = texts.map((text) => nonSpaceLength(text) < NATIVE_TEXT_MIN_CHARS);
      this.update(job, { pagesTotal: texts.length });

      if (!needsOcr.includes(true)) {
        this.update(job, { status: 'not_needed', pagesDone: texts.length });
        return;
      }
      const scanned = needsOcr.filter(Boolean).length;
      if (scanned > MAX_OCR_PAGES) {
        throw new Error(`The PDF has ${scanned} scanned pages; at most ${MAX_OCR_PAGES} are recognised`);
      }

      const engineName = await engine.version();
      const pages: TextLayerPage[] = [];
      let failures = 0;
      let attempts = 0;
      for (let index = 0; index < texts.length; index++) {
        if (this.stopped) {
          throw new Error('Server is shutting down');
        }
        const page = index + 1;
        if (!needsOcr[index]) {
          pages.push({ page, ocr: false });
        } else {
          attempts++;
          try {
            const tsv = await engine.recognizePage(pdfPath, page, workDir, this.deps.langs, signal);
            pages.push({ page, ocr: true, lines: tsvToLines(tsv) });
          } catch (error) {
            if (this.stopped) {
              throw error;
            }
            // One unreadable page should not discard hours of work on a long scan.
            failures++;
            log.warn({ err: error, hash: job.hash, page }, 'OCR failed for page');
            pages.push({ page, ocr: true, lines: [] });
          }
        }
        this.update(job, { pagesDone: page });
      }
      if (failures === attempts) {
        throw new Error(`OCR failed on all ${attempts} scanned pages`);
      }

      const layer: TextLayer = { v: 1, source: job.hash, engine: engineName, lang: this.deps.langs, pages };
      const stored = await files.putBuffer(job.userId, Buffer.from(JSON.stringify(layer)), {
        mime: TEXT_LAYER_MIME,
        name: `${job.hash}.textlayer.json`,
      });
      transaction(this.deps.db, () => {
        this.update(job, { status: 'done', textLayerHash: stored.hash });
        for (const book of this.deps.records.findBooksByFileHash(job.userId, job.hash)) {
          if (book.fields.textLayerHash !== stored.hash) {
            this.deps.records.writeServerFields(job.userId, 'book', book.id, { textLayerHash: stored.hash });
          }
        }
      });
      log.info({ hash: job.hash, pages: texts.length, ocrPages: attempts }, 'OCR text layer created');
    } catch (error) {
      if (this.stopped) {
        // Picked up again by start() after the restart.
        this.update(job, { status: 'queued', pagesDone: 0 });
      } else {
        log.error({ err: error, hash: job.hash }, 'OCR job failed');
        this.update(job, { status: 'failed', error: error instanceof Error ? error.message.slice(0, 500) : 'OCR failed' });
      }
    } finally {
      if (workDir) {
        await files.removeWorkDir(workDir);
      }
    }
  }
}

function toJob(row: JobRow): OcrJob {
  return {
    userId: row.user_id,
    hash: row.hash,
    status: row.status,
    pagesDone: row.pages_done,
    pagesTotal: row.pages_total,
    textLayerHash: row.text_layer_hash,
    error: row.error,
  };
}

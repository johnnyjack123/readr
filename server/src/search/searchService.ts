import { mkdir, rm } from '../util/fsGuard.js';
import type { FastifyBaseLogger } from 'fastify';
import { type Db, transaction } from '../db/database.js';
import type { FileStore } from '../files/fileStore.js';
import type { SyncRecord } from '../sync/merge.js';
import type { RecordStore } from '../sync/recordStore.js';
import type { PdfTextExtractor } from '../tools/pdf.js';
import { extractUnits, indexSourceOf } from './extract.js';

/** One search hit (SYNC.md §7 Search). */
export interface SearchResult {
  /** Book record id. */
  bookId: string;
  /** 1-based page for PDFs. */
  page?: number;
  /** Section index for reflowable books. */
  section?: number;
  /** Text excerpt with `[[`/`]]` around matches. */
  snippet: string;
  /** FTS5 bm25 score: lower (more negative) is more relevant, like FTS5's own `rank`. */
  rank: number;
}

/** Dependencies of {@link SearchService}. */
export interface SearchServiceDeps {
  /** Database handle. */
  db: Db;
  /** File storage. */
  files: FileStore;
  /** Record storage. */
  records: RecordStore;
  /** pdftotext wrapper, `null` when poppler is missing. */
  pdfText: PdfTextExtractor | null;
  /** Logger. */
  log: FastifyBaseLogger;
}

// Bump to force a re-index of every book after changing the extraction logic.
const INDEX_VERSION = 'v1';

/**
 * Full-text search over book contents with SQLite FTS5, indexed in the background.
 *
 * Each book's indexed state is identified by a signature of its source hashes; the index is
 * rebuilt whenever the signature changes (new file, conversion, OCR layer) and removed when
 * the book is deleted.
 */
export class SearchService {
  private readonly queue = new Map<string, { userId: string; bookId: string }>();
  private worker: Promise<void> | null = null;
  private stopped = false;
  private readonly abort = new AbortController();

  /**
   * @param deps - Database, storage and tools.
   */
  constructor(private readonly deps: SearchServiceDeps) {}

  /**
   * Queues every live book whose index is missing or stale (e.g. after a restart or an
   * upgrade that changed {@link INDEX_VERSION}).
   */
  start(): void {
    for (const { userId, record } of this.deps.records.allActiveBooks()) {
      if (this.storedSignature(userId, record.id) !== this.signatureOf(record)) {
        this.schedule(userId, record.id);
      }
    }
  }

  /** Stops the background worker. */
  async stop(): Promise<void> {
    this.stopped = true;
    this.abort.abort();
    await this.worker;
  }

  /** Resolves once the indexing queue is empty. */
  async idle(): Promise<void> {
    while (this.worker) {
      await this.worker;
    }
  }

  /**
   * Record observer: drops deleted books from the index and queues changed ones.
   *
   * @param userId - Owner.
   * @param record - The changed record.
   */
  onRecordChanged(userId: string, record: SyncRecord): void {
    if (record.type !== 'book') {
      return;
    }
    if (record.fields.deleted === true) {
      this.remove(userId, record.id);
      return;
    }
    if (this.storedSignature(userId, record.id) !== this.signatureOf(record)) {
      this.schedule(userId, record.id);
    }
  }

  /**
   * File listener: books that referenced a not-yet-uploaded file can now be indexed.
   *
   * @param userId - Owner.
   * @param hash - Hash of the stored file.
   */
  onFileStored(userId: string, hash: string): void {
    for (const bookId of this.deps.records.findBookIdsReferencing(userId, hash)) {
      this.schedule(userId, bookId);
    }
  }

  /**
   * Runs a full-text query.
   *
   * @param userId - Owner whose books are searched.
   * @param query - User input; FTS syntax is neutralised, the last word matches as prefix.
   * @param limit - Maximum number of results.
   * @returns Results ordered by relevance.
   */
  search(userId: string, query: string, limit: number): SearchResult[] {
    const match = toMatchExpression(query);
    if (match === null) {
      return [];
    }
    const rows = this.deps.db
      .prepare(
        `SELECT d.book_id AS bookId, d.page AS page, d.section AS section,
                snippet(search_fts, 0, '[[', ']]', '…', 16) AS snippet, bm25(search_fts) AS rank
         FROM search_fts JOIN search_docs d ON d.id = search_fts.rowid
         WHERE search_fts MATCH ? AND d.user_id = ?
         ORDER BY rank LIMIT ?`,
      )
      .all(match, userId, limit) as unknown as { bookId: string; page: number | null; section: number | null; snippet: string; rank: number }[];
    return rows.map((row) => ({
      bookId: row.bookId,
      ...(row.page !== null ? { page: row.page } : {}),
      ...(row.section !== null ? { section: row.section } : {}),
      snippet: row.snippet,
      rank: row.rank,
    }));
  }

  private signatureOf(record: SyncRecord): string {
    const source = indexSourceOf(record);
    const pdfTool = source.kind === 'pdf' && this.deps.pdfText ? 'pdftotext' : '';
    return [INDEX_VERSION, source.kind, source.hash ?? '', source.textLayerHash ?? '', pdfTool].join('|');
  }

  private storedSignature(userId: string, bookId: string): string | null {
    const row = this.deps.db
      .prepare('SELECT signature FROM search_state WHERE user_id = ? AND book_id = ?')
      .get(userId, bookId) as { signature: string } | undefined;
    return row?.signature ?? null;
  }

  private remove(userId: string, bookId: string): void {
    transaction(this.deps.db, () => {
      this.deps.db.prepare('DELETE FROM search_docs WHERE user_id = ? AND book_id = ?').run(userId, bookId);
      this.deps.db.prepare('DELETE FROM search_state WHERE user_id = ? AND book_id = ?').run(userId, bookId);
    });
  }

  private schedule(userId: string, bookId: string): void {
    this.queue.set(`${userId}\n${bookId}`, { userId, bookId });
    this.kick();
  }

  private kick(): void {
    if (this.worker || this.stopped || this.queue.size === 0) {
      return;
    }
    // Deferred so observers that schedule from inside a transaction never index
    // uncommitted state.
    this.worker = new Promise<void>((resolve) => setImmediate(resolve))
      .then(() => this.drain())
      .finally(() => {
        this.worker = null;
        // Items queued after the last empty check but before this callback.
        this.kick();
      });
  }

  private async drain(): Promise<void> {
    while (!this.stopped) {
      const next = this.queue.entries().next();
      if (next.done) {
        return;
      }
      const [key, item] = next.value;
      this.queue.delete(key);
      try {
        await this.index(item.userId, item.bookId);
      } catch (error) {
        if (!this.stopped) {
          this.deps.log.warn({ err: error, bookId: item.bookId }, 'Indexing failed');
        }
      }
    }
  }

  private async index(userId: string, bookId: string): Promise<void> {
    const record = this.deps.records.get(userId, 'book', bookId);
    if (!record || record.fields.deleted === true) {
      this.remove(userId, bookId);
      return;
    }
    const signature = this.signatureOf(record);
    if (this.storedSignature(userId, bookId) === signature) {
      return;
    }
    const workDir = this.deps.files.tempPath('-index');
    await mkdir(workDir, { recursive: true });
    try {
      const units = await extractUnits(userId, indexSourceOf(record), {
        files: this.deps.files,
        pdfText: this.deps.pdfText,
        workDir,
        signal: this.abort.signal,
      });
      if (units === 'missing') {
        // Retried by onFileStored once the upload arrives.
        return;
      }
      // The book may have changed while we were extracting; index only what is current.
      const latest = this.deps.records.get(userId, 'book', bookId);
      if (!latest || latest.fields.deleted === true || this.signatureOf(latest) !== signature) {
        this.schedule(userId, bookId);
        return;
      }
      const { db } = this.deps;
      transaction(db, () => {
        db.prepare('DELETE FROM search_docs WHERE user_id = ? AND book_id = ?').run(userId, bookId);
        const insert = db.prepare('INSERT INTO search_docs (user_id, book_id, page, section, body) VALUES (?, ?, ?, ?, ?)');
        for (const unit of units) {
          insert.run(userId, bookId, unit.page ?? null, unit.section ?? null, unit.text);
        }
        db.prepare(
          `INSERT INTO search_state (user_id, book_id, signature, indexed_at) VALUES (?, ?, ?, ?)
           ON CONFLICT(user_id, book_id) DO UPDATE SET signature = excluded.signature, indexed_at = excluded.indexed_at`,
        ).run(userId, bookId, signature, Date.now());
      });
    } finally {
      await rm(workDir, { recursive: true, force: true });
    }
  }
}

/**
 * Turns free user input into a safe FTS5 MATCH expression: every word becomes a quoted
 * phrase (so operators and punctuation lose their meaning), words are AND-ed, and the last
 * word matches as a prefix to support search-as-you-type.
 *
 * @param query - Raw user input.
 * @returns The expression, or `null` if the input has no searchable characters.
 */
export function toMatchExpression(query: string): string | null {
  const words = query
    .replace(/"/g, ' ')
    .split(/\s+/)
    .filter((word) => /[\p{L}\p{N}]/u.test(word))
    .slice(0, 16);
  if (words.length === 0) {
    return null;
  }
  const prefixLast = !/\s$/.test(query);
  return words.map((word, i) => `"${word}"${prefixLast && i === words.length - 1 ? '*' : ''}`).join(' ');
}

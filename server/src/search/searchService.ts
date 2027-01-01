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

// Besides a book's signature, `search_state.signature` can hold an attempt in progress or a
// failed one. A book in either state is not tried again until it changes: an attempt left
// behind means the process died while indexing it, and a book that crashes the server or
// throws every time must not do so again after each restart.
const ATTEMPT = 'attempt:';
const FAILED = 'failed:';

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
      const signature = this.signatureOf(record);
      const stored = this.storedSignature(userId, record.id);
      if (stored === ATTEMPT + signature) {
        this.deps.log.warn({ bookId: record.id }, 'The server stopped while indexing this book; it stays unindexed until it changes');
        this.setState(userId, record.id, FAILED + signature);
      } else if (!settled(stored, signature)) {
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
    if (!settled(this.storedSignature(userId, record.id), this.signatureOf(record))) {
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

  /** Stores a book's index state; `null` removes it. */
  private setState(userId: string, bookId: string, signature: string | null): void {
    if (signature === null) {
      this.deps.db.prepare('DELETE FROM search_state WHERE user_id = ? AND book_id = ?').run(userId, bookId);
      return;
    }
    this.deps.db
      .prepare(
        `INSERT INTO search_state (user_id, book_id, signature, indexed_at) VALUES (?, ?, ?, ?)
         ON CONFLICT(user_id, book_id) DO UPDATE SET signature = excluded.signature, indexed_at = excluded.indexed_at`,
      )
      .run(userId, bookId, signature, Date.now());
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
    const previous = this.storedSignature(userId, bookId);
    if (settled(previous, signature)) {
      return;
    }
    const workDir = await this.deps.files.createWorkDir('-index');
    try {
      this.setState(userId, bookId, ATTEMPT + signature);
      let units: Awaited<ReturnType<typeof extractUnits>>;
      try {
        units = await extractUnits(userId, indexSourceOf(record), {
          files: this.deps.files,
          pdfText: this.deps.pdfText,
          workDir,
          signal: this.abort.signal,
        });
      } catch (error) {
        // A stop aborts the extraction, and the next start tries again.
        this.setState(userId, bookId, this.stopped ? previous : FAILED + signature);
        throw error;
      }
      if (units === 'missing') {
        // Retried by onFileStored once the upload arrives.
        this.setState(userId, bookId, previous);
        return;
      }
      // The book may have changed while we were extracting; index only what is current.
      const latest = this.deps.records.get(userId, 'book', bookId);
      if (!latest || latest.fields.deleted === true || this.signatureOf(latest) !== signature) {
        this.setState(userId, bookId, previous);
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
        this.setState(userId, bookId, signature);
      });
    } finally {
      await this.deps.files.removeWorkDir(workDir);
    }
  }
}

/**
 * Whether a book needs no indexing: it is indexed with this signature, or an attempt with it
 * failed or never finished.
 *
 * @param stored - The stored state.
 * @param signature - The book's current signature.
 * @returns True if the book is left alone.
 */
function settled(stored: string | null, signature: string): boolean {
  return stored === signature || stored === FAILED + signature || stored === ATTEMPT + signature;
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

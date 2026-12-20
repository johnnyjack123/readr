import { randomUUID } from 'node:crypto';
import { type Db, setMeta, transaction } from '../db/database.js';
import type { HybridLogicalClock } from './hlc.js';
import { mergeRecords, type FieldValue, type SyncRecord } from './merge.js';

/**
 * Called synchronously, inside the writing transaction, after a record changed.
 * Observers may write further records (they run in the same transaction).
 */
export type RecordObserver = (userId: string, record: SyncRecord) => void;

interface RecordRow {
  type: string;
  id: string;
  fields: string;
  clocks: string;
  seq: number;
}

/** Book record plus its sequence number, as returned by lookups. */
export interface StoredRecord extends SyncRecord {
  /** Per-user change sequence number. */
  seq: number;
}

/**
 * Persistence for sync records (SYNC.md §3) with per-user sequence numbers.
 */
export class RecordStore {
  private readonly observers: RecordObserver[] = [];

  /**
   * @param db - Database handle.
   * @param hlc - The server's hybrid logical clock.
   */
  constructor(
    private readonly db: Db,
    readonly hlc: HybridLogicalClock,
  ) {}

  /**
   * Registers an observer notified about every changed record.
   *
   * @param observer - Callback run inside the write transaction.
   */
  observe(observer: RecordObserver): void {
    this.observers.push(observer);
  }

  /**
   * Loads one record.
   *
   * @param userId - Owner.
   * @param type - Record type.
   * @param id - Record id.
   * @returns The record or `null`.
   */
  get(userId: string, type: string, id: string): StoredRecord | null {
    const row = this.db
      .prepare('SELECT type, id, fields, clocks, seq FROM records WHERE user_id = ? AND type = ? AND id = ?')
      .get(userId, type, id) as RecordRow | undefined;
    return row ? toRecord(row) : null;
  }

  /**
   * Merges a (partial) record into the stored one and assigns a new sequence number if
   * anything changed. Observers run for changed records.
   *
   * @param userId - Owner.
   * @param incoming - Record or partial change with clocks.
   * @returns The merged record and whether it changed.
   */
  merge(userId: string, incoming: SyncRecord): { record: SyncRecord; changed: boolean } {
    return transaction(this.db, () => {
      const current = this.get(userId, incoming.type, incoming.id);
      const result = mergeRecords(current, incoming);
      if (result.changed) {
        this.write(userId, result.record);
        for (const observer of this.observers) {
          observer(userId, result.record);
        }
      }
      return result;
    });
  }

  /**
   * Writes fields on behalf of the server, stamping each with a fresh server clock.
   *
   * @param userId - Owner.
   * @param type - Record type.
   * @param id - Record id; a new UUID is generated when omitted.
   * @param fields - Fields to set.
   * @returns The merged record.
   */
  writeServerFields(userId: string, type: string, id: string | null, fields: Record<string, FieldValue>): SyncRecord {
    return transaction(this.db, () => {
      const clock = this.hlc.now();
      const clocks: Record<string, string> = {};
      for (const key of Object.keys(fields)) {
        clocks[key] = clock;
      }
      const { record } = this.merge(userId, { type, id: id ?? randomUUID(), fields, clocks });
      this.persistClock();
      return record;
    });
  }

  /**
   * Stores the server clock so a restart never issues clocks below already issued ones.
   */
  persistClock(): void {
    setMeta(this.db, 'hlc', this.hlc.last);
  }

  /**
   * Returns records changed after `cursor`, ordered by sequence number.
   *
   * @param userId - Owner.
   * @param cursor - Last sequence number the client has seen.
   * @param limit - Maximum number of records.
   * @returns Up to `limit` records and whether more are available.
   */
  changesSince(userId: string, cursor: number, limit: number): { records: StoredRecord[]; hasMore: boolean } {
    const rows = this.db
      .prepare('SELECT type, id, fields, clocks, seq FROM records WHERE user_id = ? AND seq > ? ORDER BY seq LIMIT ?')
      .all(userId, cursor, limit + 1) as unknown as RecordRow[];
    const hasMore = rows.length > limit;
    return { records: rows.slice(0, limit).map(toRecord), hasMore };
  }

  /**
   * Returns the user's highest assigned sequence number.
   *
   * @param userId - Owner.
   * @returns The current sequence number, 0 if the user has no records.
   */
  currentSeq(userId: string): number {
    const row = this.db.prepare('SELECT seq FROM user_seq WHERE user_id = ?').get(userId) as { seq: number } | undefined;
    return row?.seq ?? 0;
  }

  /**
   * Lists the non-deleted records of one type.
   *
   * @param userId - Owner.
   * @param type - Record type.
   * @returns Matching records in sequence order.
   */
  listActive(userId: string, type: string): StoredRecord[] {
    const rows = this.db
      .prepare(
        `SELECT type, id, fields, clocks, seq FROM records
         WHERE user_id = ? AND type = ? AND coalesce(json_extract(fields, '$.deleted'), 0) = 0
         ORDER BY seq`,
      )
      .all(userId, type) as unknown as RecordRow[];
    return rows.map(toRecord);
  }

  /**
   * Finds the newest non-deleted book with the given source URL.
   *
   * @param userId - Owner.
   * @param sourceUrl - Normalised source URL.
   * @returns The book or `null`.
   */
  findBookBySourceUrl(userId: string, sourceUrl: string): StoredRecord | null {
    const row = this.db
      .prepare(
        `SELECT type, id, fields, clocks, seq FROM records
         WHERE user_id = ? AND type = 'book' AND json_extract(fields, '$.sourceUrl') = ?
           AND coalesce(json_extract(fields, '$.deleted'), 0) = 0
         ORDER BY seq DESC LIMIT 1`,
      )
      .get(userId, sourceUrl) as RecordRow | undefined;
    return row ? toRecord(row) : null;
  }

  /**
   * Finds non-deleted books whose original file has the given hash.
   *
   * @param userId - Owner.
   * @param fileHash - sha256 of the original file.
   * @returns Matching books.
   */
  findBooksByFileHash(userId: string, fileHash: string): StoredRecord[] {
    const rows = this.db
      .prepare(
        `SELECT type, id, fields, clocks, seq FROM records
         WHERE user_id = ? AND type = 'book' AND json_extract(fields, '$.fileHash') = ?
           AND coalesce(json_extract(fields, '$.deleted'), 0) = 0`,
      )
      .all(userId, fileHash) as unknown as RecordRow[];
    return rows.map(toRecord);
  }

  /**
   * Finds non-deleted books referencing a hash as original, converted or text layer file.
   *
   * @param userId - Owner.
   * @param hash - File hash.
   * @returns Matching book ids.
   */
  findBookIdsReferencing(userId: string, hash: string): string[] {
    const rows = this.db
      .prepare(
        `SELECT id FROM records
         WHERE user_id = ?1 AND type = 'book' AND coalesce(json_extract(fields, '$.deleted'), 0) = 0
           AND (json_extract(fields, '$.fileHash') = ?2 OR json_extract(fields, '$.convertedHash') = ?2
                OR json_extract(fields, '$.textLayerHash') = ?2)`,
      )
      .all(userId, hash) as unknown as { id: string }[];
    return rows.map((row) => row.id);
  }

  /**
   * Lists all non-deleted books of all users; used to resume background indexing.
   *
   * @returns Owner id and record for every live book.
   */
  allActiveBooks(): { userId: string; record: StoredRecord }[] {
    const rows = this.db
      .prepare(
        `SELECT user_id, type, id, fields, clocks, seq FROM records
         WHERE type = 'book' AND coalesce(json_extract(fields, '$.deleted'), 0) = 0`,
      )
      .all() as unknown as (RecordRow & { user_id: string })[];
    return rows.map((row) => ({ userId: row.user_id, record: toRecord(row) }));
  }

  private write(userId: string, record: SyncRecord): void {
    const seq = this.nextSeq(userId);
    this.db
      .prepare(
        `INSERT INTO records (user_id, type, id, fields, clocks, seq) VALUES (?, ?, ?, ?, ?, ?)
         ON CONFLICT(user_id, type, id) DO UPDATE SET fields = excluded.fields, clocks = excluded.clocks, seq = excluded.seq`,
      )
      .run(userId, record.type, record.id, JSON.stringify(record.fields), JSON.stringify(record.clocks), seq);
  }

  private nextSeq(userId: string): number {
    const row = this.db
      .prepare(
        'INSERT INTO user_seq (user_id, seq) VALUES (?, 1) ON CONFLICT(user_id) DO UPDATE SET seq = seq + 1 RETURNING seq',
      )
      .get(userId) as { seq: number };
    return row.seq;
  }
}

function toRecord(row: RecordRow): StoredRecord {
  return {
    type: row.type,
    id: row.id,
    fields: JSON.parse(row.fields) as Record<string, FieldValue>,
    clocks: JSON.parse(row.clocks) as Record<string, string>,
    seq: row.seq,
  };
}

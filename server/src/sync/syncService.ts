import { type Db, transaction } from '../db/database.js';
import { ApiError } from '../http/errors.js';
import { isHlc, MAX_AHEAD_MS, parseHlc } from './hlc.js';
import { conflictRecordFields, detectConflicts, type PushedChange, type SyncRecord } from './merge.js';
import type { RecordStore } from './recordStore.js';

/** Body of `POST /api/sync` (SYNC.md §7). */
export interface SyncRequest {
  /** Node id of the pushing device. */
  device: string;
  /** Last cursor the device received; 0 fetches everything. */
  cursor: number;
  /** Local changes to push. */
  changes?: PushedChange[];
  /** Maximum number of records to return. */
  limit?: number;
}

/** Response of `POST /api/sync`. */
export interface SyncResponse {
  /** Cursor to send next time. */
  cursor: number;
  /** Full records with `seq > cursor`, ordered by seq. */
  changes: SyncRecord[];
  /** True if the client must call again with the new cursor. */
  hasMore: boolean;
  /** Server wall clock in epoch ms. */
  serverTime: number;
}

/** Default page size of the pull half of a sync call. */
export const DEFAULT_SYNC_LIMIT = 1000;

/** Hard upper bound for `limit`, keeps responses within a sane size. */
export const MAX_SYNC_LIMIT = 5000;

/**
 * Implements the push/pull sync protocol on top of the record store.
 */
export class SyncService {
  /**
   * @param db - Database handle (for the surrounding transaction).
   * @param store - Record persistence.
   */
  constructor(
    private readonly db: Db,
    private readonly store: RecordStore,
  ) {}

  /**
   * Applies pushed changes (with conflict detection) and returns the next page of records.
   *
   * The whole push is atomic: an invalid change rejects the request before anything is
   * written, so the client can safely retry with the same pending set.
   *
   * @param userId - Authenticated user.
   * @param request - Validated request body.
   * @returns The pull page.
   * @throws {ApiError} 400 `invalid_change` if a change violates the record model.
   */
  sync(userId: string, request: SyncRequest): SyncResponse {
    const changes = request.changes ?? [];
    const latest = Date.now() + MAX_AHEAD_MS;
    changes.forEach((change, index) => validateChange(change, index, latest));
    const limit = Math.min(Math.max(request.limit ?? DEFAULT_SYNC_LIMIT, 1), MAX_SYNC_LIMIT);

    return transaction(this.db, () => {
      for (const change of changes) {
        this.applyChange(userId, change);
      }
      if (changes.length > 0) {
        this.store.persistClock();
      }

      // A cursor beyond our counter means the server was restored from an older backup;
      // a full resend is safe because clients merge idempotently.
      const cursor = request.cursor > this.store.currentSeq(userId) ? 0 : request.cursor;
      const page = this.store.changesSince(userId, cursor, limit);
      const last = page.records.at(-1);
      return {
        cursor: last ? last.seq : cursor,
        changes: page.records.map(({ type, id, fields, clocks }) => ({ type, id, fields, clocks })),
        hasMore: page.hasMore,
        serverTime: Date.now(),
      };
    });
  }

  private applyChange(userId: string, change: PushedChange): void {
    for (const clock of Object.values(change.clocks)) {
      this.store.hlc.receive(clock);
    }
    // Conflicts must be judged against the state before this change is merged in.
    const stored = this.store.get(userId, change.type, change.id);
    const conflicts = detectConflicts(stored, change);
    this.store.merge(userId, { type: change.type, id: change.id, fields: change.fields, clocks: change.clocks });
    for (const conflict of conflicts) {
      this.store.writeServerFields(
        userId,
        'conflict',
        null,
        conflictRecordFields(change.type, change.id, conflict, Date.now()),
      );
    }
  }
}

function validateChange(change: PushedChange, index: number, latest: number): void {
  const fieldKeys = Object.keys(change.fields);
  const clockKeys = Object.keys(change.clocks);
  if (fieldKeys.length !== clockKeys.length || fieldKeys.some((key) => !Object.hasOwn(change.clocks, key))) {
    throw new ApiError(400, 'invalid_change', `changes[${index}]: every field needs exactly one clock`);
  }
  for (const key of clockKeys) {
    const clock = change.clocks[key];
    if (!isHlc(clock)) {
      throw new ApiError(400, 'invalid_change', `changes[${index}].clocks.${key} is not a valid HLC`);
    }
    if ((parseHlc(clock)?.ms ?? 0) > latest) {
      throw new ApiError(400, 'invalid_change', `changes[${index}].clocks.${key} is more than a day ahead of the server's time`);
    }
  }
  for (const [key, base] of Object.entries(change.base ?? {})) {
    if (base !== null && !isHlc(base)) {
      throw new ApiError(400, 'invalid_change', `changes[${index}].base.${key} is not a valid HLC`);
    }
  }
}

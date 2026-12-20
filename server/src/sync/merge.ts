import { nodeOf } from './hlc.js';

/** A field value; arrays and objects are opaque (whole-value LWW). */
export type FieldValue = unknown;

/** A last-writer-wins map record as defined in SYNC.md §3. */
export interface SyncRecord {
  /** Record type, e.g. `book`. Unknown types are stored unchanged. */
  type: string;
  /** Record id, unique within its type. */
  id: string;
  /** Flat field map. */
  fields: Record<string, FieldValue>;
  /** One clock per field key. */
  clocks: Record<string, string>;
}

/** A change pushed by a client: a partial record plus the clocks it edited from. */
export interface PushedChange extends SyncRecord {
  /** Per changed field, the clock the client's edit was based on (`null` = none). */
  base?: Record<string, string | null>;
}

/** A detected true conflict for one field (SYNC.md §6). */
export interface FieldConflict {
  /** The conflicting field name. */
  field: string;
  /** Value and clock the server had stored. */
  stored: { value: FieldValue; clock: string };
  /** Value and clock the client pushed. */
  pushed: { value: FieldValue; clock: string };
}

/**
 * Fields subject to conflict detection, keyed by record type (SYNC.md §6).
 */
export const CONFLICT_FIELDS: Readonly<Record<string, readonly string[]>> = {
  annotation: ['text', 'note'],
  bookmark: ['label'],
  book: ['title', 'author'],
  collection: ['name'],
};

/**
 * Reads an own property; plain `obj[key]` would return inherited members such as
 * `constructor` for keys a client is free to use.
 *
 * @param obj - Object to read from.
 * @param key - Property name.
 * @returns The own property value or `undefined`.
 */
export function own<T>(obj: Record<string, T> | undefined, key: string): T | undefined {
  return obj !== undefined && Object.hasOwn(obj, key) ? obj[key] : undefined;
}

/**
 * Merges `incoming` into `current` field by field: the greater clock wins, ties keep
 * `current` (SYNC.md §3). The merge is commutative, associative and idempotent for
 * records whose clocks are unique per write.
 *
 * @param current - The stored record, or `null` if none exists.
 * @param incoming - The record or partial change to merge in.
 * @returns The merged record and whether any field changed compared to `current`.
 */
export function mergeRecords(current: SyncRecord | null, incoming: SyncRecord): { record: SyncRecord; changed: boolean } {
  const fields: Record<string, FieldValue> = { ...(current?.fields ?? {}) };
  const clocks: Record<string, string> = { ...(current?.clocks ?? {}) };
  let changed = current === null;

  for (const key of Object.keys(incoming.clocks)) {
    const incomingClock = own(incoming.clocks, key) ?? '';
    const currentClock = own(clocks, key) ?? '';
    if (incomingClock > currentClock) {
      fields[key] = own(incoming.fields, key);
      clocks[key] = incomingClock;
      changed = true;
    }
  }

  return {
    record: { type: incoming.type, id: incoming.id, fields, clocks },
    changed,
  };
}

/**
 * Detects true conflicts of a pushed change against the stored record (SYNC.md §6).
 *
 * A conflict exists for a conflict-tracked field when the stored record has a clock for
 * it, the client's `base` clock differs from that stored clock, the stored clock comes
 * from another device, and the stored value differs from the pushed value. Must be
 * called before merging.
 *
 * @param stored - The record as stored on the server, or `null`.
 * @param change - The pushed change.
 * @returns One entry per conflicting field (possibly empty).
 */
export function detectConflicts(stored: SyncRecord | null, change: PushedChange): FieldConflict[] {
  if (stored === null) {
    return [];
  }
  const tracked = own(CONFLICT_FIELDS, change.type) ?? [];
  const conflicts: FieldConflict[] = [];
  for (const field of tracked) {
    const pushedClock = own(change.clocks, field);
    if (pushedClock === undefined) {
      continue;
    }
    const storedClock = own(stored.clocks, field);
    if (storedClock === undefined) {
      continue;
    }
    const base = own(change.base ?? {}, field) ?? null;
    if (base === storedClock) {
      continue;
    }
    // A device never conflicts with itself, e.g. when it retries a push whose
    // response was lost and its base is therefore stale.
    if (nodeOf(storedClock) === nodeOf(pushedClock)) {
      continue;
    }
    const storedValue = own(stored.fields, field);
    const pushedValue = own(change.fields, field);
    if (jsonEquals(storedValue, pushedValue)) {
      continue;
    }
    conflicts.push({
      field,
      stored: { value: storedValue ?? null, clock: storedClock },
      pushed: { value: pushedValue ?? null, clock: pushedClock },
    });
  }
  return conflicts;
}

/**
 * Builds the `fields` of a `conflict` record for a detected field conflict.
 *
 * @param recordType - Type of the conflicting record.
 * @param recordId - Id of the conflicting record.
 * @param conflict - The detected conflict.
 * @param createdAt - Creation time in epoch ms.
 * @returns Field map for a new `conflict` record.
 */
export function conflictRecordFields(
  recordType: string,
  recordId: string,
  conflict: FieldConflict,
  createdAt: number,
): Record<string, FieldValue> {
  return {
    recordType,
    recordId,
    field: conflict.field,
    candidates: [
      { value: conflict.stored.value, clock: conflict.stored.clock, device: nodeOf(conflict.stored.clock) },
      { value: conflict.pushed.value, clock: conflict.pushed.clock, device: nodeOf(conflict.pushed.clock) },
    ],
    resolved: false,
    createdAt,
  };
}

/**
 * Structural equality for JSON values, independent of object key order.
 *
 * @param a - First value.
 * @param b - Second value.
 * @returns True if both serialise to the same canonical JSON.
 */
export function jsonEquals(a: unknown, b: unknown): boolean {
  return canonicalJson(a) === canonicalJson(b);
}

function canonicalJson(value: unknown): string {
  if (value === undefined) {
    return 'null';
  }
  if (value === null || typeof value !== 'object') {
    return JSON.stringify(value);
  }
  if (Array.isArray(value)) {
    return `[${value.map(canonicalJson).join(',')}]`;
  }
  const entries = Object.keys(value as Record<string, unknown>)
    .sort()
    .map((key) => `${JSON.stringify(key)}:${canonicalJson((value as Record<string, unknown>)[key])}`);
  return `{${entries.join(',')}}`;
}

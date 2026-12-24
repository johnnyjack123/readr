// eslint-disable-next-line no-restricted-imports -- fsguard: allow(SQLite opens its file itself; openDatabase checks the path with the guard first)
import { DatabaseSync } from 'node:sqlite';
import type { Guard } from 'fsguard';
import { MIGRATIONS } from './migrations.js';

/** The SQLite handle shared by all stores. */
export type Db = DatabaseSync;

/**
 * Opens (and creates if needed) the SQLite database and applies pending migrations.
 *
 * WAL mode lets the sync endpoint read while a background job writes; `busy_timeout`
 * covers the rare case of a second process (e.g. a backup tool) holding a lock.
 *
 * @param guard - File guard that must allow opening `path` for writing.
 * @param path - Database file path.
 * @returns The opened database.
 * @throws {FsGuardError} If the guard refuses the path.
 */
export function openDatabase(guard: Guard, path: string): Db {
  // SQLite opens the file (and its -wal and -shm companions) itself.
  guard.check('open:w', path);
  const db = new DatabaseSync(path);
  db.exec('PRAGMA journal_mode = WAL');
  db.exec('PRAGMA synchronous = NORMAL');
  db.exec('PRAGMA foreign_keys = ON');
  db.exec('PRAGMA busy_timeout = 5000');
  migrate(db);
  return db;
}

/**
 * Applies every migration whose index is not yet recorded in `PRAGMA user_version`.
 *
 * @param db - The database to migrate.
 */
export function migrate(db: Db): void {
  const row = db.prepare('PRAGMA user_version').get() as { user_version: number } | undefined;
  const current = row?.user_version ?? 0;
  for (let version = current; version < MIGRATIONS.length; version++) {
    const sql = MIGRATIONS[version];
    if (sql === undefined) {
      break;
    }
    transaction(db, () => {
      db.exec(sql);
      // PRAGMA does not accept bound parameters; version is a trusted integer.
      db.exec(`PRAGMA user_version = ${version + 1}`);
    });
  }
}

/**
 * Runs `fn` inside a write transaction, or inline when a transaction is already open.
 *
 * Nesting matters because record observers write records from within the sync
 * transaction; a second `BEGIN` would throw.
 *
 * @param db - The database.
 * @param fn - Work to run atomically; its return value is passed through.
 * @returns Whatever `fn` returns.
 */
export function transaction<T>(db: Db, fn: () => T): T {
  if (db.isTransaction) {
    return fn();
  }
  // IMMEDIATE takes the write lock up front, so two writers never deadlock on upgrade.
  db.exec('BEGIN IMMEDIATE');
  try {
    const result = fn();
    db.exec('COMMIT');
    return result;
  } catch (error) {
    if (db.isTransaction) {
      db.exec('ROLLBACK');
    }
    throw error;
  }
}

/**
 * Reads a value from the key/value `meta` table.
 *
 * @param db - The database.
 * @param key - Meta key.
 * @returns The stored value or `null`.
 */
export function getMeta(db: Db, key: string): string | null {
  const row = db.prepare('SELECT value FROM meta WHERE key = ?').get(key) as { value: string } | undefined;
  return row?.value ?? null;
}

/**
 * Stores a value in the key/value `meta` table.
 *
 * @param db - The database.
 * @param key - Meta key.
 * @param value - Value to store.
 */
export function setMeta(db: Db, key: string, value: string): void {
  db.prepare('INSERT INTO meta (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value').run(key, value);
}

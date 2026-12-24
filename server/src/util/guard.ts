import { join } from 'node:path';
import { Guard, Perm } from 'fsguard';

/** Folder below `DATA_DIR` that holds every user's blobs. */
export const USERS_DIR = 'users';

/** Folder below `DATA_DIR` for scratch files (uploads in progress, conversions, OCR). */
export const TMP_DIR = 'tmp';

/** Id written into fsguard's ownership markers of folders the server creates. */
export const MARKER_ID = 'app.readr.server';

/** Names readr never reads or writes, wherever they turn up below its roots. */
const DENY = ['.git', '.env', '.env.*', '*.key', '*.pem'];

/**
 * Builds the server's file guard. Every file access of the server goes through it, so a bug in
 * path handling cannot read, overwrite or delete anything outside these folders:
 *
 * - `data` (`DATA_DIR`): read, create, modify. SQLite changes the database in place and the JWT
 *   secret is written once; nothing directly in `DATA_DIR` is ever deleted or moved.
 * - `users` (`DATA_DIR/users`): read, create, delete. Blobs arrive by a rename out of `tmp` and
 *   are never changed; `delete` is needed to remove an account's files.
 * - `tmp` (`DATA_DIR/tmp`): read-write. Uploads, conversions and OCR write here, move finished
 *   files into `users` and delete the rest.
 *
 * The app adds a read-only root for the bundled web app when it serves one. Missing folders are
 * created, so the configuration loader and the app can each build their own guard.
 *
 * @param dataDir - Absolute `DATA_DIR`.
 * @returns The guard.
 */
export function createGuard(dataDir: string): Guard {
  const guard = new Guard({ markerId: MARKER_ID, deny: DENY });
  guard.addRoot(dataDir, [Perm.READ, Perm.CREATE, Perm.MODIFY], { name: 'data', create: true });
  guard.addRoot(join(dataDir, USERS_DIR), [Perm.READ, Perm.CREATE, Perm.DELETE], { name: 'users', create: true });
  guard.addRoot(join(dataDir, TMP_DIR), 'read-write', { name: 'tmp', create: true });
  return guard;
}

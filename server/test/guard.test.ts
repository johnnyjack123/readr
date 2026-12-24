import assert from 'node:assert/strict';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, symlinkSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { basename, join } from 'node:path';
import { after, test } from 'node:test';
import { FsGuardError } from 'fsguard';
import { assertConfined } from 'fsguard/testing';
import { openDatabase } from '../src/db/database.js';
import { FileStore } from '../src/files/fileStore.js';
import { createGuard } from '../src/util/guard.js';

const made: string[] = [];
after(() => {
  for (const dir of made) {
    rmSync(dir, { recursive: true, force: true, maxRetries: 10, retryDelay: 50 });
  }
});

function tempDir(prefix: string): string {
  const dir = mkdtempSync(join(tmpdir(), prefix));
  made.push(dir);
  return dir;
}

/** Asserts that `action` fails with the fsguard error `code`. */
async function refused(code: string, action: () => unknown): Promise<void> {
  await assert.rejects(
    async () => action(),
    (error: unknown) => error instanceof FsGuardError && error.code === code,
    `expected ${code}`,
  );
}

test("the server's guard is confined to its roots", async () => {
  await assertConfined(createGuard(tempDir('readr-guard-')));
});

test('nothing outside DATA_DIR can be read, written or deleted', async (t) => {
  const data = tempDir('readr-guard-data-');
  const outside = tempDir('readr-guard-outside-');
  const precious = join(outside, 'precious.txt');
  writeFileSync(precious, 'keep me');
  const guard = createGuard(data);

  await refused('outside-roots', () => guard.read(precious));
  await refused('outside-roots', () => guard.write(precious, 'overwritten'));
  await refused('outside-roots', () => guard.deleteFile(precious));
  // Climbing out with "..", from a path that starts inside.
  await refused('outside-roots', () => guard.deleteFile(join(data, 'tmp', '..', '..', basename(outside), 'precious.txt')));
  await guard.write(join(data, 'tmp', 'upload'), 'mine');
  await refused('outside-roots', () => guard.rename(join(data, 'tmp', 'upload'), join(outside, 'moved')));
  // DATA_DIR and its folders are roots: never deleted or moved.
  await refused('root-protected', () => guard.deleteTree(join(data, 'tmp')));
  await refused('root-protected', () => guard.rename(join(data, 'users'), join(data, 'tmp', 'users')));

  try {
    symlinkSync(outside, join(data, 'tmp', 'link'), 'junction');
  } catch {
    t.diagnostic('links cannot be created here; the link case is covered by assertConfined');
    return;
  }
  await assert.rejects(
    async () => guard.write(join(data, 'tmp', 'link', 'x.txt'), 'escaped'),
    (error: unknown) => error instanceof FsGuardError && ['outside-roots', 'link-in-path'].includes(error.code),
  );
  assert.equal(existsSync(join(outside, 'x.txt')), false);
  assert.equal(readFileSync(precious, 'utf8'), 'keep me');
});

test('each folder allows only what the server does there', async () => {
  const data = tempDir('readr-guard-perms-');
  const guard = createGuard(data);
  const blob = join(data, 'users', 'u1', 'files', 'ab', 'abc');
  await guard.createDir(join(data, 'users', 'u1', 'files', 'ab'), { parents: true });
  await guard.write(join(data, 'tmp', 'upload'), 'content');
  await guard.rename(join(data, 'tmp', 'upload'), blob);

  // Blobs never change and never move.
  await refused('permission-missing', () => guard.write(blob, 'changed'));
  await refused('permission-missing', () => guard.rename(blob, join(data, 'users', 'u1', 'other')));
  // Nothing directly in DATA_DIR is deleted.
  await guard.write(join(data, 'jwt-secret'), 'x'.repeat(48));
  await refused('permission-missing', () => guard.deleteFile(join(data, 'jwt-secret')));
  assert.equal(readFileSync(blob, 'utf8'), 'content');
});

test("recursive deletes stop before a folder that is not the server's", async () => {
  const data = tempDir('readr-guard-tree-');
  const guard = createGuard(data);
  const db = openDatabase(guard, join(data, 'readr.db'));
  try {
    const files = new FileStore(db, data, guard);
    const work = await files.createWorkDir('-test');
    await guard.write(join(work, 'page.png'), 'png');
    await files.removeWorkDir(work);
    assert.equal(existsSync(work), false);

    // A folder in tmp without the ownership marker is refused and left as it is.
    const foreign = join(data, 'tmp', 'foreign');
    mkdirSync(foreign);
    writeFileSync(join(foreign, 'keep.txt'), 'keep');
    await refused('marker-missing', () => files.removeWorkDir(foreign));
    await files.init();
    assert.equal(readFileSync(join(foreign, 'keep.txt'), 'utf8'), 'keep');

    // A user's folder that holds far more than the files table says is not deleted.
    const userFiles = join(data, 'users', 'u2', 'files', 'cd');
    mkdirSync(userFiles, { recursive: true });
    for (let i = 0; i < 120; i++) {
      writeFileSync(join(userFiles, `blob-${i}`), 'x');
    }
    await refused('delete-limit-exceeded', () => files.removeUser('u2', { count: 0, bytes: 0 }));
    assert.equal(existsSync(join(userFiles, 'blob-0')), true);
    await files.removeUser('u2', { count: 120, bytes: 120 });
    assert.equal(existsSync(join(data, 'users', 'u2')), false);
  } finally {
    db.close();
  }
});

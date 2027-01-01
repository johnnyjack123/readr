import assert from 'node:assert/strict';
import { chmod, mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';
import { loadConfig } from '../src/config.js';

// Windows ignores the write bit on folders, and root may write anywhere.
const posixUser = process.platform !== 'win32' && process.getuid?.() !== 0;

test('a data folder the server cannot write says how to fix it', { skip: !posixUser }, async () => {
  const dir = await mkdtemp(join(tmpdir(), 'readr-config-'));
  try {
    await chmod(dir, 0o555);
    assert.throws(
      () => loadConfig({ DATA_DIR: dir, JWT_SECRET: 'x'.repeat(48) }),
      (error: Error) => error.message.includes('not writable') && error.message.includes('chown'),
    );
  } finally {
    await chmod(dir, 0o755);
    await rm(dir, { recursive: true, force: true });
  }
});

test('a short JWT_SECRET is refused, a long one used', async () => {
  const dir = await mkdtemp(join(tmpdir(), 'readr-config-'));
  try {
    // "readr" as the secret: a captured token would give it away in a moment.
    assert.throws(() => loadConfig({ DATA_DIR: dir, JWT_SECRET: 'readr' }), /JWT_SECRET has 5 characters; use at least 32/);
    assert.equal(loadConfig({ DATA_DIR: dir, JWT_SECRET: 'k'.repeat(32) }).jwtSecret, 'k'.repeat(32));
  } finally {
    await rm(dir, { recursive: true, force: true });
  }
});

test('a writable data folder loads', async () => {
  const dir = await mkdtemp(join(tmpdir(), 'readr-config-'));
  try {
    assert.equal(loadConfig({ DATA_DIR: dir }).dataDir, dir);
  } finally {
    await rm(dir, { recursive: true, force: true });
  }
});

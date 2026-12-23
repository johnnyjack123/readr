import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { after, before, test } from 'node:test';
import { bearer, createTestServer, register, type TestServer } from './helpers.js';

const CLI = fileURLToPath(new URL('../src/cli.ts', import.meta.url));

interface CliResult {
  code: number | null;
  stdout: string;
  stderr: string;
}

let server: TestServer;

/** Runs the admin CLI in a child process against the test server's DATA_DIR. */
function cli(args: string[], stdin = '', dataDir = server.dataDir): Promise<CliResult> {
  return new Promise((resolve, reject) => {
    const child = spawn(process.execPath, ['--import', 'tsx', CLI, ...args], {
      env: { ...process.env, DATA_DIR: dataDir, LOG_LEVEL: 'silent' },
      stdio: ['pipe', 'pipe', 'pipe'],
    });
    let stdout = '';
    let stderr = '';
    child.stdout.on('data', (chunk: Buffer) => (stdout += chunk.toString()));
    child.stderr.on('data', (chunk: Buffer) => (stderr += chunk.toString()));
    child.on('error', reject);
    child.on('close', (code) => resolve({ code, stdout, stderr }));
    child.stdin.end(stdin);
  });
}

async function login(username: string, password: string) {
  return server.app.inject({ method: 'POST', url: '/api/auth/login', payload: { username, password, deviceName: 'Test' } });
}

before(async () => {
  server = await createTestServer();
  await register(server.app, 'root', 'root password 1');
});

after(async () => {
  await server.close();
});

test('user add creates accounts from a password on stdin', async () => {
  const added = await cli(['user', 'add', 'bob', '--display-name', 'Bob B.', '--password-stdin'], 'bob password 1\n');
  assert.equal(added.code, 0, added.stderr);
  assert.match(added.stdout, /Created user "bob"/);
  const bob = await login('bob', 'bob password 1');
  assert.equal(bob.statusCode, 200);
  assert.equal(bob.json().user.displayName, 'Bob B.');
  assert.equal(bob.json().user.isAdmin, false);

  const admin = await cli(['user', 'add', 'carol', '--admin', '--password-stdin'], 'carol password\r\n');
  assert.equal(admin.code, 0, admin.stderr);
  assert.match(admin.stdout, /\(admin\)/);
  assert.equal((await login('carol', 'carol password')).json().user.isAdmin, true);

  const taken = await cli(['user', 'add', 'BOB', '--password-stdin'], 'whatever123\n');
  assert.equal(taken.code, 1);
  assert.match(taken.stderr, /already taken/);

  const badName = await cli(['user', 'add', 'x', '--password-stdin'], 'whatever123\n');
  assert.equal(badName.code, 1);
  assert.match(badName.stderr, /3–32 characters/);

  const shortPassword = await cli(['user', 'add', 'dave', '--password-stdin'], 'short\n');
  assert.equal(shortPassword.code, 1);
  assert.match(shortPassword.stderr, /at least 8/);

  const noTty = await cli(['user', 'add', 'dave'], 'whatever123\n');
  assert.equal(noTty.code, 2);
  assert.match(noTty.stderr, /--password-stdin/);
  assert.equal(server.services.users.findByUsername('dave'), null);
});

test('user list prints every account', async () => {
  const listed = await cli(['user', 'list']);
  assert.equal(listed.code, 0, listed.stderr);
  const lines = listed.stdout.trim().split('\n');
  assert.match(lines[0] ?? '', /^USERNAME\s+DISPLAY NAME\s+ADMIN\s+DEVICES\s+STORAGE\s+LAST SEEN\s+CREATED$/);
  assert.deepEqual(
    lines.slice(1).map((line) => line.split(/\s+/)[0]),
    ['bob', 'carol', 'root'],
  );
});

test('user passwd resets the password and signs out all devices', async () => {
  const { token } = (await login('bob', 'bob password 1')).json() as { token: string };
  const changed = await cli(['user', 'passwd', 'bob', '--password-stdin'], 'new bob password\n');
  assert.equal(changed.code, 0, changed.stderr);
  assert.equal((await server.app.inject({ method: 'GET', url: '/api/auth/me', headers: bearer(token) })).statusCode, 401);
  assert.equal((await login('bob', 'bob password 1')).statusCode, 401);
  assert.equal((await login('bob', 'new bob password')).statusCode, 200);

  const unknown = await cli(['user', 'passwd', 'nobody', '--password-stdin'], 'whatever123\n');
  assert.equal(unknown.code, 1);
  assert.match(unknown.stderr, /No user named "nobody"/);
});

test('user admin toggles admin rights but keeps one admin', async () => {
  assert.equal((await cli(['user', 'admin', 'bob', 'on'])).code, 0);
  assert.equal(server.services.users.findByUsername('bob')?.user.isAdmin, true);
  assert.equal((await cli(['user', 'admin', 'root', 'off'])).code, 0);
  assert.equal((await cli(['user', 'admin', 'carol', 'off'])).code, 0);

  const last = await cli(['user', 'admin', 'bob', 'off']);
  assert.equal(last.code, 1);
  assert.match(last.stderr, /at least one admin/);
  assert.equal(server.services.users.findByUsername('bob')?.user.isAdmin, true);

  const usage = await cli(['user', 'admin', 'bob', 'maybe']);
  assert.equal(usage.code, 2);
});

test('user delete removes the account; the last admin stays', async () => {
  const last = await cli(['user', 'delete', 'bob', '--yes']);
  assert.equal(last.code, 1);
  assert.match(last.stderr, /at least one admin/);

  const deleted = await cli(['user', 'delete', 'carol']);
  assert.equal(deleted.code, 0, deleted.stderr);
  assert.match(deleted.stdout, /Deleted "carol"/);
  assert.equal(server.services.users.findByUsername('carol'), null);
});

test('registration shows, opens and closes self-registration', async () => {
  const shown = await cli(['registration']);
  assert.equal(shown.code, 0, shown.stderr);
  assert.match(shown.stdout, /Registration is (open|closed)\./);

  const closed = await cli(['registration', 'closed']);
  assert.equal(closed.code, 0, closed.stderr);
  assert.match(closed.stdout, /Registration is closed\./);
  assert.equal(server.services.settings.registrationOpen(), false);
  const refused = await server.app.inject({
    method: 'POST',
    url: '/api/auth/register',
    payload: { username: 'eve', password: 'eve password 1', deviceName: 'Test' },
  });
  assert.equal(refused.statusCode, 403);

  const opened = await cli(['registration', 'open']);
  assert.match(opened.stdout, /Registration is open\./);
  assert.equal(server.services.settings.registrationOpen(), true);

  const wrong = await cli(['registration', 'maybe']);
  assert.equal(wrong.code, 2);
});

test('usage errors and a missing database exit with clear codes', async () => {
  for (const args of [[], ['users', 'list'], ['user', 'frobnicate'], ['user', 'list', '--bogus'], ['user', 'add']]) {
    const result = await cli(args);
    assert.equal(result.code, 2, args.join(' '));
  }
  const help = await cli(['--help']);
  assert.equal(help.code, 0);
  assert.match(help.stdout, /readr-admin user/);

  const emptyDir = await mkdtemp(join(tmpdir(), 'readr-cli-'));
  try {
    const missing = await cli(['user', 'list'], '', emptyDir);
    assert.equal(missing.code, 1);
    assert.match(missing.stderr, /No database/);
  } finally {
    await rm(emptyDir, { recursive: true, force: true });
  }
});

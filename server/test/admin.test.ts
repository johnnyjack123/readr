import assert from 'node:assert/strict';
import { existsSync } from 'node:fs';
import { test } from 'node:test';
import { bearer, clock, createTestServer, register, sha256, syncCall, upload, type TestServer } from './helpers.js';

interface AdminUser {
  id: string;
  username: string;
  displayName: string;
  isAdmin: boolean;
  createdAt: number;
  lastSeenAt: number | null;
  sessionCount: number;
  storageBytes: number;
}

/** Server with an admin `root` and a regular user `bob` (registration open for setup). */
async function setup(): Promise<{ server: TestServer; admin: string; adminId: string; user: string; userId: string }> {
  const server = await createTestServer({ allowRegistration: true });
  const root = await register(server.app, 'root', 'root password 1');
  const bob = await register(server.app, 'bob', 'bob password 1');
  return { server, admin: root.token, adminId: root.userId, user: bob.token, userId: bob.userId };
}

function call(server: TestServer, token: string | null, method: 'GET' | 'POST' | 'PATCH' | 'DELETE', url: string, payload?: Record<string, unknown>) {
  return server.app.inject({ method, url, headers: token ? bearer(token) : {}, ...(payload ? { payload } : {}) });
}

async function login(server: TestServer, username: string, password: string) {
  return server.app.inject({ method: 'POST', url: '/api/auth/login', payload: { username, password, deviceName: 'Test' } });
}

test('admin endpoints require an authenticated admin', async () => {
  const { server, user, userId } = await setup();
  try {
    const requests: [method: 'GET' | 'POST' | 'PATCH' | 'DELETE', url: string, payload?: Record<string, unknown>][] = [
      ['GET', '/api/admin/users'],
      ['POST', '/api/admin/users', { username: 'mallory', password: 'mallory password' }],
      ['PATCH', `/api/admin/users/${userId}`, { isAdmin: true }],
      ['DELETE', `/api/admin/users/${userId}`],
    ];
    for (const [method, url, payload] of requests) {
      const forbidden = await call(server, user, method, url, payload);
      assert.equal(forbidden.statusCode, 403, `${method} ${url}`);
      assert.equal(forbidden.json().error, 'forbidden');

      const anonymous = await call(server, null, method, url, payload);
      assert.equal(anonymous.statusCode, 401, `${method} ${url}`);
    }
    assert.equal(server.services.users.findById(userId)?.isAdmin, false);
    assert.equal(server.services.users.findByUsername('mallory'), null);
  } finally {
    await server.close();
  }
});

test('the user list shows activity and storage per user, sorted by username', async () => {
  const { server, admin, adminId, user, userId } = await setup();
  try {
    await upload(server.app, user, Buffer.from('twelve bytes'), 'text/plain', 'a.txt');
    await upload(server.app, user, Buffer.from('another 15 b.'), 'text/plain', 'b.txt');
    await login(server, 'bob', 'bob password 1');
    await call(server, admin, 'POST', '/api/admin/users', { username: 'Anna', password: 'anna password' });

    const res = await call(server, admin, 'GET', '/api/admin/users');
    assert.equal(res.statusCode, 200, res.body);
    const users = res.json().users as AdminUser[];
    assert.deepEqual(
      users.map((u) => u.username),
      ['Anna', 'bob', 'root'],
    );
    const bob = users.find((u) => u.id === userId);
    assert.deepEqual(Object.keys(bob ?? {}).sort(), [
      'createdAt',
      'displayName',
      'id',
      'isAdmin',
      'lastSeenAt',
      'sessionCount',
      'storageBytes',
      'username',
    ]);
    assert.equal(bob?.sessionCount, 2);
    assert.equal(bob?.storageBytes, 12 + 13);
    assert.equal(typeof bob?.lastSeenAt, 'number');
    assert.equal(bob?.isAdmin, false);

    const anna = users.find((u) => u.username === 'Anna');
    assert.equal(anna?.sessionCount, 0);
    assert.equal(anna?.lastSeenAt, null);
    assert.equal(anna?.storageBytes, 0);
    assert.equal(users.find((u) => u.id === adminId)?.isAdmin, true);
  } finally {
    await server.close();
  }
});

test('admins create users even while registration is closed', async () => {
  const server = await createTestServer();
  try {
    const { token } = await register(server.app, 'root', 'root password 1');
    const closed = await server.app.inject({ method: 'POST', url: '/api/auth/register', payload: { username: 'carol', password: 'carol password' } });
    assert.equal(closed.json().error, 'registration_closed');

    const created = await call(server, token, 'POST', '/api/admin/users', { username: 'carol', password: 'carol password', displayName: ' Carol ' });
    assert.equal(created.statusCode, 201, created.body);
    const user = created.json().user;
    assert.equal(user.username, 'carol');
    assert.equal(user.displayName, 'Carol');
    assert.equal(user.isAdmin, false);
    assert.equal(typeof user.createdAt, 'number');
    assert.equal((await login(server, 'carol', 'carol password')).statusCode, 200);

    const second = await call(server, token, 'POST', '/api/admin/users', { username: 'dave', password: 'dave password', isAdmin: true });
    assert.equal(second.statusCode, 201);
    assert.equal(second.json().user.isAdmin, true);
    assert.equal(second.json().user.displayName, 'dave');

    const taken = await call(server, token, 'POST', '/api/admin/users', { username: 'CAROL', password: 'carol password' });
    assert.equal(taken.statusCode, 409);
    assert.equal(taken.json().error, 'username_taken');

    for (const payload of [
      { username: 'ab', password: 'long enough' },
      { username: 'has space', password: 'long enough' },
      { username: 'erin', password: 'short' },
      { username: 'erin' },
    ]) {
      const invalid = await call(server, token, 'POST', '/api/admin/users', payload);
      assert.equal(invalid.statusCode, 400, JSON.stringify(payload));
      assert.equal(invalid.json().error, 'invalid_request');
    }
  } finally {
    await server.close();
  }
});

test('admins change display name, admin rights and passwords', async () => {
  const { server, admin, adminId, user, userId } = await setup();
  try {
    const renamed = await call(server, admin, 'PATCH', `/api/admin/users/${userId}`, { displayName: 'Bob B.' });
    assert.equal(renamed.statusCode, 200, renamed.body);
    assert.equal(renamed.json().user.displayName, 'Bob B.');
    assert.equal(renamed.json().user.isAdmin, false);

    const reset = await call(server, admin, 'PATCH', `/api/admin/users/${userId}`, { displayName: '  ' });
    assert.equal(reset.json().user.displayName, 'bob', 'a blank display name falls back to the username');

    const short = await call(server, admin, 'PATCH', `/api/admin/users/${userId}`, { password: 'short' });
    assert.equal(short.statusCode, 400);
    assert.equal(short.json().error, 'invalid_request');

    const newPassword = await call(server, admin, 'PATCH', `/api/admin/users/${userId}`, { password: 'reset by admin' });
    assert.equal(newPassword.statusCode, 200);
    const signedOut = await call(server, user, 'GET', '/api/auth/me');
    assert.equal(signedOut.statusCode, 401);
    assert.equal(signedOut.json().error, 'session_revoked');
    assert.equal((await login(server, 'bob', 'bob password 1')).statusCode, 401);
    assert.equal((await login(server, 'bob', 'reset by admin')).statusCode, 200);
    assert.equal((await call(server, admin, 'GET', '/api/auth/me')).statusCode, 200, 'the admin stays signed in');

    const lastAdmin = await call(server, admin, 'PATCH', `/api/admin/users/${adminId}`, { isAdmin: false });
    assert.equal(lastAdmin.statusCode, 409);
    assert.equal(lastAdmin.json().error, 'last_admin');

    const promoted = await call(server, admin, 'PATCH', `/api/admin/users/${userId}`, { isAdmin: true });
    assert.equal(promoted.json().user.isAdmin, true);
    const demoteSelf = await call(server, admin, 'PATCH', `/api/admin/users/${adminId}`, { isAdmin: false });
    assert.equal(demoteSelf.statusCode, 200, 'allowed once another admin exists');
    assert.equal(demoteSelf.json().user.isAdmin, false);
    const nowForbidden = await call(server, admin, 'GET', '/api/admin/users');
    assert.equal(nowForbidden.statusCode, 403);

    const bobToken = ((await login(server, 'bob', 'reset by admin')).json() as { token: string }).token;
    const unknown = await call(server, bobToken, 'PATCH', '/api/admin/users/00000000-0000-0000-0000-000000000000', { isAdmin: true });
    assert.equal(unknown.statusCode, 404);
    assert.equal(unknown.json().error, 'not_found');
  } finally {
    await server.close();
  }
});

test('deleting a user removes all of their data', async () => {
  const { server, admin, adminId, user, userId } = await setup();
  try {
    const text = Buffer.from('Ein Brief über Bibliotheken und verregnete Dienstage.\n', 'utf8');
    const hash = await upload(server.app, user, text, 'text/plain', 'brief.txt');
    const fields = { format: 'txt', fileHash: sha256(text), title: 'Brief' };
    await syncCall(server.app, user, {
      device: 'aaaaaaaa',
      cursor: 0,
      changes: [{ type: 'book', id: 'b1', fields, clocks: Object.fromEntries(Object.keys(fields).map((k) => [k, clock(Date.now())])) }],
    });
    await server.services.search.idle();
    const { db } = server.services;
    const count = (table: string): number =>
      (db.prepare(`SELECT count(*) AS n FROM ${table} WHERE user_id = ?`).get(userId) as { n: number }).n;
    assert.ok(count('search_docs') > 0, 'precondition: the book is indexed');
    assert.ok(existsSync(server.services.files.pathOf(userId, hash)));

    const self = await call(server, admin, 'DELETE', `/api/admin/users/${adminId}`);
    assert.equal(self.statusCode, 409);
    assert.equal(self.json().error, 'cannot_delete_self');

    const unknown = await call(server, admin, 'DELETE', '/api/admin/users/00000000-0000-0000-0000-000000000000');
    assert.equal(unknown.statusCode, 404);
    assert.equal(unknown.json().error, 'not_found');

    const deleted = await call(server, admin, 'DELETE', `/api/admin/users/${userId}`);
    assert.equal(deleted.statusCode, 200, deleted.body);
    assert.deepEqual(deleted.json(), { ok: true });

    assert.equal(server.services.users.findById(userId), null);
    for (const table of ['sessions', 'records', 'user_seq', 'files', 'conversions', 'ocr_jobs', 'search_docs', 'search_state']) {
      assert.equal(count(table), 0, table);
    }
    assert.equal(existsSync(server.services.files.userDir(userId)), false, 'blobs are removed from disk');
    assert.deepEqual(server.services.search.search(userId, 'Bibliotheken', 10), []);

    const gone = await call(server, user, 'GET', '/api/auth/me');
    assert.equal(gone.statusCode, 401);
    assert.equal((await login(server, 'bob', 'bob password 1')).statusCode, 401);
  } finally {
    await server.close();
  }
});

test('the last admin cannot be deleted', async () => {
  const { server, adminId } = await setup();
  try {
    // Over HTTP the only admin could only delete themselves (cannot_delete_self); the CLI
    // acts without an actor and hits this rule.
    await assert.rejects(server.services.admin.delete(adminId, null), { statusCode: 409, code: 'last_admin' });
    assert.notEqual(server.services.users.findById(adminId), null);
  } finally {
    await server.close();
  }
});

test('admins open and close registration at runtime, over the environment default', async () => {
  const { server, admin, user } = await setup();
  try {
    assert.equal((await call(server, user, 'GET', '/api/admin/settings')).statusCode, 403);
    assert.deepEqual((await call(server, admin, 'GET', '/api/admin/settings')).json(), { registrationOpen: true });

    const closed = await call(server, admin, 'PATCH', '/api/admin/settings', { registrationOpen: false });
    assert.deepEqual(closed.json(), { registrationOpen: false });
    assert.equal((await server.app.inject({ method: 'GET', url: '/api/health' })).json().registrationOpen, false);
    const rejected = await server.app.inject({
      method: 'POST',
      url: '/api/auth/register',
      payload: { username: 'carol', password: 'carol password 1' },
    });
    assert.equal(rejected.statusCode, 403);
    assert.equal(rejected.json().error, 'registration_closed');

    await call(server, admin, 'PATCH', '/api/admin/settings', { registrationOpen: true });
    const carol = await server.app.inject({
      method: 'POST',
      url: '/api/auth/register',
      payload: { username: 'carol', password: 'carol password 1' },
    });
    assert.equal(carol.statusCode, 201);
    assert.equal(carol.json().user.isAdmin, false);

    const bad = await call(server, admin, 'PATCH', '/api/admin/settings', { registrationOpen: 'yes' });
    assert.equal(bad.statusCode, 400);
  } finally {
    await server.close();
  }
});

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { bearer, createTestServer, register, type TestServer } from './helpers.js';

const DAY_MS = 24 * 60 * 60 * 1000;

function setLastSeen(server: TestServer, sessionId: string, lastSeenAt: number): void {
  server.services.db.prepare('UPDATE sessions SET last_seen_at = ? WHERE id = ?').run(lastSeenAt, sessionId);
}

async function login(server: TestServer, username: string, password: string, deviceName = 'Laptop') {
  return server.app.inject({ method: 'POST', url: '/api/auth/login', payload: { username, password, deviceName } });
}

test('sessions idle longer than SESSION_TTL_DAYS expire, then count as revoked', async () => {
  const server = await createTestServer({ sessionTtlDays: 30 });
  try {
    const { token, sessionId } = await register(server.app, 'alice', 'correct horse battery');
    const other = (await login(server, 'alice', 'correct horse battery')).json() as { token: string; sessionId: string };

    // Just inside the window: still valid, and the request slides the window forward.
    setLastSeen(server, sessionId, Date.now() - 29 * DAY_MS);
    const fresh = await server.app.inject({ method: 'GET', url: '/api/auth/me', headers: bearer(token) });
    assert.equal(fresh.statusCode, 200);
    assert.ok((server.services.users.findSession(sessionId)?.lastSeenAt ?? 0) > Date.now() - 60_000);

    setLastSeen(server, other.sessionId, Date.now() - 31 * DAY_MS);
    const listed = await server.app.inject({ method: 'GET', url: '/api/auth/sessions', headers: bearer(token) });
    assert.deepEqual(
      (listed.json().sessions as { id: string }[]).map((s) => s.id),
      [sessionId],
      'expired sessions are not listed',
    );

    const expired = await server.app.inject({ method: 'GET', url: '/api/auth/me', headers: bearer(other.token) });
    assert.equal(expired.statusCode, 401);
    assert.equal(expired.json().error, 'session_expired');
    assert.notEqual(server.services.users.findSession(other.sessionId)?.revokedAt, null, 'the expired session is revoked');

    const again = await server.app.inject({ method: 'GET', url: '/api/auth/me', headers: bearer(other.token) });
    assert.equal(again.statusCode, 401);
    assert.equal(again.json().error, 'session_revoked');
  } finally {
    await server.close();
  }
});

test('the default session TTL is 180 days', async () => {
  const server = await createTestServer();
  try {
    const { token, sessionId } = await register(server.app);
    setLastSeen(server, sessionId, Date.now() - 179 * DAY_MS);
    assert.equal((await server.app.inject({ method: 'GET', url: '/api/auth/me', headers: bearer(token) })).statusCode, 200);

    setLastSeen(server, sessionId, Date.now() - 181 * DAY_MS);
    const res = await server.app.inject({ method: 'GET', url: '/api/auth/me', headers: bearer(token) });
    assert.equal(res.json().error, 'session_expired');
  } finally {
    await server.close();
  }
});

test('changing the password keeps the current device and signs out all others', async () => {
  const server = await createTestServer();
  try {
    const { token, sessionId } = await register(server.app, 'alice', 'correct horse battery');
    const other = (await login(server, 'alice', 'correct horse battery', 'Phone')).json() as { token: string };
    const change = (payload: Record<string, unknown>) =>
      server.app.inject({ method: 'POST', url: '/api/auth/password', headers: bearer(token), payload });

    const wrong = await change({ currentPassword: 'not my password', newPassword: 'a brand new secret' });
    assert.equal(wrong.statusCode, 401);
    assert.equal(wrong.json().error, 'invalid_credentials');

    for (const payload of [{ currentPassword: 'correct horse battery', newPassword: 'short' }, { currentPassword: 'correct horse battery' }]) {
      const invalid = await change(payload);
      assert.equal(invalid.statusCode, 400, JSON.stringify(payload));
      assert.equal(invalid.json().error, 'invalid_request');
    }

    const ok = await change({ currentPassword: 'correct horse battery', newPassword: 'a brand new secret' });
    assert.equal(ok.statusCode, 200, ok.body);
    assert.deepEqual(ok.json(), { ok: true });

    const me = await server.app.inject({ method: 'GET', url: '/api/auth/me', headers: bearer(token) });
    assert.equal(me.statusCode, 200, 'the calling session stays valid');
    const sessions = await server.app.inject({ method: 'GET', url: '/api/auth/sessions', headers: bearer(token) });
    assert.deepEqual((sessions.json().sessions as { id: string }[]).map((s) => s.id), [sessionId]);

    const revoked = await server.app.inject({ method: 'GET', url: '/api/auth/me', headers: bearer(other.token) });
    assert.equal(revoked.statusCode, 401);
    assert.equal(revoked.json().error, 'session_revoked');

    assert.equal((await login(server, 'alice', 'correct horse battery')).statusCode, 401);
    assert.equal((await login(server, 'alice', 'a brand new secret')).statusCode, 200);

    const unauthenticated = await server.app.inject({
      method: 'POST',
      url: '/api/auth/password',
      payload: { currentPassword: 'a brand new secret', newPassword: 'another new secret' },
    });
    assert.equal(unauthenticated.statusCode, 401);
  } finally {
    await server.close();
  }
});

test('password changes are rate limited like login', async () => {
  const server = await createTestServer();
  try {
    const { token } = await register(server.app);
    const statuses: number[] = [];
    for (let i = 0; i < 11; i++) {
      const res = await server.app.inject({
        method: 'POST',
        url: '/api/auth/password',
        headers: bearer(token),
        payload: { currentPassword: 'x', newPassword: 'too-short-x' },
      });
      statuses.push(res.statusCode);
    }
    assert.deepEqual(statuses.slice(0, 10), Array<number>(10).fill(401));
    assert.equal(statuses[10], 429);
  } finally {
    await server.close();
  }
});

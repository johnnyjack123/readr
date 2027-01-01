import assert from 'node:assert/strict';
import { test } from 'node:test';
import { bearer, createTestServer, register } from './helpers.js';

test('first user becomes admin and closes registration', async () => {
  const server = await createTestServer();
  try {
    const health1 = await server.app.inject({ method: 'GET', url: '/api/health' });
    assert.equal(health1.json().registrationOpen, true);

    const res = await server.app.inject({
      method: 'POST',
      url: '/api/auth/register',
      payload: { username: 'Admin.User', password: 'supersecret', displayName: 'Ada' },
    });
    assert.equal(res.statusCode, 201);
    const body = res.json();
    assert.equal(body.user.isAdmin, true);
    assert.equal(body.user.displayName, 'Ada');
    assert.equal(body.user.username, 'Admin.User');
    assert.equal(typeof body.user.createdAt, 'number');
    assert.ok(body.token);

    const health2 = await server.app.inject({ method: 'GET', url: '/api/health' });
    assert.equal(health2.json().registrationOpen, false);

    const second = await server.app.inject({ method: 'POST', url: '/api/auth/register', payload: { username: 'eve', password: 'supersecret' } });
    assert.equal(second.statusCode, 403);
    assert.equal(second.json().error, 'registration_closed');
  } finally {
    await server.close();
  }
});

test('open registration creates non-admin users and rejects duplicates', async () => {
  const server = await createTestServer({ allowRegistration: true });
  try {
    await register(server.app, 'first');
    const res = await server.app.inject({ method: 'POST', url: '/api/auth/register', payload: { username: 'second', password: 'supersecret' } });
    assert.equal(res.statusCode, 201);
    assert.equal(res.json().user.isAdmin, false);

    const dup = await server.app.inject({ method: 'POST', url: '/api/auth/register', payload: { username: 'SECOND', password: 'supersecret' } });
    assert.equal(dup.statusCode, 409);
    assert.equal(dup.json().error, 'username_taken');
  } finally {
    await server.close();
  }
});

test('registration validates username and password', async () => {
  const server = await createTestServer();
  try {
    for (const payload of [
      { username: 'ab', password: 'supersecret' },
      { username: 'has space', password: 'supersecret' },
      { username: 'valid', password: 'short' },
    ]) {
      const res = await server.app.inject({ method: 'POST', url: '/api/auth/register', payload });
      assert.equal(res.statusCode, 400, JSON.stringify(payload));
      assert.equal(res.json().error, 'invalid_request');
    }
  } finally {
    await server.close();
  }
});

test('login, me, sessions and revocation', async () => {
  const server = await createTestServer();
  try {
    await register(server.app, 'alice', 'correct horse battery');

    const wrong = await server.app.inject({
      method: 'POST',
      url: '/api/auth/login',
      payload: { username: 'alice', password: 'wrong password', deviceName: 'Pixel' },
    });
    assert.equal(wrong.statusCode, 401);
    assert.equal(wrong.json().error, 'invalid_credentials');

    const unknown = await server.app.inject({
      method: 'POST',
      url: '/api/auth/login',
      payload: { username: 'nobody', password: 'whatever123', deviceName: 'Pixel' },
    });
    assert.equal(unknown.statusCode, 401);

    const login = await server.app.inject({
      method: 'POST',
      url: '/api/auth/login',
      payload: { username: 'ALICE', password: 'correct horse battery', deviceName: 'Chrome – Windows' },
    });
    assert.equal(login.statusCode, 200);
    const { token, sessionId, user } = login.json();
    assert.equal(user.username, 'alice');

    const me = await server.app.inject({ method: 'GET', url: '/api/auth/me', headers: bearer(token) });
    assert.equal(me.statusCode, 200);
    assert.equal(me.json().user.id, user.id);

    const sessions = await server.app.inject({ method: 'GET', url: '/api/auth/sessions', headers: bearer(token) });
    const list = sessions.json().sessions as { id: string; deviceName: string; current: boolean }[];
    assert.equal(list.length, 2);
    assert.deepEqual(list.find((s) => s.current)?.deviceName, 'Chrome – Windows');
    assert.equal(list.find((s) => s.current)?.id, sessionId);

    const revoke = await server.app.inject({ method: 'DELETE', url: `/api/auth/sessions/${sessionId}`, headers: bearer(token) });
    assert.equal(revoke.statusCode, 200);
    assert.deepEqual(revoke.json(), { ok: true });

    const after = await server.app.inject({ method: 'GET', url: '/api/auth/me', headers: bearer(token) });
    assert.equal(after.statusCode, 401);
    assert.equal(after.json().error, 'session_revoked');
  } finally {
    await server.close();
  }
});

test('tampered and missing tokens are rejected', async () => {
  const server = await createTestServer();
  try {
    const { token } = await register(server.app);
    const tampered = `${token.slice(0, -2)}xx`;
    for (const headers of [{}, bearer(tampered), { authorization: 'Basic abc' }]) {
      const res = await server.app.inject({ method: 'GET', url: '/api/auth/me', headers });
      assert.equal(res.statusCode, 401);
    }
  } finally {
    await server.close();
  }
});

test('health reports converters and CORS lets the extension in', async () => {
  const server = await createTestServer();
  try {
    const res = await server.app.inject({ method: 'GET', url: '/api/health', headers: { origin: 'chrome-extension://abc' } });
    assert.deepEqual(res.json(), {
      name: 'readr',
      version: '1.1.0',
      release: null,
      registrationOpen: true,
      converters: { ebook: false, rar: false, ocr: false },
    });
    assert.equal(res.headers['access-control-allow-origin'], 'chrome-extension://abc');

    const preflight = await server.app.inject({
      method: 'OPTIONS',
      url: '/api/files/abc',
      headers: {
        origin: 'chrome-extension://abc',
        'access-control-request-method': 'PUT',
        'access-control-request-headers': 'authorization,x-file-name',
        'access-control-request-private-network': 'true',
      },
    });
    assert.equal(preflight.statusCode, 204);
    assert.match(String(preflight.headers['access-control-allow-headers']), /X-File-Name/);
    assert.equal(preflight.headers['access-control-allow-private-network'], 'true');

    const missing = await server.app.inject({ method: 'GET', url: '/api/nope' });
    assert.equal(missing.statusCode, 404);
    assert.equal(missing.json().error, 'not_found');
  } finally {
    await server.close();
  }
});

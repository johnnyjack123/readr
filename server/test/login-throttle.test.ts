import assert from 'node:assert/strict';
import { test } from 'node:test';
import { LoginThrottle, MAX_LOGIN_FAILURES } from '../src/auth/loginThrottle.js';
import { parseTrustProxy } from '../src/config.js';
import { createTestServer, register } from './helpers.js';

async function login(server: Awaited<ReturnType<typeof createTestServer>>, username: string, password: string, from: { remoteAddress?: string; forwardedFor?: string } = {}) {
  return server.app.inject({
    method: 'POST',
    url: '/api/auth/login',
    payload: { username, password },
    ...(from.remoteAddress ? { remoteAddress: from.remoteAddress } : {}),
    ...(from.forwardedFor ? { headers: { 'x-forwarded-for': from.forwardedFor } } : {}),
  });
}

test('wrong passwords from many addresses lock the account for a while', async () => {
  const server = await createTestServer({ allowRegistration: true });
  try {
    await register(server.app, 'alice', 'correct horse battery');
    // A new address for every try, so the per-IP limit never sees more than one.
    for (let i = 0; i < MAX_LOGIN_FAILURES; i++) {
      const res = await login(server, 'Alice', `guess ${i}`, { remoteAddress: `10.0.0.${i + 1}` });
      assert.equal(res.statusCode, 401);
    }
    const locked = await login(server, 'alice', 'correct horse battery', { remoteAddress: '10.0.1.1' });
    assert.equal(locked.statusCode, 429);
    assert.equal(locked.json().error, 'rate_limited');
    assert.ok(Number(locked.headers['retry-after']) > 0);

    // Unknown names lock the same way, so the lock does not reveal which names exist.
    for (let i = 0; i < MAX_LOGIN_FAILURES; i++) {
      await login(server, 'nobody', 'x', { remoteAddress: `10.0.2.${i + 1}` });
    }
    assert.equal((await login(server, 'nobody', 'x', { remoteAddress: '10.0.3.1' })).statusCode, 429);
  } finally {
    await server.close();
  }
});

test('the lock ends after 15 minutes and a correct password clears the count', () => {
  const clock = { now: 0 };
  const throttle = new LoginThrottle(() => clock.now);
  for (let i = 0; i < MAX_LOGIN_FAILURES - 1; i++) {
    throttle.failed('bob');
  }
  assert.equal(throttle.retryAfter('bob'), 0);
  throttle.succeeded('bob');
  throttle.failed('bob');
  assert.equal(throttle.retryAfter('bob'), 0, 'the count started over');

  for (let i = 0; i < MAX_LOGIN_FAILURES; i++) {
    throttle.failed('carol');
  }
  assert.equal(throttle.retryAfter('CAROL'), 15 * 60 * 1000);
  clock.now = 15 * 60 * 1000;
  assert.equal(throttle.retryAfter('carol'), 0);
});

test('registration that is closed is refused before any hashing', async () => {
  const server = await createTestServer();
  try {
    await register(server.app, 'admin-first', 'correct horse battery');
    const res = await server.app.inject({ method: 'POST', url: '/api/auth/register', payload: { username: 'eve', password: 'correct horse battery' } });
    assert.equal(res.statusCode, 403);
    assert.equal(res.json().error, 'registration_closed');
  } finally {
    await server.close();
  }
});

test('TRUST_PROXY=true believes only the entry the proxy added', async () => {
  const server = await createTestServer({ allowRegistration: true, trustProxy: parseTrustProxy('true') });
  try {
    // A client that writes its own X-Forwarded-For; the proxy appends the real address.
    const statuses: number[] = [];
    for (let i = 0; i < 11; i++) {
      const res = await login(server, `user${i}`, 'x', { remoteAddress: '172.18.0.2', forwardedFor: `203.0.113.${i}, 192.168.1.50` });
      statuses.push(res.statusCode);
    }
    assert.deepEqual(statuses, [...Array<number>(10).fill(401), 429], 'one client, one limit');
  } finally {
    await server.close();
  }
});

test('TRUST_PROXY takes a hop count or the proxies\u2019 addresses', () => {
  assert.equal(parseTrustProxy(undefined), false);
  assert.equal(parseTrustProxy('false'), false);
  assert.equal(parseTrustProxy('0'), false);
  assert.equal(parseTrustProxy('true'), 1);
  assert.equal(parseTrustProxy('1'), 1);
  assert.equal(parseTrustProxy('2'), 2);
  assert.equal(parseTrustProxy(' 172.18.0.0/16, 10.0.0.5 ,loopback,::1,fd00::/8 '), '172.18.0.0/16,10.0.0.5,loopback,::1,fd00::/8');
  for (const bad of ['proxy.local', '10.0.0.0/33', '::1/129', '10.0.0.1/8/8', 'yes please']) {
    assert.throws(() => parseTrustProxy(bad), /TRUST_PROXY/, bad);
  }
});

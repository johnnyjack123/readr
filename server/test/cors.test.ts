import assert from 'node:assert/strict';
import { test } from 'node:test';
import { parseCorsOrigins } from '../src/config.js';
import { createTestServer, register } from './helpers.js';

/** The preflight Chrome sends before a page posts JSON to a server on the home network. */
function preflight(origin: string) {
  return {
    method: 'OPTIONS' as const,
    url: '/api/auth/login',
    headers: {
      origin,
      'access-control-request-method': 'POST',
      'access-control-request-headers': 'content-type',
      'access-control-request-private-network': 'true',
    },
  };
}

test('a website the user opens can neither reach nor read the server', async () => {
  const server = await createTestServer();
  try {
    // Any page on the internet could otherwise guess passwords from inside the home network.
    const asked = await server.app.inject(preflight('https://evil.example'));
    assert.equal(asked.headers['access-control-allow-origin'], undefined);
    assert.equal(asked.headers['access-control-allow-private-network'], undefined);

    const read = await server.app.inject({ method: 'GET', url: '/api/health', headers: { origin: 'https://evil.example' } });
    assert.equal(read.statusCode, 200, 'the answer is sent, but the browser keeps it from the page');
    assert.equal(read.headers['access-control-allow-origin'], undefined);
  } finally {
    await server.close();
  }
});

test('the extension, listed origins and the web app itself keep working', async () => {
  const server = await createTestServer({ corsOrigins: ['https://readr.example'] });
  try {
    for (const origin of ['chrome-extension://abcdefghijklmnopabcdefghijklmnop', 'https://readr.example']) {
      const asked = await server.app.inject(preflight(origin));
      assert.equal(asked.headers['access-control-allow-origin'], origin, origin);
      assert.equal(asked.headers['access-control-allow-private-network'], 'true', origin);
    }
    // The server's own web app is the same origin: the browser applies no CORS to it.
    const { token } = await register(server.app);
    assert.ok(token);
  } finally {
    await server.close();
  }
});

test('CORS_ORIGINS takes origins only', () => {
  assert.deepEqual(parseCorsOrigins(undefined), []);
  assert.deepEqual(parseCorsOrigins(' https://Readr.Example/ , http://localhost:5000'), ['https://readr.example', 'http://localhost:5000']);
  for (const bad of ['*', 'readr.example', 'https://readr.example/app', 'ftp://readr.example', 'https://readr.example?x=1']) {
    assert.throws(() => parseCorsOrigins(bad), /CORS_ORIGINS/, bad);
  }
});

import assert from 'node:assert/strict';
import { mkdtemp, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';
import { createTestServer } from './helpers.js';

const INDEX_HTML = '<!doctype html><title>readr</title><script src="main.dart.js"></script>';

test('a web build in STATIC_DIR is served with SPA fallback, the API keeps priority', async () => {
  const webDir = await mkdtemp(join(tmpdir(), 'readr-web-'));
  await writeFile(join(webDir, 'index.html'), INDEX_HTML);
  await writeFile(join(webDir, 'main.dart.js'), 'console.log("readr")');
  const server = await createTestServer({ staticDir: webDir });
  try {
    const root = await server.app.inject({ method: 'GET', url: '/' });
    assert.equal(root.statusCode, 200);
    assert.equal(root.body, INDEX_HTML);

    const script = await server.app.inject({ method: 'GET', url: '/main.dart.js' });
    assert.equal(script.statusCode, 200);
    assert.match(String(script.headers['content-type']), /javascript/);

    const deepLink = await server.app.inject({ method: 'GET', url: '/library/book-42?tab=notes' });
    assert.equal(deepLink.statusCode, 200);
    assert.equal(deepLink.body, INDEX_HTML);
    assert.equal(deepLink.headers['cache-control'], 'no-cache');

    const health = await server.app.inject({ method: 'GET', url: '/api/health' });
    assert.equal(health.json().name, 'readr');

    for (const [method, url] of [
      ['GET', '/api/nope'],
      ['GET', '/api'],
      ['POST', '/library'],
    ] as const) {
      const missing = await server.app.inject({ method, url });
      assert.equal(missing.statusCode, 404, `${method} ${url}`);
      assert.equal(missing.json().error, 'not_found');
    }

    const protectedRoute = await server.app.inject({ method: 'GET', url: '/api/auth/me' });
    assert.equal(protectedRoute.statusCode, 401);
  } finally {
    await server.close();
    await rm(webDir, { recursive: true, force: true });
  }
});

test('a STATIC_DIR without index.html is ignored and the API still starts', async () => {
  const webDir = await mkdtemp(join(tmpdir(), 'readr-web-'));
  await writeFile(join(webDir, '.gitkeep'), '');
  const server = await createTestServer({ staticDir: webDir });
  try {
    assert.equal((await server.app.inject({ method: 'GET', url: '/api/health' })).statusCode, 200);
    const root = await server.app.inject({ method: 'GET', url: '/' });
    assert.equal(root.statusCode, 404);
    assert.equal(root.json().error, 'not_found');
  } finally {
    await server.close();
    await rm(webDir, { recursive: true, force: true });
  }
});

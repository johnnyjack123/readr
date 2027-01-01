import assert from 'node:assert/strict';
import { mkdtemp, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';
import { bearer, createTestServer, register, upload } from './helpers.js';

function assertBaseline(headers: Record<string, unknown>, what: string): void {
  assert.equal(headers['x-content-type-options'], 'nosniff', what);
  assert.equal(headers['referrer-policy'], 'no-referrer', what);
  assert.equal(headers['x-frame-options'], 'DENY', what);
  assert.match(String(headers['content-security-policy']), /frame-ancestors 'none'|sandbox/, what);
}

test('the web app, the API and errors carry the security headers', async () => {
  const webDir = await mkdtemp(join(tmpdir(), 'readr-web-'));
  await writeFile(join(webDir, 'index.html'), '<!doctype html><title>readr</title>');
  const server = await createTestServer({ staticDir: webDir });
  try {
    const page = await server.app.inject({ method: 'GET', url: '/' });
    assertBaseline(page.headers, 'web app');
    assert.match(String(page.headers['content-security-policy']), /frame-ancestors 'none'/);
    assertBaseline((await server.app.inject({ method: 'GET', url: '/api/health' })).headers, 'API');
    assertBaseline((await server.app.inject({ method: 'GET', url: '/api/auth/me' })).headers, '401');
  } finally {
    await server.close();
    await rm(webDir, { recursive: true, force: true });
  }
});

test('an uploaded page is served so that a browser never runs it', async () => {
  const server = await createTestServer();
  try {
    const { token } = await register(server.app);
    // A book someone shared could be HTML or SVG with a script that reads the signed-in
    // user's token from the web app's origin if a browser ran it there.
    const page = Buffer.from('<!doctype html><script>fetch("/api/auth/me")</script>');
    const hash = await upload(server.app, token, page, 'text/html', 'book.html');
    const res = await server.app.inject({ method: 'GET', url: `/api/files/${hash}`, headers: bearer(token) });
    assert.equal(res.statusCode, 200);
    assert.equal(res.headers['content-type'], 'text/html');
    assert.equal(res.headers['content-security-policy'], "default-src 'none'; sandbox");
    assertBaseline(res.headers, 'file');
  } finally {
    await server.close();
  }
});

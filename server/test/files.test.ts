import assert from 'node:assert/strict';
import { after, before, test } from 'node:test';
import { parseRange } from '../src/files/range.js';
import { bearer, createTestServer, register, sha256, type TestServer } from './helpers.js';

let server: TestServer;
let token: string;
const content = Buffer.from('0123456789abcdefghij', 'ascii');
const hash = sha256(content);

before(async () => {
  server = await createTestServer({ allowRegistration: true, maxUploadBytes: 1024 });
  token = (await register(server.app)).token;
});

after(async () => {
  await server.close();
});

function put(data: Buffer, as: string, headers: Record<string, string> = {}) {
  return server.app.inject({
    method: 'PUT',
    url: `/api/files/${as}`,
    headers: { ...bearer(token), 'content-type': 'application/octet-stream', ...headers },
    payload: data,
  });
}

test('parseRange handles the single-range forms', () => {
  assert.deepEqual(parseRange('bytes=0-4', 10), { start: 0, end: 4 });
  assert.deepEqual(parseRange('bytes=5-', 10), { start: 5, end: 9 });
  assert.deepEqual(parseRange('bytes=-3', 10), { start: 7, end: 9 });
  assert.deepEqual(parseRange('bytes=8-100', 10), { start: 8, end: 9 });
  assert.equal(parseRange('bytes=10-', 10), 'unsatisfiable');
  assert.equal(parseRange('bytes=-0', 10), 'unsatisfiable');
  assert.equal(parseRange('bytes=0-1,4-5', 10), null);
  assert.equal(parseRange('items=0-1', 10), null);
  assert.equal(parseRange(undefined, 10), null);
});

test('upload with a wrong hash is rejected and leaves no temp file', async () => {
  const res = await put(content, sha256('something else'));
  assert.equal(res.statusCode, 400);
  assert.equal(res.json().error, 'hash_mismatch');
  assert.deepEqual(await server.services.files.listTemp(), []);
});

test('upload stores the file once; re-upload is idempotent', async () => {
  const first = await put(content, hash, { 'x-content-type': 'application/pdf', 'x-file-name': encodeURIComponent('Über Bücher.pdf') });
  assert.equal(first.statusCode, 201);
  assert.deepEqual(first.json(), { hash, size: content.length, mime: 'application/pdf', name: 'Über Bücher.pdf' });

  const second = await put(content, hash, { 'x-content-type': 'text/plain' });
  assert.equal(second.statusCode, 200);
  assert.equal(second.json().mime, 'application/pdf');
});

test('uploads above MAX_UPLOAD_MB are rejected', async () => {
  const big = Buffer.alloc(2048, 1);
  const res = await put(big, sha256(big));
  assert.equal(res.statusCode, 413);
  assert.equal(res.json().error, 'too_large');
});

test('check and HEAD report presence', async () => {
  const missingHash = sha256('nope');
  const check = await server.app.inject({
    method: 'POST',
    url: '/api/files/check',
    headers: bearer(token),
    payload: { hashes: [hash, missingHash, missingHash] },
  });
  assert.deepEqual(check.json(), { missing: [missingHash] });

  const head = await server.app.inject({ method: 'HEAD', url: `/api/files/${hash}`, headers: bearer(token) });
  assert.equal(head.statusCode, 200);
  assert.equal(head.headers['content-length'], String(content.length));
  assert.equal(head.body, '');

  const headMissing = await server.app.inject({ method: 'HEAD', url: `/api/files/${missingHash}`, headers: bearer(token) });
  assert.equal(headMissing.statusCode, 404);
});

test('GET returns the bytes with caching headers', async () => {
  const res = await server.app.inject({ method: 'GET', url: `/api/files/${hash}`, headers: bearer(token) });
  assert.equal(res.statusCode, 200);
  assert.deepEqual(res.rawPayload, content);
  assert.equal(res.headers['content-type'], 'application/pdf');
  assert.equal(res.headers.etag, `"${hash}"`);
  assert.equal(res.headers['cache-control'], 'private, max-age=31536000, immutable');
  assert.equal(res.headers['accept-ranges'], 'bytes');

  const cached = await server.app.inject({ method: 'GET', url: `/api/files/${hash}`, headers: { ...bearer(token), 'if-none-match': `"${hash}"` } });
  assert.equal(cached.statusCode, 304);
});

test('GET supports byte ranges', async () => {
  const get = (range: string) => server.app.inject({ method: 'GET', url: `/api/files/${hash}`, headers: { ...bearer(token), range } });

  const middle = await get('bytes=2-5');
  assert.equal(middle.statusCode, 206);
  assert.equal(middle.body, '2345');
  assert.equal(middle.headers['content-range'], `bytes 2-5/${content.length}`);
  assert.equal(middle.headers['content-length'], '4');

  const suffix = await get('bytes=-3');
  assert.equal(suffix.body, 'hij');

  const open = await get('bytes=15-');
  assert.equal(open.body, 'fghij');

  const outside = await get('bytes=500-');
  assert.equal(outside.statusCode, 416);
  assert.equal(outside.headers['content-range'], `bytes */${content.length}`);
});

test('files are private per user', async () => {
  const other = await register(server.app, 'mallory');
  const res = await server.app.inject({ method: 'GET', url: `/api/files/${hash}`, headers: bearer(other.token) });
  assert.equal(res.statusCode, 404);
  const unauth = await server.app.inject({ method: 'PUT', url: `/api/files/${hash}`, payload: content, headers: { 'content-type': 'application/octet-stream' } });
  assert.equal(unauth.statusCode, 401);
});

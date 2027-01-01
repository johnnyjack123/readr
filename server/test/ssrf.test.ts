import assert from 'node:assert/strict';
import { createServer, type IncomingMessage, type ServerResponse } from 'node:http';
import type { AddressInfo } from 'node:net';
import { after, before, test } from 'node:test';
import { brotliCompressSync, gzipSync } from 'node:zlib';
import sharp from 'sharp';
import { fetchDocument, fetchLimited, type FetchPolicy, type HostResolver } from '../src/articles/fetch.js';
import { isBlockedAddress } from '../src/net/addresses.js';
import { bearer, createTestServer, register } from './helpers.js';

const LIMITS = { timeoutMs: 5_000, maxBytes: 64 * 1024 };

interface LocalServer {
  /** Base URL on 127.0.0.1. */
  url: string;
  /** Listening port. */
  port: number;
  /** `Host` header and path of every request received. */
  hits: string[];
  close(): Promise<void>;
}

let local: LocalServer;
let png: Buffer;

function articleHtml(imageUrl: string): string {
  const paragraph =
    '<p>Die Bibliothek im alten Rathaus öffnet nach langer Renovierung wieder ihre Türen. Neben Büchern gibt es einen ' +
    'ruhigen Lesesaal mit großen Fenstern, bequemen Sesseln und einer kleinen Kaffeebar für lange Nachmittage.</p>';
  return (
    '<!doctype html><html lang="de"><head><title>Neue Bibliothek</title></head><body><article><h1>Neue Bibliothek</h1>' +
    `${paragraph.repeat(6)}<p><img src="${imageUrl}" alt="Lesesaal" width="400" height="300"></p>${paragraph.repeat(3)}` +
    '</article></body></html>'
  );
}

function handle(request: IncomingMessage, response: ServerResponse): void {
  const url = new URL(request.url ?? '/', 'http://local');
  const hop = /^\/hop\/(\d+)$/.exec(url.pathname);
  if (hop) {
    const remaining = Number(hop[1]);
    if (remaining > 0) {
      response.writeHead(302, { location: `/hop/${remaining - 1}` }).end();
    } else {
      response.writeHead(200, { 'content-type': 'text/plain' }).end('final');
    }
    return;
  }
  switch (url.pathname) {
    case '/redirect':
      response.writeHead(302, { location: url.searchParams.get('to') ?? '/' }).end();
      return;
    case '/article':
      response.writeHead(200, { 'content-type': 'text/html; charset=utf-8' }).end(articleHtml('/pic.png'));
      return;
    case '/pic.png':
      response.writeHead(200, { 'content-type': 'image/png' }).end(png);
      return;
    case '/gzip':
      response.writeHead(200, { 'content-type': 'text/plain', 'content-encoding': 'gzip' }).end(gzipSync('Hallo gzip'));
      return;
    case '/br':
      response.writeHead(200, { 'content-type': 'text/plain', 'content-encoding': 'br' }).end(brotliCompressSync('Hallo br'));
      return;
    case '/bomb':
      response.writeHead(200, { 'content-type': 'text/plain', 'content-encoding': 'gzip' }).end(gzipSync(Buffer.alloc(4 * 1024 * 1024)));
      return;
    case '/page-bomb':
      // 25 MB of page from 25 KB on the wire: more than the PDF limit below, so the error
      // names the limit reading stopped at.
      response.writeHead(200, { 'content-type': 'text/html', 'content-encoding': 'gzip' }).end(gzipSync(Buffer.alloc(25 * 1024 * 1024, ' ')));
      return;
    case '/big-pdf':
      response
        .writeHead(200, { 'content-type': 'application/octet-stream', 'content-encoding': 'gzip' })
        .end(gzipSync(Buffer.concat([Buffer.from('%PDF-1.7\n'), Buffer.alloc(12 * 1024 * 1024)])));
      return;
    default:
      response.writeHead(404).end();
  }
}

async function startLocalServer(): Promise<LocalServer> {
  const hits: string[] = [];
  const server = createServer((request, response) => {
    hits.push(`${request.headers.host} ${request.url}`);
    handle(request, response);
  });
  await new Promise<void>((resolve) => server.listen(0, '127.0.0.1', resolve));
  const { port } = server.address() as AddressInfo;
  return {
    url: `http://127.0.0.1:${port}`,
    port,
    hits,
    close: () =>
      new Promise<void>((resolve) => {
        server.closeAllConnections();
        server.close(() => resolve());
      }),
  };
}

/** DNS stub: unknown names fail like NXDOMAIN; records the names it was asked for. */
function stubResolver(table: Record<string, string[]>, calls: string[] = []): HostResolver {
  return async (hostname) => {
    calls.push(hostname);
    const addresses = table[hostname];
    if (!addresses) {
      throw Object.assign(new Error(`getaddrinfo ENOTFOUND ${hostname}`), { code: 'ENOTFOUND' });
    }
    return addresses.map((address) => ({ address, family: address.includes(':') ? (6 as const) : (4 as const) }));
  };
}

const RESOLVER_TABLE = {
  'public.test': ['127.0.0.1'],
  'intranet.test': ['10.0.0.7'],
  'mixed.test': ['93.184.216.34', '192.168.1.20'],
  'ula.test': ['fd00::1'],
  'mapped.test': ['::ffff:169.254.169.254'],
};

/** Lets the loopback test server play a public host; every other address is judged normally. */
function loopbackIsPublic(calls: string[] = []): FetchPolicy {
  return {
    allowPrivate: false,
    resolve: stubResolver(RESOLVER_TABLE, calls),
    isBlocked: (address) => address !== '127.0.0.1' && isBlockedAddress(address),
  };
}

before(async () => {
  png = await sharp({ create: { width: 400, height: 300, channels: 3, background: '#4a7a8c' } }).png().toBuffer();
  local = await startLocalServer();
});

after(async () => {
  await local.close();
});

test('private, reserved and IPv4-embedding addresses are classified as blocked', () => {
  const blocked = [
    '127.0.0.1', '127.255.255.254', '10.1.2.3', '172.16.0.1', '172.31.255.255', '192.168.1.1', '100.64.0.1',
    '100.127.255.255', '169.254.169.254', '0.0.0.0', '0.1.2.3', '255.255.255.255', '224.0.0.1', '239.255.255.250',
    '240.0.0.1', '192.0.0.8', '192.0.2.1', '198.18.0.1', '198.19.255.255', '198.51.100.1', '203.0.113.5',
    '::', '::1', 'fe80::1', 'fe80::1%eth0', 'febf::1', 'fc00::1', 'fd12:3456::1', 'ff02::1', '::127.0.0.1',
    '::ffff:127.0.0.1', '::ffff:7f00:1', '::ffff:10.0.0.1', '::ffff:169.254.169.254', '64:ff9b::a00:1',
    '64:ff9b::7f00:1', '64:ff9b:1::1', '2002:7f00:1::1', '2002:c0a8:101::1', '2001:db8::1', '2001::1',
    '3fff::1', '100::1', 'not-an-ip', '1.2.3', '',
  ];
  const allowed = [
    '8.8.8.8', '1.1.1.1', '93.184.216.34', '172.32.0.1', '172.15.255.255', '100.128.0.1', '100.63.255.255',
    '192.0.1.1', '198.20.0.1', '2606:4700:4700::1111', '2a00:1450:4001:81a::200e', '::ffff:8.8.8.8',
    '64:ff9b::808:808', '2002:808:808::1',
  ];
  for (const address of blocked) {
    assert.equal(isBlockedAddress(address), true, `${address} should be blocked`);
  }
  for (const address of allowed) {
    assert.equal(isBlockedAddress(address), false, `${address} should be allowed`);
  }
});

test('literal private hosts are blocked before any connection is made', async () => {
  const before = local.hits.length;
  for (const url of [
    `${local.url}/hop/0`,
    `http://[::1]:${local.port}/hop/0`,
    `http://[::ffff:127.0.0.1]:${local.port}/hop/0`,
    `http://2130706433:${local.port}/hop/0`,
    `http://0x7f.1:${local.port}/hop/0`,
    'http://169.254.169.254/latest/meta-data/',
    'http://10.0.0.1/',
  ]) {
    await assert.rejects(fetchLimited(url, LIMITS), { statusCode: 422, code: 'blocked_address' }, url);
  }
  assert.equal(local.hits.length, before);
});

test('hostnames are blocked when any resolved address is private', async () => {
  const policy: FetchPolicy = { allowPrivate: false, resolve: stubResolver(RESOLVER_TABLE) };
  for (const host of ['intranet.test', 'mixed.test', 'ula.test', 'mapped.test']) {
    await assert.rejects(fetchLimited(`http://${host}/`, LIMITS, {}, policy), { code: 'blocked_address' }, host);
  }
  await assert.rejects(fetchLimited('http://nowhere.test/', LIMITS, {}, policy), { statusCode: 422, code: 'fetch_failed' });

  // The real resolver: localhost comes from the hosts file, no network needed.
  const before = local.hits.length;
  await assert.rejects(fetchLimited(`http://localhost:${local.port}/hop/0`, LIMITS), { code: 'blocked_address' });
  assert.equal(local.hits.length, before);
});

test('connections are pinned to the validated address', async () => {
  const calls: string[] = [];
  // public.test exists only in the stub resolver: reaching the server proves the socket used
  // the validated address instead of a second, system DNS lookup.
  const fetched = await fetchLimited(`http://public.test:${local.port}/hop/0`, LIMITS, {}, loopbackIsPublic(calls));
  assert.equal(fetched.data.toString(), 'final');
  assert.equal(local.hits.at(-1), `public.test:${local.port} /hop/0`);
  assert.deepEqual(calls, ['public.test']);
});

test('redirects are followed manually and re-validated on every hop', async () => {
  const policy = loopbackIsPublic();
  const start = `http://public.test:${local.port}`;
  for (const target of ['http://intranet.test/secret', 'http://192.168.0.1/admin', `http://[::1]:${local.port}/hop/0`]) {
    const url = `${start}/redirect?to=${encodeURIComponent(target)}`;
    await assert.rejects(fetchLimited(url, LIMITS, {}, policy), { code: 'blocked_address' }, target);
  }

  const fiveHops = await fetchLimited(`${start}/hop/5`, LIMITS, {}, policy);
  assert.equal(fiveHops.data.toString(), 'final');
  assert.equal(fiveHops.finalUrl, `${start}/hop/0`);

  await assert.rejects(fetchLimited(`${start}/hop/6`, LIMITS, {}, policy), { code: 'fetch_failed', message: /redirects/ });
  await assert.rejects(fetchLimited(`${start}/redirect?to=${encodeURIComponent('file:///etc/passwd')}`, LIMITS, {}, policy), {
    code: 'fetch_failed',
  });
});

test('compressed bodies are decoded and the size limit applies after decompression', async () => {
  const policy = loopbackIsPublic();
  const start = `http://public.test:${local.port}`;
  assert.equal((await fetchLimited(`${start}/gzip`, LIMITS, {}, policy)).data.toString(), 'Hallo gzip');
  assert.equal((await fetchLimited(`${start}/br`, LIMITS, {}, policy)).data.toString(), 'Hallo br');
  await assert.rejects(fetchLimited(`${start}/bomb`, LIMITS, {}, policy), { statusCode: 413, code: 'too_large' });
});

test('only a PDF may use the PDF size limit', async () => {
  const start = `http://public.test:${local.port}`;
  const policy = loopbackIsPublic();
  const maxPdf = 20 * 1024 * 1024;
  await assert.rejects(fetchDocument(`${start}/page-bomb`, maxPdf, policy), { statusCode: 413, message: /10485760 bytes/ });
  const pdf = await fetchDocument(`${start}/big-pdf`, maxPdf, policy);
  assert.equal(pdf.kind, 'pdf');
  assert.equal(pdf.kind === 'pdf' ? pdf.data.length : 0, 12 * 1024 * 1024 + 9);
});

test('FETCH_ALLOW_PRIVATE disables the address check', async () => {
  const fetched = await fetchLimited(`${local.url}/hop/2`, LIMITS, {}, { allowPrivate: true });
  assert.equal(fetched.data.toString(), 'final');
  assert.equal(fetched.finalUrl, `${local.url}/hop/0`);
});

test('article saving answers 422 blocked_address and skips private images', async () => {
  const server = await createTestServer({ resolveHost: stubResolver(RESOLVER_TABLE) });
  try {
    const { token } = await register(server.app);
    const before = local.hits.length;
    for (const url of [`${local.url}/article`, `http://[::1]:${local.port}/article`, 'http://intranet.test/wiki', 'http://169.254.169.254/']) {
      const res = await server.app.inject({ method: 'POST', url: '/api/articles', headers: bearer(token), payload: { url } });
      assert.equal(res.statusCode, 422, url);
      assert.equal(res.json().error, 'blocked_address', url);
    }

    const res = await server.app.inject({
      method: 'POST',
      url: '/api/articles',
      headers: bearer(token),
      payload: { url: 'https://zeitung.example/bibliothek', html: articleHtml(`${local.url}/pic.png`) },
    });
    assert.equal(res.statusCode, 201, res.body);
    assert.equal(res.json().record.fields.coverHash, null, 'the private image was not downloaded');
    assert.equal(local.hits.length, before);
  } finally {
    await server.close();
  }
});

test('saves beyond a full queue are turned away instead of piling up', async () => {
  // DNS that answers only once opened keeps the two running saves, and the queue, busy.
  let open = false;
  const pending: (() => void)[] = [];
  const resolveHost: HostResolver = (hostname) => {
    const answer = () => stubResolver(RESOLVER_TABLE)(hostname);
    return open ? answer() : new Promise((resolve) => pending.push(() => resolve(answer())));
  };
  const server = await createTestServer({ resolveHost });
  let waiting: Promise<unknown>[] = [];
  try {
    const { token } = await register(server.app);
    const save = (i: number) =>
      server.app.inject({ method: 'POST', url: '/api/articles', headers: bearer(token), payload: { url: `http://public.test:${local.port}/article?${i}` } });
    const queued = Array.from({ length: 10 }, (_, i) => save(i));
    waiting = queued;
    while (pending.length < 2) {
      await new Promise((resolve) => setTimeout(resolve, 5));
    }
    const refused = await Promise.race([save(99), new Promise<null>((resolve) => setTimeout(() => resolve(null), 2000))]);
    assert.ok(refused, 'an eleventh save waited in the queue');
    assert.equal(refused.statusCode, 429);
    assert.equal(refused.json().error, 'rate_limited');

    open = true;
    pending.splice(0).forEach((release) => release());
    for (const res of await Promise.all(queued)) {
      // public.test is loopback, which the default policy blocks once the save runs.
      assert.equal(res.statusCode, 422, 'queued saves run once a slot is free');
    }
  } finally {
    open = true;
    pending.splice(0).forEach((release) => release());
    await Promise.allSettled(waiting);
    await server.close();
  }
});

test('with FETCH_ALLOW_PRIVATE, pages and images on the LAN are saved', async () => {
  const server = await createTestServer({ fetchAllowPrivate: true });
  try {
    const { token } = await register(server.app);
    const res = await server.app.inject({ method: 'POST', url: '/api/articles', headers: bearer(token), payload: { url: `${local.url}/article` } });
    assert.equal(res.statusCode, 201, res.body);
    const fields = res.json().record.fields as Record<string, unknown>;
    assert.equal(fields.format, 'article');
    assert.match(String(fields.coverHash), /^[0-9a-f]{64}$/);
    assert.ok(local.hits.some((hit) => hit.endsWith(' /pic.png')));

    const refused = await server.app.inject({ method: 'POST', url: '/api/articles', headers: bearer(token), payload: { url: 'http://127.0.0.1:9/nothing' } });
    assert.equal(refused.statusCode, 422);
    assert.equal(refused.json().error, 'fetch_failed');
  } finally {
    await server.close();
  }
});

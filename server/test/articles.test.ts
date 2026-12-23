import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { after, before, test } from 'node:test';
import { JSDOM } from 'jsdom';
import sharp from 'sharp';
import yauzl from 'yauzl';
import { normaliseSourceUrl } from '../src/articles/articleService.js';
import { bearer, createTestServer, register, type TestServer } from './helpers.js';

let server: TestServer;
let token: string;
let fixtureHtml: string;
const URL_BASE = 'https://magazin.example/2024/papier?utm_source=feed&id=7#kommentare';

/** Entry names and contents of a zip, plus raw access for header checks. */
async function readZip(data: Buffer): Promise<Map<string, Buffer>> {
  const zip = await yauzl.fromBufferPromise(data, { lazyEntries: true });
  const entries = new Map<string, Buffer>();
  await new Promise<void>((resolve, reject) => {
    zip.on('entry', (entry: yauzl.Entry) => {
      zip.openReadStream(entry, (error, stream) => {
        if (error) {
          reject(error);
          return;
        }
        const chunks: Buffer[] = [];
        stream.on('data', (chunk: Buffer) => chunks.push(chunk));
        stream.on('end', () => {
          entries.set(entry.fileName, Buffer.concat(chunks));
          zip.readEntry();
        });
      });
    });
    zip.on('end', () => resolve());
    zip.on('error', reject);
    zip.readEntry();
  });
  return entries;
}

before(async () => {
  server = await createTestServer();
  token = (await register(server.app)).token;
  const png = await sharp({ create: { width: 400, height: 300, channels: 3, background: '#c7909e' } }).png().toBuffer();
  const template = await readFile(new URL('./fixtures/article.html', import.meta.url), 'utf8');
  fixtureHtml = template.replace('{{PNG}}', `data:image/png;base64,${png.toString('base64')}`).replace('{{CTRL}}', '\u0001');
});

after(async () => {
  await server.close();
});

function postArticle(payload: Record<string, unknown>) {
  return server.app.inject({ method: 'POST', url: '/api/articles', headers: bearer(token), payload });
}

test('source URLs are normalised for duplicate detection', () => {
  assert.equal(normaliseSourceUrl(URL_BASE), 'https://magazin.example/2024/papier?id=7');
  assert.equal(normaliseSourceUrl('https://a.example/x?b=1&a=2'), 'https://a.example/x?b=1&a=2');
  assert.throws(() => normaliseSourceUrl('javascript:alert(1)'), /http/);
});

test('an article from inline HTML becomes a valid EPUB 3 and a book record', async () => {
  const res = await postArticle({ url: URL_BASE, html: fixtureHtml, collectionIds: ['col-1'] });
  assert.equal(res.statusCode, 201, res.body);
  const { record, duplicate } = res.json() as { record: { id: string; fields: Record<string, unknown>; clocks: Record<string, string> }; duplicate: boolean };
  assert.equal(duplicate, false);

  const f = record.fields;
  assert.equal(f.format, 'article');
  assert.equal(f.mime, 'application/epub+zip');
  assert.equal(f.title, 'Warum Papier noch lebt');
  assert.equal(f.author, 'Erika Mustermann');
  assert.equal(f.siteName, 'Testmagazin');
  assert.equal(f.sourceUrl, 'https://magazin.example/2024/papier?id=7');
  assert.equal(f.publishedDate, '2024-03-04');
  assert.equal(f.language, 'de');
  assert.equal(f.favorite, false);
  assert.equal(f.deleted, false);
  assert.equal(f['col.col-1'], true);
  assert.ok((f.wordCount as number) > 100);
  assert.equal(f.pageCount, Math.ceil((f.charCount as number) / 1800));
  assert.equal(typeof f.addedAt, 'number');
  assert.match(String(f.fileName), /^warum-papier-noch-lebt\.epub$/);
  assert.match(String(f.coverHash), /^[0-9a-f]{64}$/);
  for (const key of Object.keys(f)) {
    assert.match(record.clocks[key] ?? '', /:00server$/, `clock for ${key}`);
  }

  const download = await server.app.inject({ method: 'GET', url: `/api/files/${f.fileHash}`, headers: bearer(token) });
  assert.equal(download.statusCode, 200);
  assert.equal(download.headers['content-type'], 'application/epub+zip');
  const epub = download.rawPayload;
  assert.equal(epub.length, f.fileSize);

  // OCF: "mimetype" is the first entry, stored, without extra field.
  assert.equal(epub.readUInt32LE(0), 0x04034b50);
  assert.equal(epub.readUInt16LE(8), 0, 'stored, not deflated');
  assert.equal(epub.readUInt16LE(28), 0, 'no extra field');
  const nameLength = epub.readUInt16LE(26);
  assert.equal(epub.subarray(30, 30 + nameLength).toString(), 'mimetype');
  assert.equal(epub.subarray(30 + nameLength, 30 + nameLength + 20).toString(), 'application/epub+zip');

  const entries = await readZip(epub);
  assert.equal([...entries.keys()][0], 'mimetype');
  assert.match(entries.get('META-INF/container.xml')?.toString() ?? '', /full-path="OEBPS\/content.opf"/);

  const opf = entries.get('OEBPS/content.opf')?.toString() ?? '';
  assert.match(opf, /<package xmlns="http:\/\/www.idpf.org\/2007\/opf" version="3.0" unique-identifier="uid"/);
  assert.match(opf, /<dc:identifier id="uid">urn:uuid:[0-9a-f-]{36}<\/dc:identifier>/);
  assert.match(opf, /<dc:title>Warum Papier noch lebt<\/dc:title>/);
  assert.match(opf, /<dc:creator>Erika Mustermann<\/dc:creator>/);
  assert.match(opf, /<dc:publisher>Testmagazin<\/dc:publisher>/);
  assert.match(opf, /<dc:date>2024-03-04<\/dc:date>/);
  assert.match(opf, /<dc:language>de<\/dc:language>/);
  assert.match(opf, /<dc:source>https:\/\/magazin.example\/2024\/papier\?id=7<\/dc:source>/);
  assert.match(opf, /<meta property="dcterms:modified">\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ<\/meta>/);
  assert.match(opf, /properties="nav"/);
  assert.match(opf, /properties="cover-image"/);
  assert.match(opf, /<itemref idref="article"\/>/);

  const images = [...entries.keys()].filter((name) => name.startsWith('OEBPS/images/img-'));
  assert.equal(images.length, 1, 'only the decodable image survives');
  assert.ok(entries.has('OEBPS/images/cover.jpg'));
  const coverMeta = await sharp(entries.get('OEBPS/images/cover.jpg')).metadata();
  assert.equal(coverMeta.format, 'jpeg');
  assert.equal(coverMeta.width, 600);

  // Must be well-formed XML: the XML parser throws otherwise.
  const xhtml = entries.get('OEBPS/article.xhtml')?.toString() ?? '';
  const doc = new JSDOM(xhtml, { contentType: 'application/xhtml+xml' }).window.document;
  assert.equal(doc.querySelectorAll('script, style, form, input, button, nav, iframe').length, 0);
  assert.equal(doc.querySelectorAll('[onclick]').length, 0);
  assert.equal(doc.querySelector('img')?.getAttribute('src'), images[0]?.replace('OEBPS/', ''));
  assert.ok(![...doc.querySelectorAll('a')].some((a) => a.getAttribute('href')?.startsWith('javascript')));
  assert.ok([...doc.querySelectorAll('a')].some((a) => a.getAttribute('href') === 'https://magazin.example/weiter'));
  assert.ok([...doc.querySelectorAll('a')].some((a) => a.getAttribute('href') === 'https://www.youtube.com/embed/abc123'));
  assert.equal(doc.querySelector('td[colspan], th[colspan]')?.getAttribute('colspan'), '2');
  assert.ok(!xhtml.includes('\u0001'));
  assert.match(xhtml, /&amp; sich ergänzt/);
  assert.match(xhtml, /&lt;Klammern&gt;/);
  assert.ok(!xhtml.includes('injected'));
  assert.ok(!xhtml.includes('Anzeige'));

  const nav = new JSDOM(entries.get('OEBPS/nav.xhtml')?.toString() ?? '', { contentType: 'application/xhtml+xml' }).window.document;
  assert.equal(nav.querySelector('nav a')?.getAttribute('href'), 'article.xhtml');
});

test('the further pages of a split article are appended in order', async () => {
  const page = (n: number, text: string) =>
    `<html lang="de"><head><title>Langer Artikel – Seite ${n}</title></head><body><article><h1>Langer Artikel</h1>` +
    `${`<p>${text} ${'Ein Satz, der lang genug ist, damit Readability ihn als Fließtext erkennt. '.repeat(6)}</p>`.repeat(4)}` +
    '</article></body></html>';
  const res = await postArticle({
    url: 'https://magazin.example/langer-artikel',
    html: page(1, 'Anfang des Artikels.'),
    pages: [page(2, 'Mitte des Artikels.'), page(3, 'Schluss des Artikels.')],
  });
  assert.equal(res.statusCode, 201, res.body);
  const { record } = res.json() as { record: { fields: Record<string, unknown> } };
  const download = await server.app.inject({ method: 'GET', url: `/api/files/${record.fields.fileHash}`, headers: bearer(token) });
  const body = (await readZip(download.rawPayload)).get('OEBPS/article.xhtml')?.toString() ?? '';
  const at = ['Anfang des Artikels.', 'Mitte des Artikels.', 'Schluss des Artikels.'].map((t) => body.indexOf(t));
  assert.ok(at.every((i) => i >= 0), 'every page is in the book');
  assert.deepEqual([...at].sort((a, b) => a - b), at, 'in page order');
});

test('the same URL is detected as duplicate unless forced', async () => {
  const first = await postArticle({ url: 'https://magazin.example/dup', html: fixtureHtml });
  assert.equal(first.statusCode, 201);
  const id = first.json().record.id as string;

  const again = await postArticle({ url: 'https://magazin.example/dup#section-2', html: fixtureHtml, collectionIds: ['col-x'] });
  assert.equal(again.statusCode, 200);
  assert.equal(again.json().duplicate, true);
  assert.equal(again.json().record.id, id);
  assert.equal(again.json().record.fields['col.col-x'], true, 'collections picked on re-save are applied');

  const forced = await postArticle({ url: 'https://magazin.example/dup', html: fixtureHtml, force: true });
  assert.equal(forced.statusCode, 201);
  assert.notEqual(forced.json().record.id, id);
});

test('pages without readable text, private URLs and invalid URLs fail cleanly', async () => {
  const empty = await postArticle({ url: 'https://magazin.example/empty', html: '<html><body><script>1</script></body></html>' });
  assert.equal(empty.statusCode, 422);
  assert.equal(empty.json().error, 'extraction_failed');

  // Unreachable public URLs (fetch_failed) are covered in ssrf.test.ts.
  const loopback = await postArticle({ url: 'http://127.0.0.1:9/nothing' });
  assert.equal(loopback.statusCode, 422);
  assert.equal(loopback.json().error, 'blocked_address');

  const invalid = await postArticle({ url: 'ftp://example.com/x' });
  assert.equal(invalid.statusCode, 400);
  assert.equal(invalid.json().error, 'invalid_url');
});

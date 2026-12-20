import assert from 'node:assert/strict';
import { after, before, test } from 'node:test';
import { toMatchExpression } from '../src/search/searchService.js';
import type { PdfTextExtractor } from '../src/tools/pdf.js';
import { bearer, clock, createTestServer, register, sha256, syncCall, upload, type TestServer } from './helpers.js';

interface SearchBody {
  results: { bookId: string; page?: number; section?: number; snippet: string; rank: number }[];
}

let server: TestServer;
let token: string;

const pdfPages: PdfTextExtractor = {
  pageTexts: async () => ['Deckblatt', 'Auf Seite zwei steht etwas über Quantenphysik und Katzen.'],
};

before(async () => {
  server = await createTestServer({ pdfText: pdfPages, allowRegistration: true });
  token = (await register(server.app)).token;
});

after(async () => {
  await server.close();
});

async function search(q: string): Promise<SearchBody> {
  const res = await server.app.inject({ method: 'GET', url: `/api/search?q=${encodeURIComponent(q)}`, headers: bearer(token) });
  assert.equal(res.statusCode, 200, res.body);
  return res.json() as SearchBody;
}

function book(id: string, fields: Record<string, unknown>) {
  return { type: 'book', id, fields, clocks: Object.fromEntries(Object.keys(fields).map((k) => [k, clock(Date.now())])) };
}

test('user input becomes a safe FTS5 expression', () => {
  assert.equal(toMatchExpression('Grüße aus'), '"Grüße" "aus"*');
  assert.equal(toMatchExpression('a "b" OR c* '), '"a" "b" "OR" "c*"');
  assert.equal(toMatchExpression('  ** -- '), null);
});

test('TXT books are indexed in the background and searchable without diacritics', async () => {
  const text = Buffer.from('Erstes Kapitel.\nViele Grüße aus München, schrieb sie an einem verregneten Dienstag.\n', 'utf8');
  // The book may arrive before its file; indexing waits for the upload.
  await syncCall(server.app, token, { device: 'aaaaaaaa', cursor: 0, changes: [book('txt-1', { format: 'txt', fileHash: sha256(text), title: 'Brief' })] });
  await server.services.search.idle();
  assert.deepEqual((await search('munchen')).results, []);

  await upload(server.app, token, text, 'text/plain', 'brief.txt');
  await server.services.search.idle();

  const result = await search('munchen');
  assert.equal(result.results.length, 1);
  const hit = result.results[0];
  assert.equal(hit?.bookId, 'txt-1');
  assert.equal(hit?.section, 0);
  assert.equal(hit?.page, undefined);
  assert.match(hit?.snippet ?? '', /\[\[München\]\]/);
  assert.equal(typeof hit?.rank, 'number');

  assert.equal((await search('Münch')).results.length, 1, 'last word matches as prefix');
  assert.equal((await search('Grüsse')).results.length, 0, 'ß is not folded to ss by unicode61');
});

test('articles are indexed per spine section', async () => {
  const html = `<html lang="de"><head><title>Gartenbericht</title></head><body><article><h1>Gartenbericht</h1>
    <p>${'Im Frühling blühen die Tulpen im Schrebergarten besonders prächtig. '.repeat(12)}</p>
    <p>Der Rhabarber wächst neben dem Kompost.</p></article></body></html>`;
  const res = await server.app.inject({ method: 'POST', url: '/api/articles', headers: bearer(token), payload: { url: 'https://garten.example/bericht', html } });
  assert.equal(res.statusCode, 201, res.body);
  const bookId = res.json().record.id as string;
  await server.services.search.idle();

  const result = await search('rhabarber kompost');
  assert.equal(result.results.length, 1);
  assert.equal(result.results[0]?.bookId, bookId);
  assert.equal(result.results[0]?.section, 0);
  assert.match(result.results[0]?.snippet ?? '', /\[\[Rhabarber\]\]/);
});

test('PDF pages are indexed with page numbers', async () => {
  const pdf = Buffer.from('%PDF-1.4\n% fake\n');
  await upload(server.app, token, pdf, 'application/pdf', 'physik.pdf');
  await syncCall(server.app, token, { device: 'aaaaaaaa', cursor: 0, changes: [book('pdf-1', { format: 'pdf', fileHash: sha256(pdf) })] });
  await server.services.search.idle();
  const result = await search('quantenphysik');
  assert.deepEqual(result.results.map((r) => [r.bookId, r.page]), [['pdf-1', 2]]);
});

test('deleted books disappear from the index; other users never see results', async () => {
  await syncCall(server.app, token, { device: 'aaaaaaaa', cursor: 0, changes: [book('txt-1', { deleted: true })] });
  await server.services.search.idle();
  assert.deepEqual((await search('munchen')).results, []);

  const other = await register(server.app, 'other-user-search', 'another password');
  const res = await server.app.inject({ method: 'GET', url: '/api/search?q=rhabarber', headers: bearer(other.token) });
  assert.deepEqual(res.json(), { results: [] });
});

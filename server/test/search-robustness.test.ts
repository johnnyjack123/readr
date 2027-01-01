import assert from 'node:assert/strict';
import { test } from 'node:test';
import type { FastifyBaseLogger } from 'fastify';
import { SearchService } from '../src/search/searchService.js';
import type { PdfTextExtractor } from '../src/tools/pdf.js';
import { MAX_ZIP_ENTRIES, writeZip } from '../src/util/zip.js';
import { bearer, clock, createTestServer, register, sha256, syncCall, upload, type TestServer } from './helpers.js';

function book(id: string, fields: Record<string, unknown>) {
  return { type: 'book', id, fields, clocks: Object.fromEntries(Object.keys(fields).map((k) => [k, clock(Date.now())])) };
}

async function hits(server: TestServer, token: string, q: string): Promise<number> {
  const res = await server.app.inject({ method: 'GET', url: `/api/search?q=${encodeURIComponent(q)}`, headers: bearer(token) });
  assert.equal(res.statusCode, 200, res.body);
  return (res.json() as { results: unknown[] }).results.length;
}

function state(server: TestServer, bookId: string): string | undefined {
  const row = server.services.db.prepare('SELECT signature FROM search_state WHERE book_id = ?').get(bookId) as { signature: string } | undefined;
  return row?.signature;
}

/** A second search service on the same data, as after a restart. */
function restart(server: TestServer, pdfText: PdfTextExtractor | null): { search: SearchService; warnings: string[] } {
  const warnings: string[] = [];
  const quiet = () => undefined;
  const log = { warn: (_: unknown, msg: string) => warnings.push(msg), info: quiet, error: quiet, debug: quiet, trace: quiet, fatal: quiet };
  const { db, files, records } = server.services;
  return { search: new SearchService({ db, files, records, pdfText, log: log as unknown as FastifyBaseLogger }), warnings };
}

function epub(opf: string, chapter: string): Promise<Buffer> {
  return writeZip([
    { name: 'mimetype', data: Buffer.from('application/epub+zip'), compress: false },
    {
      name: 'META-INF/container.xml',
      data: Buffer.from('<container><rootfiles><rootfile full-path="OEBPS/book.opf"/></rootfiles></container>'),
      compress: true,
    },
    { name: 'OEBPS/book.opf', data: Buffer.from(opf), compress: true },
    { name: 'OEBPS/c1.xhtml', data: Buffer.from(chapter), compress: true },
  ]) as Promise<Buffer>;
}

test('a book that fails to index is not retried until it changes', async () => {
  let calls = 0;
  const choking: PdfTextExtractor = {
    pageTexts: async () => {
      calls++;
      throw new Error('pdftotext choked');
    },
  };
  const server = await createTestServer({ pdfText: choking, allowRegistration: true });
  try {
    const { token } = await register(server.app);
    const broken = Buffer.from('%PDF-1.4\n% broken\n');
    await upload(server.app, token, broken, 'application/pdf', 'broken.pdf');
    await syncCall(server.app, token, { device: 'aaaaaaaa', cursor: 0, changes: [book('pdf-x', { format: 'pdf', fileHash: sha256(broken) })] });
    await server.services.search.idle();
    assert.equal(calls, 1);
    assert.match(state(server, 'pdf-x') ?? '', /^failed:/);

    const { search } = restart(server, choking);
    search.start();
    await search.idle();
    assert.equal(calls, 1, 'a restart leaves the failed book alone');

    const fixed = Buffer.from('%PDF-1.4\n% fixed\n');
    await upload(server.app, token, fixed, 'application/pdf', 'fixed.pdf');
    await syncCall(server.app, token, { device: 'aaaaaaaa', cursor: 0, changes: [book('pdf-x', { fileHash: sha256(fixed) })] });
    await server.services.search.idle();
    assert.equal(calls, 2, 'a new file is tried again');
  } finally {
    await server.close();
  }
});

test('a book the server died on is skipped after the restart', async () => {
  const server = await createTestServer({ allowRegistration: true });
  try {
    const { token } = await register(server.app);
    const text = Buffer.from('Ein Buch über Seepferdchen.\n');
    await upload(server.app, token, text, 'text/plain', 'see.txt');
    await syncCall(server.app, token, { device: 'aaaaaaaa', cursor: 0, changes: [book('txt-x', { format: 'txt', fileHash: sha256(text) })] });
    await server.services.search.idle();
    assert.equal(await hits(server, token, 'seepferdchen'), 1);

    // What a crash in the middle of indexing leaves behind.
    const { db } = server.services;
    db.prepare("UPDATE search_state SET signature = 'attempt:' || signature").run();
    db.prepare('DELETE FROM search_docs').run();

    const { search, warnings } = restart(server, null);
    search.start();
    await search.idle();
    assert.match(state(server, 'txt-x') ?? '', /^failed:/);
    assert.equal(warnings.length, 1);
    assert.equal(await hits(server, token, 'seepferdchen'), 0, 'not indexed again');
  } finally {
    await server.close();
  }
});

test('crafted EPUBs are indexed quickly or refused', async () => {
  const server = await createTestServer({ allowRegistration: true });
  try {
    const { token } = await register(server.app);
    const manifest = '<manifest><item id="c1" href="c1.xhtml"/></manifest><spine><itemref idref="c1"/></spine>';
    // Half a million unclosed tags in the OPF and the chapter: minutes with the old regexes.
    const opf = `<package>${manifest}${'<item'.repeat(100_000)}</package>`;
    const chapter = `<html><body><p>Ein Kapitel über Walrösser.</p>${'<'.repeat(400_000)}</body></html>`;
    const slow = await epub(opf, chapter);
    await upload(server.app, token, slow, 'application/epub+zip', 'slow.epub');
    const started = performance.now();
    await syncCall(server.app, token, { device: 'aaaaaaaa', cursor: 0, changes: [book('epub-slow', { format: 'epub', fileHash: sha256(slow) })] });
    await server.services.search.idle();
    assert.ok(performance.now() - started < 5_000, `indexing took ${Math.round(performance.now() - started)} ms`);
    assert.equal(await hits(server, token, 'walrösser'), 1);

    const many = (await writeZip(
      Array.from({ length: MAX_ZIP_ENTRIES + 1 }, (_, i) => ({ name: `e${i}`, data: Buffer.alloc(0), compress: false })),
    )) as Buffer;
    await upload(server.app, token, many, 'application/epub+zip', 'many.epub');
    await syncCall(server.app, token, { device: 'aaaaaaaa', cursor: 0, changes: [book('epub-many', { format: 'epub', fileHash: sha256(many) })] });
    await server.services.search.idle();
    assert.match(state(server, 'epub-many') ?? '', /^failed:/, 'too many entries is refused, once');
  } finally {
    await server.close();
  }
});

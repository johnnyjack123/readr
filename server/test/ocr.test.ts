import assert from 'node:assert/strict';
import { mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';
import { MAX_OCR_PAGES } from '../src/ocr/ocrService.js';
import { tsvToLines, type TextLayer } from '../src/ocr/textLayer.js';
import { detectTools } from '../src/tools/detect.js';
import { PopplerTextExtractor, TesseractEngine, type OcrEngine, type PdfTextExtractor } from '../src/tools/pdf.js';
import { Guard } from 'fsguard';
import { bearer, clock, createTestServer, register, sha256, syncCall, upload, type WireRecord } from './helpers.js';

const TSV = await readFile(new URL('./fixtures/page.tsv', import.meta.url), 'utf8');
const NATIVE = 'Diese Seite hat genug eingebetteten Text für die Erkennung.';
const FAKE_PDF = Buffer.from('%PDF-1.4\n% fake scanned document\n');

function fakeText(pages: string[]): PdfTextExtractor {
  return { pageTexts: async () => pages };
}

function fakeEngine(recognize: (page: number) => Promise<string> = async () => TSV): OcrEngine & { calls: number[] } {
  const calls: number[] = [];
  return {
    calls,
    version: async () => 'tesseract 5.3.0',
    recognizePage: async (_pdf, page) => {
      calls.push(page);
      return recognize(page);
    },
  };
}

test('tsvToLines groups words into lines with normalised boxes', () => {
  const lines = tsvToLines(TSV);
  assert.equal(lines.length, 3);
  assert.deepEqual(lines[0], {
    b: [0.0806, 0.0998, 0.2903, 0.0143],
    w: [
      { t: 'Hallo', b: [0.0806, 0.0998, 0.121, 0.0143], c: 97 },
      { t: 'Welt!', b: [0.2097, 0.1003, 0.1613, 0.0137], c: 91 },
    ],
  });
  assert.deepEqual(lines[1]?.w.map((w) => w.t), ['Zweite'], 'blank words are skipped');
  assert.deepEqual(lines[2]?.w.map((w) => [w.t, w.c]), [['Ende', 80]], 'conf -1 rows are skipped');
  assert.deepEqual(tsvToLines(''), []);
  assert.deepEqual(tsvToLines('level\ttext\n'), []);
});

test('an uploaded PDF is OCRed in the background and books get textLayerHash', async () => {
  const engine = fakeEngine();
  const server = await createTestServer({ pdfText: fakeText(['', NATIVE, ' \n ']), ocrEngine: engine });
  try {
    const { token } = await register(server.app);
    const health = await server.app.inject({ method: 'GET', url: '/api/health' });
    assert.equal(health.json().converters.ocr, true);

    const pdfHash = sha256(FAKE_PDF);
    // Book synced before the upload: gets the layer when OCR finishes.
    await syncCall(server.app, token, {
      device: 'aaaaaaaa',
      cursor: 0,
      changes: [{ type: 'book', id: 'early', fields: { format: 'pdf', fileHash: pdfHash }, clocks: { format: clock(1), fileHash: clock(1) } }],
    });
    await upload(server.app, token, FAKE_PDF, 'application/pdf', 'scan.pdf');
    await server.services.ocr.idle();

    assert.deepEqual(engine.calls, [1, 3], 'only pages without native text are recognised');
    const status = await server.app.inject({ method: 'GET', url: `/api/ocr/${pdfHash}`, headers: bearer(token) });
    const job = status.json() as { status: string; pagesDone: number; pagesTotal: number; textLayerHash: string };
    assert.equal(job.status, 'done');
    assert.equal(job.pagesDone, 3);
    assert.equal(job.pagesTotal, 3);
    assert.match(job.textLayerHash, /^[0-9a-f]{64}$/);

    const layerRes = await server.app.inject({ method: 'GET', url: `/api/files/${job.textLayerHash}`, headers: bearer(token) });
    assert.equal(layerRes.headers['content-type'], 'application/vnd.readr.textlayer+json');
    const layer = layerRes.json() as TextLayer;
    assert.equal(layer.v, 1);
    assert.equal(layer.source, pdfHash);
    assert.equal(layer.engine, 'tesseract 5.3.0');
    assert.equal(layer.lang, 'deu+eng');
    assert.deepEqual(layer.pages.map((p) => [p.page, p.ocr]), [[1, true], [2, false], [3, true]]);

    const pulled = await syncCall(server.app, token, { device: 'bbbbbbbb', cursor: 0 });
    const early = pulled.changes.find((r) => r.id === 'early') as WireRecord;
    assert.equal(early.fields.textLayerHash, job.textLayerHash);
    assert.match(early.clocks.textLayerHash ?? '', /:00server$/);

    // Book synced after OCR finished (e.g. from a second device) also gets it.
    const late = await syncCall(server.app, token, {
      device: 'bbbbbbbb',
      cursor: pulled.cursor,
      changes: [{ type: 'book', id: 'late', fields: { format: 'pdf', fileHash: pdfHash }, clocks: { format: clock(2, 0, 'bbbbbbbb'), fileHash: clock(2, 0, 'bbbbbbbb') } }],
    });
    assert.equal(late.changes.find((r) => r.id === 'late')?.fields.textLayerHash, job.textLayerHash);

    // POST on a finished job reports it without re-running.
    const again = await server.app.inject({ method: 'POST', url: '/api/ocr', headers: bearer(token), payload: { hash: pdfHash } });
    assert.deepEqual(again.json(), { status: 'done', textLayerHash: job.textLayerHash });
    await server.services.ocr.idle();
    assert.equal(engine.calls.length, 2);
  } finally {
    await server.close();
  }
});

test('job states: queued → running → done, with progress', async () => {
  let release: () => void = () => undefined;
  const gate = new Promise<void>((resolve) => {
    release = resolve;
  });
  const engine = fakeEngine(async () => {
    await gate;
    return TSV;
  });
  const server = await createTestServer({ pdfText: fakeText(['', '']), ocrEngine: engine });
  try {
    const { token } = await register(server.app);
    const hash = await upload(server.app, token, FAKE_PDF, 'application/octet-stream', 'scan.pdf');
    // Upload without MIME type: the PDF is recognised by its magic bytes.
    for (let i = 0; i < 50 && engine.calls.length === 0; i++) {
      await new Promise((resolve) => setTimeout(resolve, 10));
    }
    const running = await server.app.inject({ method: 'GET', url: `/api/ocr/${hash}`, headers: bearer(token) });
    assert.deepEqual(running.json(), { status: 'running', pagesDone: 0, pagesTotal: 2 });

    release();
    await server.services.ocr.idle();
    const done = await server.app.inject({ method: 'GET', url: `/api/ocr/${hash}`, headers: bearer(token) });
    assert.equal(done.json().status, 'done');
    assert.equal(done.json().pagesDone, 2);
  } finally {
    await server.close();
  }
});

test('PDFs with native text everywhere are not_needed; failures are reported and retryable', async () => {
  let fail = true;
  const engine = fakeEngine(async () => {
    if (fail) {
      throw new Error('tesseract crashed');
    }
    return TSV;
  });
  const texts = { native: [NATIVE, NATIVE], scanned: [''] };
  let current = texts.native;
  const server = await createTestServer({ pdfText: { pageTexts: async () => current }, ocrEngine: engine });
  try {
    const { token } = await register(server.app);
    const nativeHash = await upload(server.app, token, FAKE_PDF, 'application/pdf');
    await server.services.ocr.idle();
    const nativeJob = await server.app.inject({ method: 'GET', url: `/api/ocr/${nativeHash}`, headers: bearer(token) });
    assert.equal(nativeJob.json().status, 'not_needed');
    assert.equal(nativeJob.json().textLayerHash, undefined);

    current = texts.scanned;
    const forced = await server.app.inject({ method: 'POST', url: '/api/ocr', headers: bearer(token), payload: { hash: nativeHash, force: true } });
    assert.equal(forced.json().status, 'queued');
    await server.services.ocr.idle();
    const failed = await server.app.inject({ method: 'GET', url: `/api/ocr/${nativeHash}`, headers: bearer(token) });
    assert.equal(failed.json().status, 'failed');
    assert.match(failed.json().error, /all 1 scanned pages/);

    fail = false;
    const retry = await server.app.inject({ method: 'POST', url: '/api/ocr', headers: bearer(token), payload: { hash: nativeHash } });
    assert.equal(retry.json().status, 'queued');
    await server.services.ocr.idle();
    const done = await server.app.inject({ method: 'GET', url: `/api/ocr/${nativeHash}`, headers: bearer(token) });
    assert.equal(done.json().status, 'done');
  } finally {
    await server.close();
  }
});

test('a PDF with more scanned pages than one job takes fails before any recognition', async () => {
  const engine = fakeEngine();
  const server = await createTestServer({ pdfText: fakeText(Array<string>(MAX_OCR_PAGES + 1).fill('')), ocrEngine: engine });
  try {
    const { token } = await register(server.app);
    const hash = await upload(server.app, token, FAKE_PDF, 'application/pdf');
    await server.services.ocr.idle();
    const job = await server.app.inject({ method: 'GET', url: `/api/ocr/${hash}`, headers: bearer(token) });
    assert.equal(job.json().status, 'failed');
    assert.match(job.json().error, /2001 scanned pages/);
    assert.deepEqual(engine.calls, []);
  } finally {
    await server.close();
  }
});

test('interrupted jobs are resumed after a restart', async () => {
  const engine = fakeEngine();
  const server = await createTestServer({ pdfText: fakeText(['']), ocrEngine: engine });
  try {
    const { token, userId } = await register(server.app);
    const hash = await upload(server.app, token, FAKE_PDF, 'application/pdf');
    await server.services.ocr.idle();
    server.services.db.prepare("UPDATE ocr_jobs SET status = 'running', pages_done = 0 WHERE user_id = ?").run(userId);
    server.services.ocr.start();
    await server.services.ocr.idle();
    assert.equal(server.services.ocr.get(userId, hash)?.status, 'done');
    assert.equal(engine.calls.length, 2);
  } finally {
    await server.close();
  }
});

test('without OCR tools the API reports unavailable', async () => {
  const server = await createTestServer();
  try {
    const { token } = await register(server.app);
    const hash = await upload(server.app, token, FAKE_PDF, 'application/pdf');
    const post = await server.app.inject({ method: 'POST', url: '/api/ocr', headers: bearer(token), payload: { hash } });
    assert.deepEqual(post.json(), { status: 'unavailable' });
    const get = await server.app.inject({ method: 'GET', url: `/api/ocr/${hash}`, headers: bearer(token) });
    assert.equal(get.json().status, 'unavailable');

    const notPdf = await upload(server.app, token, Buffer.from('plain text'), 'text/plain');
    const rejected = await server.app.inject({ method: 'POST', url: '/api/ocr', headers: bearer(token), payload: { hash: notPdf } });
    assert.equal(rejected.statusCode, 400);
    assert.equal(rejected.json().error, 'not_pdf');
  } finally {
    await server.close();
  }
});

// A minimal one-page PDF with a Helvetica text line, written by hand.
function minimalPdf(text: string): Buffer {
  const objects = [
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >>',
    `<< /Length ${`BT /F1 24 Tf 72 720 Td (${text}) Tj ET`.length} >>\nstream\nBT /F1 24 Tf 72 720 Td (${text}) Tj ET\nendstream`,
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
  ];
  let body = '%PDF-1.4\n';
  const offsets: number[] = [];
  objects.forEach((object, i) => {
    offsets.push(body.length);
    body += `${i + 1} 0 obj\n${object}\nendobj\n`;
  });
  const xref = body.length;
  body += `xref\n0 ${objects.length + 1}\n0000000000 65535 f \n${offsets.map((o) => `${String(o).padStart(10, '0')} 00000 n \n`).join('')}`;
  body += `trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\nstartxref\n${xref}\n%%EOF\n`;
  return Buffer.from(body, 'latin1');
}

test('real poppler/tesseract integration', async (t) => {
  const tools = await detectTools();
  if (!tools.pdftotext || !tools.pdftoppm || !tools.tesseract) {
    t.skip('poppler-utils and tesseract are not installed on this machine');
    return;
  }
  const dir = await mkdtemp(join(tmpdir(), 'readr-ocr-'));
  // The folder stands in for the server's tmp folder, where the tools work.
  const guard = new Guard();
  guard.addRoot(dir, 'read-write');
  try {
    const pdf = join(dir, 'doc.pdf');
    await writeFile(pdf, minimalPdf('Hello readr OCR test'));
    const pages = await new PopplerTextExtractor(tools.pdftotext, guard).pageTexts(pdf, dir);
    assert.equal(pages.length, 1);
    assert.match(pages[0] ?? '', /Hello readr/);
    // More text than the limit stops pdftotext instead of filling memory or disk.
    await assert.rejects(new PopplerTextExtractor(tools.pdftotext, guard, 8).pageTexts(pdf, dir), /more than 8 bytes of text/);
    const engine = new TesseractEngine(tools.pdftoppm, tools.tesseract, guard);
    assert.match(await engine.version(), /tesseract/i);
    const lines = tsvToLines(await engine.recognizePage(pdf, 1, dir, 'eng'));
    assert.ok(lines.some((line) => line.w.some((w) => /readr/i.test(w.t))));
  } finally {
    await rm(dir, { recursive: true, force: true });
  }
});

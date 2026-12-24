import assert from 'node:assert/strict';
import { mkdir, mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';
import yauzl from 'yauzl';
import { zipImagesInNaturalOrder } from '../src/convert/convertService.js';
import { Guard } from 'fsguard';
import { bearer, createTestServer, register, upload } from './helpers.js';

test('CBR pages are re-zipped in natural order with padded names', async () => {
  const dir = await mkdtemp(join(tmpdir(), 'readr-cbz-'));
  // The folder stands in for the server's tmp folder, where conversions write.
  const guard = new Guard();
  guard.addRoot(dir, 'read-write');
  try {
    const src = join(dir, 'extracted');
    await mkdir(join(src, 'sub'), { recursive: true });
    await mkdir(join(src, '__MACOSX'), { recursive: true });
    const files: Record<string, string> = {
      'page10.jpg': 'ten',
      'page2.jpg': 'two',
      'page1.png': 'one',
      'sub/page11.jpg': 'eleven',
      '__MACOSX/._page1.png': 'junk',
      '.DS_Store': 'junk',
      'notes.txt': 'not an image',
      'ComicInfo.xml': '<ComicInfo/>',
    };
    for (const [name, content] of Object.entries(files)) {
      await writeFile(join(src, name), content);
    }
    const out = join(dir, 'out.cbz');
    assert.equal(await zipImagesInNaturalOrder(guard, src, out), 4);

    const zip = await yauzl.fromBufferPromise(await readFile(out), { lazyEntries: true });
    const entries: [string, string][] = [];
    await new Promise<void>((resolve, reject) => {
      zip.on('entry', (entry: yauzl.Entry) => {
        zip.openReadStream(entry, (error, stream) => {
          if (error) {
            reject(error);
            return;
          }
          let data = '';
          stream.on('data', (chunk: Buffer) => {
            data += chunk.toString();
          });
          stream.on('end', () => {
            entries.push([entry.fileName, data]);
            zip.readEntry();
          });
        });
      });
      zip.on('end', () => resolve());
      zip.readEntry();
    });
    assert.deepEqual(entries, [
      ['0001.png', 'one'],
      ['0002.jpg', 'two'],
      ['0003.jpg', 'ten'],
      ['0004.jpg', 'eleven'],
      ['ComicInfo.xml', '<ComicInfo/>'],
    ]);
  } finally {
    await rm(dir, { recursive: true, force: true });
  }
});

test('convert reports missing files, unsupported formats and missing converters', async () => {
  const server = await createTestServer();
  try {
    const { token } = await register(server.app);
    const hash = await upload(server.app, token, Buffer.from('MOBI-ish'), 'application/x-mobipocket-ebook', 'book.mobi');
    const call = (payload: Record<string, unknown>) => server.app.inject({ method: 'POST', url: '/api/convert', headers: bearer(token), payload });

    const missing = await call({ hash: 'a'.repeat(64), fileName: 'x.mobi' });
    assert.equal(missing.statusCode, 404);
    assert.equal(missing.json().error, 'file_not_found');

    const unsupported = await call({ hash, fileName: 'book.docx' });
    assert.equal(unsupported.statusCode, 400);
    assert.equal(unsupported.json().error, 'unsupported_format');

    for (const fileName of ['book.mobi', 'comic.cbr']) {
      const unavailable = await call({ hash, fileName });
      assert.equal(unavailable.statusCode, 422);
      assert.equal(unavailable.json().error, 'converter_unavailable');
    }
  } finally {
    await server.close();
  }
});

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { fromLsar, fromSevenZip } from '../src/convert/archiveContents.js';
import { checkArchive } from '../src/convert/convertService.js';

const GiB = 1024 * 1024 * 1024;

test('lsar listings give entry count and unpacked size', () => {
  const listing = JSON.stringify({
    lsarFormatVersion: 2,
    lsarFormatName: 'RAR 5',
    lsarContents: [
      { XADFileName: 'page1.jpg', XADFileSize: 5000, XADCompressedSize: 4000, XADIndex: 0 },
      { XADFileName: 'sub', XADIsDirectory: 1, XADIndex: 1 },
      { XADFileName: 'sub/page2.jpg', XADFileSize: 7000, XADCompressedSize: 6500, XADIndex: 2 },
    ],
  });
  assert.deepEqual(fromLsar(listing), { entries: 3, bytes: 12000 });
  assert.throws(() => fromLsar(JSON.stringify({ lsarContents: [{ XADFileName: 'stream' }] })), /does not say how large/);
  assert.throws(() => fromLsar('not json'), /could not be listed/);
});

test('7z listings give entry count and unpacked size', () => {
  const listing = [
    '7-Zip [64] 16.02 : Copyright (c) 1999-2016 Igor Pavlov',
    '',
    'Listing archive: comic.cbr',
    '',
    '--',
    'Path = comic.cbr',
    'Type = Rar5',
    'Physical Size = 11000',
    '',
    '----------',
    'Path = page1.jpg',
    'Folder = -',
    'Size = 5000',
    'Packed Size = 4000',
    'Attributes = A',
    '',
    'Path = sub',
    'Folder = +',
    'Size = 0',
    'Attributes = D',
    '',
    'Path = sub/page2.jpg',
    'Folder = -',
    'Size = 7000',
    'Attributes = A',
    '',
  ].join('\r\n');
  assert.deepEqual(fromSevenZip(listing), { entries: 3, bytes: 12000 });
  assert.throws(() => fromSevenZip('----------\nPath = x\nFolder = -\nSize = \n'), /does not say how large/);
  assert.throws(() => fromSevenZip('Path = x\nSize = 1\n'), /could not be listed/);
});

test('archives that unpack into too much are refused before extraction', () => {
  // A few kilobytes of RAR can claim terabytes; the listing is all that is needed to refuse.
  const bomb = fromLsar(JSON.stringify({ lsarContents: [{ XADFileName: 'zeros.jpg', XADFileSize: 1024 * GiB }] }));
  assert.throws(() => checkArchive(bomb), /too large/);
  assert.throws(() => checkArchive({ entries: 20_001, bytes: 1 }), /more than 20000 files/);
  assert.doesNotThrow(() => checkArchive({ entries: 20_000, bytes: 4 * GiB }));
});

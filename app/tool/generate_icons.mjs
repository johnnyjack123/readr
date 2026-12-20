#!/usr/bin/env node
/**
 * Rasterises the app icons (web, Windows, Android) from the extension's SVG
 * sources, so app and extension share one mark.
 *
 * Usage (from the repository root, after `npm install` in `server/`):
 *   node app/tool/generate_icons.mjs
 *
 * sharp is borrowed from the server's dependencies; the Flutter app has no
 * Node dependencies of its own.
 */
import { createRequire } from 'node:module';
import { readFile, writeFile } from 'node:fs/promises';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const app = join(here, '..');
const icons = join(app, '..', 'extension', 'icons');
const sharp = createRequire(join(app, '..', 'server', 'package.json'))('sharp');

const detailed = await readFile(join(icons, 'icon.svg'), 'utf8');
const small = await readFile(join(icons, 'icon-small.svg'), 'utf8');

/**
 * Maskable icons are cropped to a circle by the launcher, so the mark is
 * drawn full-bleed with the book scaled into the 80 % safe zone.
 */
const maskable = detailed
  .replace(/<rect[^>]*\/>/, '<rect width="128" height="128" fill="#213F2C"/>')
  .replace(/(<path d="M61[\s\S]*<\/g>)/, '<g transform="translate(64 66) scale(0.78) translate(-64 -66)">$1</g>');

/**
 * Renders an SVG source at the given pixel size with 4× supersampling.
 * @param {string} svg SVG markup with a 128×128 viewBox.
 * @param {number} size Output edge length in pixels.
 * @returns {Promise<Buffer>} PNG bytes.
 */
const png = (svg, size) =>
  sharp(Buffer.from(svg), { density: (72 * size * 4) / 128 })
    .resize(size, size)
    .png()
    .toBuffer();

/**
 * Packs PNG images into a Windows .ico container (PNG entries, Vista+).
 * @param {{size: number, data: Buffer}[]} images Square PNGs, largest last.
 * @returns {Buffer} ICO bytes.
 */
function ico(images) {
  const header = Buffer.alloc(6 + 16 * images.length);
  header.writeUInt16LE(0, 0);
  header.writeUInt16LE(1, 2);
  header.writeUInt16LE(images.length, 4);
  let offset = header.length;
  images.forEach(({ size, data }, i) => {
    const e = 6 + 16 * i;
    header.writeUInt8(size >= 256 ? 0 : size, e);
    header.writeUInt8(size >= 256 ? 0 : size, e + 1);
    header.writeUInt16LE(1, e + 4);
    header.writeUInt16LE(32, e + 6);
    header.writeUInt32LE(data.length, e + 8);
    header.writeUInt32LE(offset, e + 12);
    offset += data.length;
  });
  return Buffer.concat([header, ...images.map((x) => x.data)]);
}

const pick = (size) => (size < 48 ? small : detailed);
const out = [];
const save = async (path, data) => {
  await writeFile(join(app, path), data);
  out.push(path);
};

await save('web/favicon.png', await png(small, 32));
await save('web/icons/Icon-192.png', await png(detailed, 192));
await save('web/icons/Icon-512.png', await png(detailed, 512));
await save('web/icons/Icon-maskable-192.png', await png(maskable, 192));
await save('web/icons/Icon-maskable-512.png', await png(maskable, 512));

const icoSizes = [16, 24, 32, 48, 64, 128, 256];
await save(
  'windows/runner/resources/app_icon.ico',
  ico(await Promise.all(icoSizes.map(async (size) => ({ size, data: await png(pick(size), size) })))),
);

for (const [dir, size] of [['mdpi', 48], ['hdpi', 72], ['xhdpi', 96], ['xxhdpi', 144], ['xxxhdpi', 192]]) {
  await save(`android/app/src/main/res/mipmap-${dir}/ic_launcher.png`, await png(detailed, size));
}

console.log(out.join('\n'));

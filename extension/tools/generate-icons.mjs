#!/usr/bin/env node
/**
 * Rasterises the extension icons from the SVG sources in `../icons`.
 *
 * Usage (from the repository root, after `npm install` in `server/`):
 *   node extension/tools/generate-icons.mjs
 *
 * sharp is borrowed from the server's dependencies so the extension itself stays
 * dependency-free and loadable via "Load unpacked".
 */
import { createRequire } from 'node:module';
import { readFile } from 'node:fs/promises';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const iconsDir = join(here, '..', 'icons');
const serverRequire = createRequire(join(here, '..', '..', 'server', 'package.json'));

/** @type {import('sharp')} */
let sharp;
try {
  sharp = serverRequire('sharp');
} catch {
  console.error('sharp not found. Run "npm install" in server/ first.');
  process.exit(1);
}

// Fine detail (the text lines on the pages) turns into mush below 48 px, so the
// small sizes use a bolder, edge-to-edge glyph.
const targets = [
  { size: 16, source: 'icon-small.svg' },
  { size: 32, source: 'icon-small.svg' },
  { size: 48, source: 'icon.svg' },
  { size: 128, source: 'icon.svg' },
];

const SOURCE_SIZE = 128;
const SUPERSAMPLING = 4;

for (const { size, source } of targets) {
  const svg = await readFile(join(iconsDir, source));
  // Rendering above the target size and downscaling gives cleaner anti-aliasing
  // than letting librsvg rasterise straight to 16 px.
  const density = (72 * size * SUPERSAMPLING) / SOURCE_SIZE;
  const out = join(iconsDir, `icon-${size}.png`);
  await sharp(svg, { density })
    .resize(size, size, { kernel: 'lanczos3' })
    .png({ compressionLevel: 9 })
    .toFile(out);
  console.log(`wrote ${out}`);
}

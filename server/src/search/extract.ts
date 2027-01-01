import type { Guard } from 'fsguard';
import { posix } from 'node:path';
import type { FileStore } from '../files/fileStore.js';
import { linesToText, type TextLayer } from '../ocr/textLayer.js';
import type { SyncRecord } from '../sync/merge.js';
import type { PdfTextExtractor } from '../tools/pdf.js';
import { decodeEntities, decodeText, htmlToText, scanMarkup } from '../util/html.js';
import { ZipReader } from '../util/zip.js';

/** One indexable unit: a PDF page or a reading section (SYNC.md §5 locators). */
export interface IndexUnit {
  /** 1-based page for fixed-layout documents. */
  page?: number;
  /** Section index for reflowable documents. */
  section?: number;
  /** Plain text. */
  text: string;
}

/** What a book's index content is derived from. */
export interface IndexSource {
  /** Effective format used for extraction. */
  kind: 'pdf' | 'epub' | 'text' | 'html' | 'none';
  /** Main file to read. */
  hash: string | null;
  /** OCR text layer (PDF only). */
  textLayerHash: string | null;
}

/** Largest text file indexed; protects memory on small hosts. */
const MAX_TEXT_BYTES = 64 * 1024 * 1024;

/** Most text kept from one EPUB (UTF-16 code units); later sections are left out. */
const MAX_BOOK_TEXT = 64 * 1024 * 1024;

const MIME_KIND: Readonly<Record<string, IndexSource['kind']>> = {
  'application/pdf': 'pdf',
  'application/epub+zip': 'epub',
  'text/plain': 'text',
  'text/markdown': 'text',
  'text/html': 'html',
  'application/xhtml+xml': 'html',
};

const str = (value: unknown): string | null => (typeof value === 'string' && value.length > 0 ? value : null);

/**
 * Decides which file(s) of a book are indexed and how.
 *
 * Formats with a readable conversion (mobi/azw3) are indexed through their EPUB.
 *
 * @param book - Book record.
 * @returns The index source.
 */
export function indexSourceOf(book: SyncRecord): IndexSource {
  const f = book.fields;
  const format = str(f.format);
  const fileHash = str(f.fileHash);
  const convertedHash = str(f.convertedHash);
  if (convertedHash && str(f.convertedFormat) === 'epub') {
    return { kind: 'epub', hash: convertedHash, textLayerHash: null };
  }
  switch (format) {
    case 'pdf':
      return { kind: 'pdf', hash: fileHash, textLayerHash: str(f.textLayerHash) };
    case 'epub':
    case 'article':
      return { kind: 'epub', hash: fileHash, textLayerHash: null };
    case 'txt':
    case 'md':
      return { kind: 'text', hash: fileHash, textLayerHash: null };
    case 'html':
      return { kind: 'html', hash: fileHash, textLayerHash: null };
    case null: {
      const kind = MIME_KIND[str(f.mime) ?? ''] ?? 'none';
      return { kind, hash: kind === 'none' ? null : fileHash, textLayerHash: kind === 'pdf' ? str(f.textLayerHash) : null };
    }
    default:
      return { kind: 'none', hash: null, textLayerHash: null };
  }
}

/**
 * Extracts the indexable text of a book.
 *
 * @param userId - Owner.
 * @param source - What to index (from {@link indexSourceOf}).
 * @param ctx - File store, optional pdftotext wrapper and a scratch directory.
 * @returns Units to index, or `'missing'` when a referenced file has not been uploaded yet.
 */
export async function extractUnits(
  userId: string,
  source: IndexSource,
  ctx: { files: FileStore; pdfText: PdfTextExtractor | null; workDir: string; signal?: AbortSignal },
): Promise<IndexUnit[] | 'missing'> {
  if (source.kind === 'none' || source.hash === null) {
    return [];
  }
  const { files } = ctx;
  if (!files.get(userId, source.hash) || (source.textLayerHash && !files.get(userId, source.textLayerHash))) {
    return 'missing';
  }
  const path = files.pathOf(userId, source.hash);

  switch (source.kind) {
    case 'pdf': {
      const native = ctx.pdfText ? await ctx.pdfText.pageTexts(path, ctx.workDir, ctx.signal) : [];
      const ocrText = new Map<number, string>();
      if (source.textLayerHash) {
        const layer = JSON.parse(await files.guard.readText(files.pathOf(userId, source.textLayerHash), 'utf8')) as TextLayer;
        for (const page of layer.pages ?? []) {
          if (page.ocr) {
            ocrText.set(page.page, linesToText(page.lines));
          }
        }
      }
      const pageCount = Math.max(native.length, ...ocrText.keys(), 0);
      const units: IndexUnit[] = [];
      for (let page = 1; page <= pageCount; page++) {
        const text = (ocrText.get(page) ?? native[page - 1] ?? '').trim();
        if (text.length > 0) {
          units.push({ page, text });
        }
      }
      return units;
    }
    case 'epub':
      return extractEpub(files.guard, path);
    case 'text':
    case 'html': {
      if ((await files.guard.metadata(path)).size > MAX_TEXT_BYTES) {
        return [];
      }
      const raw = decodeText(await files.guard.read(path));
      const text = source.kind === 'html' ? htmlToText(raw) : raw;
      return text.trim().length > 0 ? [{ section: 0, text }] : [];
    }
  }
}

/**
 * Extracts one unit per spine item of an EPUB; `section` is the spine index, matching the
 * app's reflowable locators.
 *
 * @param guard - File guard that must allow reading `path`.
 * @param path - EPUB file path.
 * @returns Units in spine order (empty sections are skipped but keep their index).
 */
export async function extractEpub(guard: Guard, path: string): Promise<IndexUnit[]> {
  const zip = await ZipReader.open(guard, path);
  try {
    const container = (await zip.read('META-INF/container.xml'))?.toString('utf8') ?? '';
    const opfPath = /full-path\s*=\s*"([^"]+)"/.exec(container)?.[1];
    if (!opfPath) {
      return [];
    }
    const opf = (await zip.read(opfPath))?.toString('utf8') ?? '';
    const opfDir = posix.dirname(opfPath);

    const manifest = new Map<string, string>();
    const spine: (string | null)[] = [];
    scanMarkup(opf, {
      tag: ({ name, closing, raw }) => {
        if (closing) {
          return;
        }
        if (name === 'item' || name === 'opf:item') {
          const id = attr(raw, 'id');
          const href = attr(raw, 'href');
          if (id && href) {
            manifest.set(id, href);
          }
        } else if (name === 'itemref' || name === 'opf:itemref') {
          spine.push(attr(raw, 'idref'));
        }
      },
    });

    const units: IndexUnit[] = [];
    let kept = 0;
    for (const [section, idref] of spine.entries()) {
      const href = idref ? manifest.get(idref) : undefined;
      const name = href ? entryName(href) : null;
      if (name === null) {
        continue;
      }
      const content = await zip.read(posix.normalize(posix.join(opfDir === '.' ? '' : opfDir, name)));
      if (!content) {
        continue;
      }
      const text = htmlToText(decodeText(content));
      if (text.length > 0) {
        units.push({ section, text });
        kept += text.length;
        if (kept > MAX_BOOK_TEXT) {
          break;
        }
      }
    }
    return units;
  } finally {
    zip.close();
  }
}

/** The archive entry a manifest `href` points to, or `null` for a malformed one. */
function entryName(href: string): string | null {
  try {
    return decodeURIComponent(href.split('#')[0] ?? '');
  } catch {
    return null;
  }
}

function attr(tag: string, name: string): string | null {
  const match = new RegExp(`\\s${name}\\s*=\\s*("([^"]*)"|'([^']*)')`).exec(tag);
  const value = match?.[2] ?? match?.[3];
  return value === undefined ? null : decodeEntities(value);
}

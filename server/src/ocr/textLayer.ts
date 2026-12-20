/** MIME type of stored text layer files (SYNC.md §7 OCR). */
export const TEXT_LAYER_MIME = 'application/vnd.readr.textlayer+json';

/** Normalised box `[x, y, w, h]`, origin top-left, values 0..1 with 4 decimals. */
export type Box = [number, number, number, number];

/** One recognised word. */
export interface TextLayerWord {
  /** Word text. */
  t: string;
  /** Word box. */
  b: Box;
  /** Confidence 0..100. */
  c: number;
}

/** One recognised line. */
export interface TextLayerLine {
  /** Line box (union of its words). */
  b: Box;
  /** Words in reading order. */
  w: TextLayerWord[];
}

/** A page of the text layer: either native text (not recognised) or OCR lines. */
export type TextLayerPage = { page: number; ocr: false } | { page: number; ocr: true; lines: TextLayerLine[] };

/** Text layer file format, version 1. */
export interface TextLayer {
  /** Format version. */
  v: 1;
  /** sha256 of the source PDF. */
  source: string;
  /** OCR engine and version. */
  engine: string;
  /** Languages passed to the engine. */
  lang: string;
  /** One entry per PDF page. */
  pages: TextLayerPage[];
}

interface PixelBox {
  left: number;
  top: number;
  width: number;
  height: number;
}

const round4 = (value: number): number => Math.round(Math.min(Math.max(value, 0), 1) * 10_000) / 10_000;

function normalise(box: PixelBox, pageWidth: number, pageHeight: number): Box {
  return [round4(box.left / pageWidth), round4(box.top / pageHeight), round4(box.width / pageWidth), round4(box.height / pageHeight)];
}

function union(boxes: PixelBox[]): PixelBox {
  const left = Math.min(...boxes.map((b) => b.left));
  const top = Math.min(...boxes.map((b) => b.top));
  const right = Math.max(...boxes.map((b) => b.left + b.width));
  const bottom = Math.max(...boxes.map((b) => b.top + b.height));
  return { left, top, width: right - left, height: bottom - top };
}

/**
 * Converts tesseract TSV output for one page into text layer lines.
 *
 * Words (level 5) are grouped by block, paragraph and line number in tesseract's reading
 * order. Boxes are normalised by the page size from the level 1 row; if that row is
 * missing the extent of all boxes is used instead.
 *
 * @param tsv - Raw TSV including the header row.
 * @returns Lines with words; empty for blank pages.
 */
export function tsvToLines(tsv: string): TextLayerLine[] {
  const rows = tsv.split(/\r?\n/).filter((row) => row.length > 0);
  const header = rows.shift()?.split('\t') ?? [];
  const col = (name: string): number => header.indexOf(name);
  const idx = {
    level: col('level'),
    block: col('block_num'),
    par: col('par_num'),
    line: col('line_num'),
    left: col('left'),
    top: col('top'),
    width: col('width'),
    height: col('height'),
    conf: col('conf'),
    text: col('text'),
  };
  if (Object.values(idx).some((i) => i < 0)) {
    return [];
  }

  let pageWidth = 0;
  let pageHeight = 0;
  const groups = new Map<string, { box: PixelBox; text: string; conf: number }[]>();

  for (const row of rows) {
    const cells = row.split('\t');
    const num = (i: number): number => Number(cells[i] ?? NaN);
    const level = num(idx.level);
    const box: PixelBox = { left: num(idx.left), top: num(idx.top), width: num(idx.width), height: num(idx.height) };
    if (level === 1) {
      pageWidth = box.width;
      pageHeight = box.height;
      continue;
    }
    if (level !== 5) {
      continue;
    }
    const text = (cells[idx.text] ?? '').trim();
    const conf = num(idx.conf);
    if (text === '' || conf < 0 || Object.values(box).some((v) => !Number.isFinite(v))) {
      continue;
    }
    const key = `${cells[idx.block]}:${cells[idx.par]}:${cells[idx.line]}`;
    const words = groups.get(key) ?? [];
    words.push({ box, text, conf });
    groups.set(key, words);
  }

  if (pageWidth <= 0 || pageHeight <= 0) {
    const all = [...groups.values()].flat().map((w) => w.box);
    if (all.length === 0) {
      return [];
    }
    const extent = union(all);
    pageWidth = extent.left + extent.width;
    pageHeight = extent.top + extent.height;
  }

  return [...groups.values()].map((words) => ({
    b: normalise(union(words.map((w) => w.box)), pageWidth, pageHeight),
    w: words.map((w) => ({
      t: w.text,
      b: normalise(w.box, pageWidth, pageHeight),
      c: Math.round(Math.min(Math.max(w.conf, 0), 100)),
    })),
  }));
}

/**
 * Joins the words of OCR lines into plain text (one line per row), e.g. for indexing.
 *
 * @param lines - Text layer lines.
 * @returns Plain text.
 */
export function linesToText(lines: TextLayerLine[]): string {
  return lines.map((line) => line.w.map((word) => word.t).join(' ')).join('\n');
}

/**
 * Counts the characters that matter for deciding whether a page has native text.
 *
 * @param text - Page text from pdftotext.
 * @returns Number of non-whitespace characters.
 */
export function nonSpaceLength(text: string): number {
  return text.replace(/\s+/g, '').length;
}

/** Pages with fewer non-space characters than this are OCR'd (SYNC.md §7). */
export const NATIVE_TEXT_MIN_CHARS = 20;

import { canRun } from './process.js';

/** External programs found on `PATH`; `null` means unavailable. */
export interface ToolPaths {
  /** Calibre's `ebook-convert`. */
  ebookConvert: string | null;
  /** `unar` (preferred) for RAR/CBR extraction; only set together with {@link lsar}. */
  unar: string | null;
  /** `lsar`, unar's lister: says how large an archive unpacks before unar runs. */
  lsar: string | null;
  /** `7z`/`7zz`/`7za` as fallback RAR extractor. */
  sevenZip: string | null;
  /** Poppler `pdftotext`. */
  pdftotext: string | null;
  /** Poppler `pdftoppm`. */
  pdftoppm: string | null;
  /** `tesseract` OCR engine. */
  tesseract: string | null;
}

/** Tool set with nothing available; handy for tests. */
export const NO_TOOLS: ToolPaths = {
  ebookConvert: null,
  unar: null,
  lsar: null,
  sevenZip: null,
  pdftotext: null,
  pdftoppm: null,
  tesseract: null,
};

async function first(candidates: string[], args: string[]): Promise<string | null> {
  for (const candidate of candidates) {
    if (await canRun(candidate, args)) {
      return candidate;
    }
  }
  return null;
}

/**
 * Probes `PATH` for all optional converters in parallel.
 *
 * @returns The command name of each tool found.
 */
export async function detectTools(): Promise<ToolPaths> {
  const [ebookConvert, unarFound, lsarFound, sevenZip, pdftotext, pdftoppm, tesseract] = await Promise.all([
    first(['ebook-convert'], ['--version']),
    first(['unar'], ['-v']),
    first(['lsar'], ['-v']),
    first(['7z', '7zz', '7za'], ['i']),
    first(['pdftotext'], ['-v']),
    first(['pdftoppm'], ['-v']),
    first(['tesseract'], ['--version']),
  ]);
  // unar is only used after lsar has listed the archive; both ship in the same package.
  const unar = unarFound && lsarFound;
  return { ebookConvert, unar: unar ? unarFound : null, lsar: unar ? lsarFound : null, sevenZip, pdftotext, pdftoppm, tesseract };
}

/**
 * Summarises tool availability for `/api/health`.
 *
 * @param tools - Detected tools.
 * @returns The `converters` object of the health response.
 */
export function converterFlags(tools: ToolPaths): { ebook: boolean; rar: boolean; ocr: boolean } {
  return {
    ebook: tools.ebookConvert !== null,
    rar: tools.unar !== null || tools.sevenZip !== null,
    ocr: tools.tesseract !== null && tools.pdftotext !== null && tools.pdftoppm !== null,
  };
}

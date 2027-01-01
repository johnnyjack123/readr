import { FsGuardError, type Guard } from 'fsguard';
import { join } from 'node:path';
import { runTool, ToolError } from './process.js';

/**
 * Most text read from one PDF. A few kilobytes of compressed stream can hold megabytes of
 * text, so the output is capped rather than the file; 64 MiB is some 20,000 dense pages.
 */
export const MAX_PDF_TEXT_BYTES = 64 * 1024 * 1024;

/** Extracts the native (embedded) text of a PDF, one string per page. */
export interface PdfTextExtractor {
  /**
   * @param pdfPath - PDF file.
   * @param workDir - Existing scratch directory.
   * @param signal - Aborts the extraction.
   * @returns Page texts; index 0 is page 1.
   */
  pageTexts(pdfPath: string, workDir: string, signal?: AbortSignal): Promise<string[]>;
}

/** Recognises text on PDF pages that have no usable text layer. */
export interface OcrEngine {
  /**
   * @returns Engine name and version, e.g. `tesseract 5.3.0`.
   */
  version(): Promise<string>;

  /**
   * Rasterises one page and runs OCR on it.
   *
   * @param pdfPath - PDF file.
   * @param page - 1-based page number.
   * @param workDir - Existing scratch directory.
   * @param langs - Tesseract language list, e.g. `deu+eng`.
   * @param signal - Aborts the run.
   * @returns Tesseract TSV output.
   */
  recognizePage(pdfPath: string, page: number, workDir: string, langs: string, signal?: AbortSignal): Promise<string>;
}

/**
 * {@link PdfTextExtractor} backed by poppler's `pdftotext`.
 *
 * Runs once per document instead of once per page: pdftotext terminates every page with a
 * form feed, so splitting on `\f` yields exactly the per-page result of `-f N -l N`
 * without spawning hundreds of processes for long documents.
 */
export class PopplerTextExtractor implements PdfTextExtractor {
  /**
   * @param command - `pdftotext` command name.
   * @param guard - File guard; the PDF and the work directory must lie in its roots.
   */
  constructor(
    private readonly command: string,
    private readonly guard: Guard,
    private readonly maxBytes = MAX_PDF_TEXT_BYTES,
  ) {}

  /**
   * @inheritdoc
   * @throws {Error} If the text is longer than the limit; pdftotext is stopped there.
   */
  async pageTexts(pdfPath: string, _workDir: string, signal?: AbortSignal): Promise<string[]> {
    // pdftotext opens the PDF itself.
    this.guard.check('read', pdfPath);
    let text: string;
    try {
      // To stdout, where the limit stops pdftotext; a file would fill the disk first.
      ({ stdout: text } = await runTool(this.command, ['-enc', 'UTF-8', pdfPath, '-'], { timeoutMs: 10 * 60_000, signal, maxBuffer: this.maxBytes }));
    } catch (error) {
      if (error instanceof ToolError && error.tooMuchOutput) {
        throw new Error(`The PDF holds more than ${this.maxBytes} bytes of text`, { cause: error });
      }
      throw error;
    }
    const pages = text.split('\f');
    // The text after the final form feed is always empty.
    if (pages.length > 1 && pages.at(-1)?.trim() === '') {
      pages.pop();
    }
    return pages;
  }
}

/**
 * {@link OcrEngine} using `pdftoppm` (300 dpi, grayscale PNG) and `tesseract` (TSV output).
 */
export class TesseractEngine implements OcrEngine {
  private cachedVersion: string | null = null;

  /**
   * @param pdftoppm - `pdftoppm` command name.
   * @param tesseract - `tesseract` command name.
   * @param guard - File guard; the PDF and the work directory must lie in its roots.
   */
  constructor(
    private readonly pdftoppm: string,
    private readonly tesseract: string,
    private readonly guard: Guard,
  ) {}

  /** @inheritdoc */
  async version(): Promise<string> {
    if (this.cachedVersion === null) {
      const { stdout, stderr } = await runTool(this.tesseract, ['--version'], { timeoutMs: 20_000 });
      // Tesseract 4 printed the version to stderr, 5 to stdout.
      const firstLine = (stdout.trim() || stderr.trim()).split('\n')[0]?.trim();
      this.cachedVersion = firstLine && firstLine.length > 0 ? firstLine : 'tesseract';
    }
    return this.cachedVersion;
  }

  /** @inheritdoc */
  async recognizePage(pdfPath: string, page: number, workDir: string, langs: string, signal?: AbortSignal): Promise<string> {
    const base = join(workDir, `page-${page}`);
    const png = `${base}.png`;
    // pdftoppm and tesseract open the files themselves.
    this.guard.check('read', pdfPath);
    this.guard.check('open:x', png);
    try {
      await runTool(
        this.pdftoppm,
        ['-r', '300', '-f', String(page), '-l', String(page), '-png', '-gray', '-singlefile', pdfPath, base],
        { timeoutMs: 3 * 60_000, signal },
      );
      // OpenMP threads make tesseract slower for single images and starve the host.
      const { stdout } = await runTool(this.tesseract, [png, 'stdout', '-l', langs, 'tsv'], {
        timeoutMs: 5 * 60_000,
        signal,
        env: { OMP_THREAD_LIMIT: '1' },
      });
      return stdout;
    } finally {
      await this.guard.deleteFile(png).catch(ignoreMissing);
    }
  }
}

/** Swallows `not-found` (the tool failed before writing its output); rethrows the rest. */
function ignoreMissing(error: unknown): void {
  if (!(error instanceof FsGuardError && error.code === 'not-found')) {
    throw error;
  }
}

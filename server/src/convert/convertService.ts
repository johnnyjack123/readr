import { extname, join, relative, sep } from 'node:path';
import type { FastifyBaseLogger } from 'fastify';
import type { DirEntry, Guard } from 'fsguard';
import type { Db } from '../db/database.js';
import type { FileStore } from '../files/fileStore.js';
import { ApiError } from '../http/errors.js';
import type { ToolPaths } from '../tools/detect.js';
import { runTool } from '../tools/process.js';
import { Limiter, naturalCompare } from '../util/limiter.js';
import { writeZip } from '../util/zip.js';
import { type ArchiveContents, fromLsar, fromSevenZip } from './archiveContents.js';

/** Result of `POST /api/convert` (SYNC.md §7). */
export interface ConversionResult {
  /** sha256 of the converted file. */
  hash: string;
  /** Target format (`epub` or `cbz`). */
  format: 'epub' | 'cbz';
  /** Suggested file name of the converted file. */
  fileName: string;
  /** Size in bytes. */
  size: number;
  /** MIME type. */
  mime: string;
}

const EBOOK_SOURCES = new Set(['mobi', 'azw', 'azw3', 'prc', 'fb2']);
const RAR_SOURCES = new Set(['cbr', 'rar']);
const IMAGE_EXTENSIONS = new Set(['.jpg', '.jpeg', '.png', '.gif', '.webp', '.bmp', '.avif', '.jxl']);
const TARGET_MIME = { epub: 'application/epub+zip', cbz: 'application/vnd.comicbook+zip' } as const;

// Unpacked comics larger than this are rejected (zip bomb guard).
const MAX_EXTRACTED_BYTES = 4 * 1024 * 1024 * 1024;
// Pages of the thickest comic omnibus, with room to spare.
const MAX_ARCHIVE_ENTRIES = 20_000;

/**
 * Converts formats the app cannot render natively, caching results by source hash.
 */
export class ConvertService {
  // Calibre needs ~300 MB RAM; one conversion at a time keeps a Pi responsive.
  private readonly limiter = new Limiter(1);
  private readonly inFlight = new Map<string, Promise<ConversionResult>>();

  /**
   * @param db - Database handle for the `conversions` cache table.
   * @param files - File storage.
   * @param tools - Detected external tools.
   * @param log - Logger.
   */
  constructor(
    private readonly db: Db,
    private readonly files: FileStore,
    private readonly tools: ToolPaths,
    private readonly log: FastifyBaseLogger,
  ) {}

  /**
   * Converts an uploaded file, or returns the cached conversion.
   *
   * @param userId - Owner.
   * @param hash - Hash of the uploaded source file.
   * @param fileName - Original file name; its extension selects the converter.
   * @returns The converted file's metadata.
   * @throws {ApiError} 404 `file_not_found`, 400 `unsupported_format`,
   *   422 `converter_unavailable` or 422 `conversion_failed`.
   */
  async convert(userId: string, hash: string, fileName: string): Promise<ConversionResult> {
    if (!this.files.get(userId, hash)) {
      throw new ApiError(404, 'file_not_found', 'Upload the source file before converting it');
    }
    const ext = extname(fileName).slice(1).toLowerCase();
    const format = EBOOK_SOURCES.has(ext) ? 'epub' : RAR_SOURCES.has(ext) ? 'cbz' : null;
    if (format === null) {
      throw new ApiError(400, 'unsupported_format', `Cannot convert .${ext || '?'} files`);
    }
    if (format === 'epub' && !this.tools.ebookConvert) {
      throw new ApiError(422, 'converter_unavailable', 'Calibre (ebook-convert) is not installed on the server');
    }
    if (format === 'cbz' && !this.tools.unar && !this.tools.sevenZip) {
      throw new ApiError(422, 'converter_unavailable', 'Neither unar nor 7z is installed on the server');
    }

    const cached = this.cached(userId, hash, format);
    if (cached) {
      return cached;
    }
    const key = `${userId}:${hash}:${format}`;
    let pending = this.inFlight.get(key);
    if (!pending) {
      pending = this.limiter
        .run(() => this.run(userId, hash, ext, format, fileName))
        .finally(() => this.inFlight.delete(key));
      this.inFlight.set(key, pending);
    }
    return pending;
  }

  private cached(userId: string, hash: string, format: 'epub' | 'cbz'): ConversionResult | null {
    const row = this.db
      .prepare('SELECT dst_hash, file_name FROM conversions WHERE user_id = ? AND src_hash = ? AND format = ?')
      .get(userId, hash, format) as { dst_hash: string; file_name: string } | undefined;
    const file = row ? this.files.get(userId, row.dst_hash) : null;
    if (!row || !file) {
      return null;
    }
    return { hash: file.hash, format, fileName: row.file_name, size: file.size, mime: TARGET_MIME[format] };
  }

  private async run(userId: string, hash: string, ext: string, format: 'epub' | 'cbz', fileName: string): Promise<ConversionResult> {
    const guard = this.files.guard;
    const workDir = await this.files.createWorkDir('-convert');
    try {
      // Tools pick the input format from the extension, so the source needs its real one.
      // A copy, not a hard link: fsguard refuses files with more than one link.
      const input = join(workDir, `input.${ext}`);
      await guard.copy(this.files.pathOf(userId, hash), input);
      const output = join(workDir, `output.${format}`);
      // The converters read and write these paths themselves.
      guard.check('read', input);
      guard.check('open:x', output);

      if (format === 'epub') {
        await runTool(this.tools.ebookConvert as string, [input, output], {
          timeoutMs: 10 * 60_000,
          cwd: workDir,
          env: { QT_QPA_PLATFORM: 'offscreen' },
        });
      } else {
        const extracted = join(workDir, 'pages');
        await guard.createDir(extracted);
        // Checked before extracting: afterwards the disk would already be full.
        checkArchive(
          this.tools.unar
            ? fromLsar((await runTool(this.tools.lsar as string, ['-j', input], { timeoutMs: 60_000 })).stdout)
            : fromSevenZip((await runTool(this.tools.sevenZip as string, ['l', '-slt', input], { timeoutMs: 60_000 })).stdout),
        );
        if (this.tools.unar) {
          await runTool(this.tools.unar, ['-quiet', '-force-overwrite', '-no-directory', '-output-directory', extracted, input], {
            timeoutMs: 5 * 60_000,
          });
        } else {
          await runTool(this.tools.sevenZip as string, ['x', '-y', `-o${extracted}`, input], { timeoutMs: 5 * 60_000 });
        }
        await zipImagesInNaturalOrder(guard, extracted, output);
      }

      const targetName = `${fileName.slice(0, fileName.length - extname(fileName).length) || 'converted'}.${format}`;
      const stored = await this.files.putTempFile(userId, output, { mime: TARGET_MIME[format], name: targetName });
      this.db
        .prepare(
          `INSERT INTO conversions (user_id, src_hash, dst_hash, format, file_name, created_at) VALUES (?, ?, ?, ?, ?, ?)
           ON CONFLICT(user_id, src_hash, format) DO UPDATE SET dst_hash = excluded.dst_hash, file_name = excluded.file_name`,
        )
        .run(userId, hash, stored.hash, format, targetName, Date.now());
      this.log.info({ src: hash, dst: stored.hash, format }, 'Conversion finished');
      return { hash: stored.hash, format, fileName: targetName, size: stored.size, mime: TARGET_MIME[format] };
    } catch (error) {
      if (error instanceof ApiError) {
        throw error;
      }
      this.log.warn({ err: error, src: hash, format }, 'Conversion failed');
      throw new ApiError(422, 'conversion_failed', error instanceof Error ? error.message : 'Conversion failed');
    } finally {
      await this.files.removeWorkDir(workDir);
    }
  }
}

/**
 * Packs the images below `dir` into a CBZ, in natural order of their relative paths.
 *
 * Entries are renamed to zero-padded sequence numbers because many comic readers sort zip
 * entries lexically, which would put `page10` before `page2`. A `ComicInfo.xml` is kept.
 *
 * @param guard - File guard; `dir` and `target` must lie in its roots.
 * @param dir - Directory with extracted files (searched recursively).
 * @param target - Output `.cbz` path.
 * @returns Number of pages written.
 * @throws {Error} If no images are found or the content is unreasonably large.
 */
export async function zipImagesInNaturalOrder(guard: Guard, dir: string, target: string): Promise<number> {
  const all = await listFiles(guard, dir);
  const images: string[] = [];
  let comicInfo: string | null = null;
  let total = 0;
  for (const entry of all) {
    const full = entry.path;
    const rel = relative(dir, full).split(sep).join('/');
    if (rel.split('/').some((part) => part.startsWith('.') || part === '__MACOSX')) {
      continue;
    }
    if (entry.name.toLowerCase() === 'comicinfo.xml') {
      comicInfo = full;
      continue;
    }
    if (IMAGE_EXTENSIONS.has(extname(entry.name).toLowerCase())) {
      total += (await guard.metadata(full)).size;
      images.push(rel);
    }
  }
  if (images.length === 0) {
    throw new Error('The archive contains no images');
  }
  if (total > MAX_EXTRACTED_BYTES) {
    throw new Error('The archive is too large');
  }
  images.sort(naturalCompare);
  const width = Math.max(4, String(images.length).length);
  const entries = images.map((rel, i) => ({
    name: `${String(i + 1).padStart(width, '0')}${extname(rel).toLowerCase()}`,
    path: join(dir, ...rel.split('/')),
    // Images are already compressed; deflating them again only burns CPU.
    compress: false,
  }));
  if (comicInfo) {
    entries.push({ name: 'ComicInfo.xml', path: comicInfo, compress: true });
  }
  await writeZip(entries, { guard, path: target });
  return images.length;
}

/**
 * Refuses archives that would unpack into too many files or too many bytes.
 *
 * @param contents - What the archive says it holds.
 * @throws {Error} If it is beyond the limits.
 */
export function checkArchive(contents: ArchiveContents): void {
  if (contents.entries > MAX_ARCHIVE_ENTRIES) {
    throw new Error(`The archive holds more than ${MAX_ARCHIVE_ENTRIES} files`);
  }
  if (contents.bytes > MAX_EXTRACTED_BYTES) {
    throw new Error('The archive is too large');
  }
}

/** Regular files below `dir`, at any depth; links are not followed. */
async function listFiles(guard: Guard, dir: string): Promise<DirEntry[]> {
  const files: DirEntry[] = [];
  for (const entry of await guard.listDir(dir)) {
    if (entry.kind === 'dir') {
      files.push(...(await listFiles(guard, entry.path)));
    } else if (entry.kind === 'file') {
      files.push(entry);
    }
  }
  return files;
}

import type { Readable } from 'node:stream';
import { pipeline } from 'node:stream/promises';
import type { Guard } from 'fsguard';
import yauzl from 'yauzl';
import yazl from 'yazl';

/**
 * Random-access reader for zip archives (EPUB, CBZ) that reads entries on demand instead
 * of inflating the whole archive.
 */
export class ZipReader {
  private constructor(
    private readonly zip: yauzl.ZipFile,
    private readonly entries: Map<string, yauzl.Entry>,
  ) {}

  /**
   * Opens an archive and indexes its central directory.
   *
   * @param guard - File guard that must allow reading `path`.
   * @param path - Archive path.
   * @returns The reader; call {@link close} when done.
   * @throws {Error} If the file is not a valid zip.
   * @throws {FsGuardError} If the guard refuses to read `path`.
   */
  static async open(guard: Guard, path: string): Promise<ZipReader> {
    // yauzl opens the file itself.
    guard.check('read', path);
    const zip = await yauzl.openPromise(path, { lazyEntries: true, autoClose: false });
    const entries = new Map<string, yauzl.Entry>();
    await new Promise<void>((resolve, reject) => {
      zip.on('entry', (entry: yauzl.Entry) => {
        entries.set(entry.fileName, entry);
        zip.readEntry();
      });
      zip.once('end', () => resolve());
      zip.once('error', reject);
      zip.readEntry();
    });
    return new ZipReader(zip, entries);
  }

  /** Entry names in archive order. */
  get names(): string[] {
    return [...this.entries.keys()];
  }

  /**
   * Reads one entry into memory.
   *
   * @param name - Entry path inside the archive.
   * @param maxBytes - Refuse entries larger than this (zip bomb guard).
   * @returns The content, or `null` if missing or too large.
   */
  async read(name: string, maxBytes = 32 * 1024 * 1024): Promise<Buffer | null> {
    const entry = this.entries.get(name);
    if (!entry || entry.uncompressedSize > maxBytes) {
      return null;
    }
    const stream: Readable = await this.zip.openReadStreamPromise(entry);
    const chunks: Buffer[] = [];
    for await (const chunk of stream) {
      chunks.push(chunk as Buffer);
    }
    return Buffer.concat(chunks);
  }

  /** Releases the file handle. */
  close(): void {
    this.zip.close();
  }
}

/** An entry to write with {@link writeZip}. */
export type ZipEntryInput =
  | { name: string; data: Buffer; compress: boolean }
  | { name: string; path: string; compress: boolean };

/**
 * Writes a zip archive in entry order.
 *
 * DOS timestamps only: the Info-ZIP timestamp extra field would violate the EPUB OCF rule
 * that the `mimetype` entry carries no extra field.
 *
 * @param entries - Entries in the order they must appear.
 * @param output - Guard and path of the output file; omit to get a Buffer. Entries read from
 *   files need it too.
 * @returns The archive bytes when no output was given.
 * @throws {Error} If an entry is read from a file without an output guard.
 * @throws {FsGuardError} If the guard refuses an entry's file or the output path.
 */
export async function writeZip(entries: ZipEntryInput[], output?: { guard: Guard; path: string }): Promise<Buffer | void> {
  const zip = new yazl.ZipFile();
  const mtime = new Date();
  for (const entry of entries) {
    const options = { compress: entry.compress, forceDosTimestamp: true, mtime };
    if ('data' in entry) {
      zip.addBuffer(entry.data, entry.name, options);
    } else {
      if (!output) {
        throw new Error('writeZip needs a guard to read entries from files');
      }
      // yazl opens the file itself when it gets to the entry.
      output.guard.check('read', entry.path);
      zip.addFile(entry.path, entry.name, options);
    }
  }
  zip.end();
  if (output) {
    const handle = await output.guard.open(output.path, 'x');
    await pipeline(zip.outputStream, handle.createWriteStream());
    return;
  }
  const chunks: Buffer[] = [];
  for await (const chunk of zip.outputStream) {
    chunks.push(chunk as Buffer);
  }
  return Buffer.concat(chunks);
}

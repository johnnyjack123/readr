import { createWriteStream } from './fsGuard.js';
import type { Readable } from 'node:stream';
import { pipeline } from 'node:stream/promises';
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
   * @param path - Archive path.
   * @returns The reader; call {@link close} when done.
   * @throws {Error} If the file is not a valid zip.
   */
  static async open(path: string): Promise<ZipReader> {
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
 * @param target - Output path; omit to get a Buffer.
 * @returns The archive bytes when no target was given.
 */
export async function writeZip(entries: ZipEntryInput[], target?: string): Promise<Buffer | void> {
  const zip = new yazl.ZipFile();
  const mtime = new Date();
  for (const entry of entries) {
    const options = { compress: entry.compress, forceDosTimestamp: true, mtime };
    if ('data' in entry) {
      zip.addBuffer(entry.data, entry.name, options);
    } else {
      zip.addFile(entry.path, entry.name, options);
    }
  }
  zip.end();
  if (target) {
    await pipeline(zip.outputStream, createWriteStream(target));
    return;
  }
  const chunks: Buffer[] = [];
  for await (const chunk of zip.outputStream) {
    chunks.push(chunk as Buffer);
  }
  return Buffer.concat(chunks);
}

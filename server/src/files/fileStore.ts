import { createHash, randomBytes } from 'node:crypto';
import { createReadStream, existsSync } from 'node:fs';
import { open, readdir, stat } from 'node:fs/promises';
import { dirname, join } from 'node:path';
import { Transform, type Readable } from 'node:stream';
import { pipeline } from 'node:stream/promises';
import type { Db } from '../db/database.js';
import { ApiError } from '../http/errors.js';
import { allowRoot, createWriteStream, mkdir, rename, rm, unlink, writeFile } from '../util/fsGuard.js';

/** A lower-case sha256 hex digest. */
export const SHA256_PATTERN = '^[0-9a-f]{64}$';

const SHA256_REGEX = new RegExp(SHA256_PATTERN);
const USER_ID_REGEX = /^[A-Za-z0-9-]+$/;

/** Metadata of a stored file. */
export interface StoredFile {
  /** sha256 hex digest of the content. */
  hash: string;
  /** Size in bytes. */
  size: number;
  /** MIME type sent with downloads. */
  mime: string;
  /** Original file name, if known. */
  name: string | null;
  /** Upload time in epoch ms. */
  createdAt: number;
}

interface FileRow {
  hash: string;
  size: number;
  mime: string;
  name: string | null;
  created_at: number;
}

/** Listener invoked after a new file became available for a user. */
export type FileStoredListener = (userId: string, file: StoredFile) => void;

/**
 * Content-addressed per-user blob storage under `DATA_DIR/users/<user>/files/<ab>/<sha256>`.
 *
 * Writes go to `DATA_DIR/tmp` first and are renamed into place, so a crash never leaves a
 * truncated file under its final hash.
 */
export class FileStore {
  private readonly tmpDir: string;
  private readonly listeners: FileStoredListener[] = [];

  /**
   * @param db - Database handle for the `files` table.
   * @param dataDir - Root data directory.
   */
  constructor(
    private readonly db: Db,
    private readonly dataDir: string,
  ) {
    this.tmpDir = join(dataDir, 'tmp');
    // Everything the store writes or deletes lies below the data directory.
    allowRoot(dataDir);
  }

  /**
   * Creates the temp directory and removes leftovers of interrupted uploads.
   */
  async init(): Promise<void> {
    await rm(this.tmpDir, { recursive: true, force: true });
    await mkdir(this.tmpDir, { recursive: true });
  }

  /**
   * Registers a listener for newly stored files.
   *
   * @param listener - Callback, invoked after the file is on disk and in the table.
   */
  onStored(listener: FileStoredListener): void {
    this.listeners.push(listener);
  }

  /**
   * Checks whether a string is a valid sha256 hex digest.
   *
   * @param hash - Candidate hash.
   * @returns True for 64 lower-case hex chars.
   */
  static isHash(hash: string): boolean {
    return SHA256_REGEX.test(hash);
  }

  /**
   * Absolute path where a user's file with the given hash lives.
   *
   * @param userId - Owner.
   * @param hash - sha256 hex digest (must be validated by the caller).
   * @returns The absolute path.
   */
  pathOf(userId: string, hash: string): string {
    return join(this.dataDir, 'users', userId, 'files', hash.slice(0, 2), hash);
  }

  /**
   * Creates a unique path inside the temp directory (on the same file system as the store,
   * so the final rename is atomic).
   *
   * @param suffix - Optional name suffix.
   * @returns The path; the file does not exist yet.
   */
  tempPath(suffix = ''): string {
    return join(this.tmpDir, `${Date.now()}-${randomBytes(8).toString('hex')}${suffix}`);
  }

  /**
   * Loads file metadata if the file exists in the table and on disk.
   *
   * @param userId - Owner.
   * @param hash - sha256 hex digest.
   * @returns Metadata or `null`.
   */
  get(userId: string, hash: string): StoredFile | null {
    const row = this.db
      .prepare('SELECT hash, size, mime, name, created_at FROM files WHERE user_id = ? AND hash = ?')
      .get(userId, hash) as FileRow | undefined;
    if (!row || !existsSync(this.pathOf(userId, hash))) {
      return null;
    }
    return { hash: row.hash, size: row.size, mime: row.mime, name: row.name, createdAt: row.created_at };
  }

  /**
   * Returns the subset of hashes the server does not have for this user.
   *
   * @param userId - Owner.
   * @param hashes - Hashes to check.
   * @returns Missing hashes in input order, without duplicates.
   */
  missing(userId: string, hashes: string[]): string[] {
    const unique = [...new Set(hashes)];
    return unique.filter((hash) => this.get(userId, hash) === null);
  }

  /**
   * Streams an upload to disk while hashing it and stores it under its hash.
   *
   * @param userId - Owner.
   * @param expectedHash - Hash announced in the URL.
   * @param body - Request body stream.
   * @param meta - MIME type and original name.
   * @param maxBytes - Upload limit.
   * @returns Stored metadata and whether the file already existed.
   * @throws {ApiError} 413 `too_large` beyond the limit, 400 `hash_mismatch` if the content
   *   does not match `expectedHash`.
   */
  async putStream(
    userId: string,
    expectedHash: string,
    body: Readable,
    meta: { mime: string; name: string | null },
    maxBytes: number,
  ): Promise<{ file: StoredFile; existed: boolean }> {
    const temp = this.tempPath();
    const hash = createHash('sha256');
    let size = 0;
    const meter = new Transform({
      transform(chunk: Buffer, _encoding, callback) {
        size += chunk.length;
        if (size > maxBytes) {
          callback(new ApiError(413, 'too_large', `File exceeds the upload limit of ${Math.floor(maxBytes / 1048576)} MB`));
          return;
        }
        hash.update(chunk);
        callback(null, chunk);
      },
    });

    try {
      await pipeline(body, meter, createWriteStream(temp));
    } catch (error) {
      await unlink(temp).catch(() => undefined);
      throw error;
    }

    const actual = hash.digest('hex');
    if (actual !== expectedHash) {
      await unlink(temp).catch(() => undefined);
      throw new ApiError(400, 'hash_mismatch', `Content hash ${actual} does not match ${expectedHash}`);
    }
    return this.adoptTemp(userId, temp, actual, size, meta);
  }

  /**
   * Stores an in-memory buffer (used for server-generated files such as articles).
   *
   * @param userId - Owner.
   * @param data - File content.
   * @param meta - MIME type and name.
   * @returns Stored metadata.
   */
  async putBuffer(userId: string, data: Buffer, meta: { mime: string; name: string | null }): Promise<StoredFile> {
    const hash = createHash('sha256').update(data).digest('hex');
    const existing = this.get(userId, hash);
    if (existing) {
      return existing;
    }
    const temp = this.tempPath();
    await writeFile(temp, data);
    return (await this.adoptTemp(userId, temp, hash, data.length, meta)).file;
  }

  /**
   * Hashes a file that already lives in the temp directory and moves it into the store.
   *
   * @param userId - Owner.
   * @param tempFile - Path inside the temp directory; moved or deleted by this call.
   * @param meta - MIME type and name.
   * @returns Stored metadata.
   */
  async putTempFile(userId: string, tempFile: string, meta: { mime: string; name: string | null }): Promise<StoredFile> {
    const hash = createHash('sha256');
    let size = 0;
    for await (const chunk of createReadStream(tempFile)) {
      size += (chunk as Buffer).length;
      hash.update(chunk as Buffer);
    }
    return (await this.adoptTemp(userId, tempFile, hash.digest('hex'), size, meta)).file;
  }

  /**
   * Reads the first bytes of a stored file (for magic-number sniffing).
   *
   * @param userId - Owner.
   * @param hash - File hash.
   * @param length - Number of bytes.
   * @returns The bytes read (shorter for small files).
   */
  async head(userId: string, hash: string, length: number): Promise<Buffer> {
    const handle = await open(this.pathOf(userId, hash), 'r');
    try {
      const buffer = Buffer.alloc(length);
      const { bytesRead } = await handle.read(buffer, 0, length, 0);
      return buffer.subarray(0, bytesRead);
    } finally {
      await handle.close();
    }
  }

  /**
   * Total bytes and count of a user's files, as recorded in the table.
   *
   * @param userId - Owner.
   * @returns Count and total size.
   */
  usage(userId: string): { count: number; bytes: number } {
    const row = this.db.prepare('SELECT count(*) AS count, coalesce(sum(size), 0) AS bytes FROM files WHERE user_id = ?').get(userId) as {
      count: number;
      bytes: number;
    };
    return row;
  }

  /**
   * Deletes every blob of a user from disk. Blobs are stored per user, so no other account
   * can reference them; the `files` rows are removed by the database cascade.
   *
   * @param userId - Owner whose `users/<id>` directory is removed.
   * @throws {Error} If the id could escape the users directory.
   */
  async removeUser(userId: string): Promise<void> {
    if (!USER_ID_REGEX.test(userId)) {
      throw new Error(`Refusing to remove files of malformed user id ${userId}`);
    }
    await rm(this.userDir(userId), { recursive: true, force: true, maxRetries: 3 });
  }

  /**
   * Absolute path of a user's storage directory.
   *
   * @param userId - Owner.
   * @returns The directory path; it may not exist yet.
   */
  userDir(userId: string): string {
    return join(this.dataDir, 'users', userId);
  }

  /**
   * Lists files in the temp directory (used by tests to assert cleanup).
   *
   * @returns File names.
   */
  async listTemp(): Promise<string[]> {
    return readdir(this.tmpDir);
  }

  private async adoptTemp(
    userId: string,
    temp: string,
    hash: string,
    size: number,
    meta: { mime: string; name: string | null },
  ): Promise<{ file: StoredFile; existed: boolean }> {
    const target = this.pathOf(userId, hash);
    const onDisk = existsSync(target);
    if (onDisk) {
      await unlink(temp).catch(() => undefined);
    } else {
      await mkdir(dirname(target), { recursive: true });
      await rename(temp, target);
    }
    const existing = this.get(userId, hash);
    if (existing) {
      return { file: existing, existed: true };
    }
    const createdAt = Date.now();
    try {
      this.db
        .prepare(
          `INSERT INTO files (user_id, hash, size, mime, name, created_at) VALUES (?, ?, ?, ?, ?, ?)
           ON CONFLICT(user_id, hash) DO UPDATE SET size = excluded.size`,
        )
        .run(userId, hash, size, meta.mime, meta.name, createdAt);
    } catch (error) {
      // The user was deleted while a background job produced this file; do not leave
      // an orphan blob behind.
      if (!onDisk) {
        await unlink(target).catch(() => undefined);
      }
      throw error;
    }
    const file: StoredFile = { hash, size, mime: meta.mime, name: meta.name, createdAt };
    for (const listener of this.listeners) {
      listener(userId, file);
    }
    return { file, existed: false };
  }

  /**
   * Returns size information straight from disk.
   *
   * @param userId - Owner.
   * @param hash - File hash.
   * @returns Byte size of the stored file.
   */
  async diskSize(userId: string, hash: string): Promise<number> {
    return (await stat(this.pathOf(userId, hash))).size;
  }
}

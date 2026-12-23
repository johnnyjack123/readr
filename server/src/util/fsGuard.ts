import * as fs from 'node:fs';
import * as fsp from 'node:fs/promises';
import { basename, dirname, isAbsolute, join, relative, resolve, sep } from 'node:path';

/**
 * The one gate for every change the server makes on disk.
 *
 * Writing, creating, renaming, linking, copying onto and deleting are only allowed inside
 * the server's own folders (its data directory, registered at start). Anything else — a bug
 * that builds a wrong path, an id that climbs out with `..`, a symbolic link pointing
 * elsewhere — fails with {@link FsGuardError} before it touches the disk.
 *
 * Reading stays unrestricted: it changes nothing. The rest of the code imports the mutating
 * functions from here, never from `node:fs` directly; `test/fsGuard.test.ts` checks that.
 */

const roots = new Set<string>();

/** Thrown when code tries to change something outside the server's own folders. */
export class FsGuardError extends Error {
  /**
   * @param path - The refused path.
   * @param action - What was attempted, for the log.
   */
  constructor(
    readonly path: string,
    readonly action: string,
  ) {
    super(`Refused to ${action} outside readr's own folders: ${path}`);
    this.name = 'FsGuardError';
  }
}

/**
 * Creates `dir` (with its parents) and lets the server change files below it.
 *
 * @param dir - A folder that belongs to the server, e.g. `DATA_DIR`.
 */
export function createRoot(dir: string): void {
  fs.mkdirSync(dir, { recursive: true });
  allowRoot(dir);
}

/**
 * Lets the server change files below an existing folder.
 *
 * @param dir - A folder that belongs to the server.
 */
export function allowRoot(dir: string): void {
  roots.add(canonical(dir));
}

/**
 * The absolute path with every symbolic link in its existing part resolved, so a link
 * inside a root that points elsewhere is judged by where it leads.
 *
 * @param path - Any path.
 * @returns The canonical path.
 */
function canonical(path: string): string {
  let at = resolve(path);
  const rest: string[] = [];
  for (;;) {
    try {
      return join(fs.realpathSync.native(at), ...rest.reverse());
    } catch {
      const parent = dirname(at);
      if (parent === at) {
        return resolve(path);
      }
      rest.push(basename(at));
      at = parent;
    }
  }
}

/**
 * Checks that `path` lies strictly inside a registered root (the root itself is never
 * changed through here).
 *
 * @param path - The path about to be changed.
 * @param action - What is about to happen, for the error.
 * @returns `path`, unchanged.
 * @throws {FsGuardError} If the path is outside every root.
 */
export function guard(path: string, action = 'change'): string {
  const target = canonical(path);
  for (const root of roots) {
    const rel = relative(root, target);
    if (rel !== '' && rel !== '..' && !rel.startsWith(`..${sep}`) && !isAbsolute(rel)) {
      return path;
    }
  }
  throw new FsGuardError(path, action);
}

/**
 * Guarded `fs.promises.rm`.
 *
 * @param path - File or folder to remove.
 * @param options - Passed on.
 */
export async function rm(path: string, options?: fs.RmOptions): Promise<void> {
  await fsp.rm(guard(path, 'delete'), options);
}

/**
 * Guarded `fs.promises.unlink`.
 *
 * @param path - File to remove.
 */
export async function unlink(path: string): Promise<void> {
  await fsp.unlink(guard(path, 'delete'));
}

/**
 * Guarded `fs.promises.mkdir`.
 *
 * @param path - Folder to create.
 * @param options - Passed on.
 * @returns The first folder created, as Node reports it.
 */
export async function mkdir(path: string, options?: fs.MakeDirectoryOptions): Promise<string | undefined> {
  return fsp.mkdir(guard(path, 'create'), options);
}

/**
 * Guarded `fs.promises.rename`: both ends must be inside.
 *
 * @param from - Current path.
 * @param to - New path.
 */
export async function rename(from: string, to: string): Promise<void> {
  await fsp.rename(guard(from, 'move'), guard(to, 'move'));
}

/**
 * Guarded `fs.promises.writeFile`.
 *
 * @param path - File to write.
 * @param data - Content.
 * @param options - Passed on.
 */
export async function writeFile(
  path: string,
  data: string | NodeJS.ArrayBufferView,
  options?: fs.WriteFileOptions,
): Promise<void> {
  await fsp.writeFile(guard(path, 'write'), data, options);
}

/**
 * Guarded `fs.promises.copyFile`: only the target is checked, the source is read.
 *
 * @param from - File to copy.
 * @param to - Target.
 */
export async function copyFile(from: string, to: string): Promise<void> {
  await fsp.copyFile(from, guard(to, 'write'));
}

/**
 * Guarded `fs.promises.link`: only the new link is checked.
 *
 * @param existing - File to link to.
 * @param newPath - Path of the new link.
 */
export async function link(existing: string, newPath: string): Promise<void> {
  await fsp.link(existing, guard(newPath, 'write'));
}

/**
 * Guarded `fs.createWriteStream`.
 *
 * @param path - File to write.
 * @returns The stream.
 */
export function createWriteStream(path: string): fs.WriteStream {
  return fs.createWriteStream(guard(path, 'write'));
}

/**
 * Guarded `fs.writeFileSync`.
 *
 * @param path - File to write.
 * @param data - Content.
 * @param options - Passed on.
 */
export function writeFileSync(path: string, data: string | NodeJS.ArrayBufferView, options?: fs.WriteFileOptions): void {
  fs.writeFileSync(guard(path, 'write'), data, options);
}

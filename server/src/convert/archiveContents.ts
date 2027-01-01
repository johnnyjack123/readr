/** What an archive says it holds, before anything is extracted. */
export interface ArchiveContents {
  /** Files and folders. */
  entries: number;
  /** Uncompressed size of all files together. */
  bytes: number;
}

/**
 * Reads `lsar -j` output (unar's lister).
 *
 * @param json - The JSON lsar printed.
 * @returns Entry count and total size.
 * @throws {Error} If the listing is unreadable or a file does not state its size.
 */
export function fromLsar(json: string): ArchiveContents {
  let contents: unknown;
  try {
    contents = (JSON.parse(json) as { lsarContents?: unknown }).lsarContents;
  } catch {
    throw new Error('The archive could not be listed');
  }
  if (!Array.isArray(contents)) {
    throw new Error('The archive could not be listed');
  }
  let bytes = 0;
  for (const entry of contents as Record<string, unknown>[]) {
    if (entry.XADIsDirectory === 1 || entry.XADIsDirectory === true) {
      continue;
    }
    bytes += declaredSize(entry.XADFileSize);
  }
  return { entries: contents.length, bytes };
}

/**
 * Reads `7z l -slt` output.
 *
 * @param listing - The text 7z printed.
 * @returns Entry count and total size.
 * @throws {Error} If the listing is unreadable or a file does not state its size.
 */
export function fromSevenZip(listing: string): ArchiveContents {
  // Archive properties come first; the entries follow the dashed line.
  const start = /^-{10,}\r?$/m.exec(listing)?.index;
  if (start === undefined) {
    throw new Error('The archive could not be listed');
  }
  let entries = 0;
  let bytes = 0;
  for (const block of listing.slice(start).split(/\r?\n\r?\n/)) {
    const fields = new Map<string, string>();
    for (const line of block.split(/\r?\n/)) {
      const at = line.indexOf(' = ');
      if (at > 0) {
        fields.set(line.slice(0, at), line.slice(at + 3));
      }
    }
    if (!fields.has('Path')) {
      continue;
    }
    entries++;
    if (fields.get('Folder') !== '+' && !fields.get('Attributes')?.startsWith('D')) {
      bytes += declaredSize(fields.has('Size') && fields.get('Size') !== '' ? Number(fields.get('Size')) : undefined);
    }
  }
  return { entries, bytes };
}

// Extraction would have no bound without it, so an archive that leaves it out is refused.
function declaredSize(value: unknown): number {
  if (typeof value !== 'number' || !Number.isSafeInteger(value) || value < 0) {
    throw new Error('The archive does not say how large its files are');
  }
  return value;
}

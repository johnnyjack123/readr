/** An inclusive byte range within a file. */
export interface ByteRange {
  /** First byte offset. */
  start: number;
  /** Last byte offset (inclusive). */
  end: number;
}

/**
 * Parses a single-range `Range` header (RFC 9110 §14.2).
 *
 * Multiple ranges and malformed headers yield `null`, which tells the caller to ignore
 * the header and send the whole file — explicitly allowed by the RFC and far simpler
 * than multipart responses no client of ours needs.
 *
 * @param header - Raw `Range` header value.
 * @param size - Total file size in bytes.
 * @returns The range, `'unsatisfiable'` (→ 416), or `null` (→ ignore).
 */
export function parseRange(header: string | undefined, size: number): ByteRange | 'unsatisfiable' | null {
  if (!header) {
    return null;
  }
  const match = /^bytes=(\d*)-(\d*)$/.exec(header.trim());
  if (!match) {
    return null;
  }
  const [, startRaw = '', endRaw = ''] = match;
  if (startRaw === '' && endRaw === '') {
    return null;
  }
  if (startRaw === '') {
    const suffix = Number(endRaw);
    if (suffix === 0 || size === 0) {
      return 'unsatisfiable';
    }
    return { start: Math.max(0, size - suffix), end: size - 1 };
  }
  const start = Number(startRaw);
  const end = endRaw === '' ? size - 1 : Math.min(Number(endRaw), size - 1);
  if (start >= size) {
    return 'unsatisfiable';
  }
  if (end < start) {
    return null;
  }
  return { start, end };
}

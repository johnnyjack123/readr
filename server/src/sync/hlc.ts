/** Node id the server uses for clocks it creates itself (SYNC.md §2). */
export const SERVER_NODE = '00server';

/** Largest counter value that still fits the 5-digit counter field. */
const MAX_COUNTER = 99_999;

/** Largest millisecond value that fits the 15-digit field. */
const MAX_MS = 999_999_999_999_999;

/**
 * How far a clock may run ahead of the wall clock. One account must not be able to move
 * the server's clock (shared by every account) into the future, or every field the server
 * writes afterwards would beat real edits.
 */
export const MAX_AHEAD_MS = 24 * 60 * 60 * 1000;

/**
 * Pattern of a valid clock string: `<15 digit ms>:<5 digit counter>:<8 char node>`.
 *
 * The node part allows `[0-9a-z]` instead of strict hex because the server's own node id
 * is `00server`.
 */
export const HLC_PATTERN = '^[0-9]{15}:[0-9]{5}:[0-9a-z]{8}$';

const HLC_REGEX = new RegExp(HLC_PATTERN);

/** A decoded hybrid logical clock timestamp. */
export interface HlcTimestamp {
  /** Unix epoch milliseconds. */
  ms: number;
  /** Logical counter for events within the same millisecond. */
  counter: number;
  /** Node id of the device that produced the timestamp. */
  node: string;
}

/**
 * Encodes a timestamp into its fixed-width, lexicographically sortable string form.
 *
 * @param ts - Timestamp to encode.
 * @returns The clock string, e.g. `001766236800000:00000:00server`.
 */
export function formatHlc(ts: HlcTimestamp): string {
  return `${String(ts.ms).padStart(15, '0')}:${String(ts.counter).padStart(5, '0')}:${ts.node}`;
}

/**
 * Decodes a clock string.
 *
 * @param value - Clock string.
 * @returns The decoded timestamp, or `null` if the string is not a valid clock.
 */
export function parseHlc(value: string): HlcTimestamp | null {
  if (!HLC_REGEX.test(value)) {
    return null;
  }
  const [ms, counter, node] = value.split(':') as [string, string, string];
  return { ms: Number(ms), counter: Number(counter), node };
}

/**
 * Checks whether a value is a syntactically valid clock string.
 *
 * @param value - Any value.
 * @returns True for strings matching {@link HLC_PATTERN}.
 */
export function isHlc(value: unknown): value is string {
  return typeof value === 'string' && HLC_REGEX.test(value);
}

/**
 * Returns the node id embedded in a clock string.
 *
 * @param clock - A valid clock string.
 * @returns The 8-character node id, or an empty string for malformed input.
 */
export function nodeOf(clock: string): string {
  return parseHlc(clock)?.node ?? '';
}

/**
 * Hybrid logical clock as specified in SYNC.md §2.
 *
 * Clocks are compared as plain strings, so all instances must use the same fixed-width
 * encoding produced by {@link formatHlc}.
 */
export class HybridLogicalClock {
  private lastTs: HlcTimestamp;
  private readonly node: string;
  private readonly wallClock: () => number;

  /**
   * @param node - This node's id (8 chars).
   * @param wallClock - Source of physical time in ms; injectable for tests.
   * @param last - Last issued clock string, so a restarted server never goes backwards.
   */
  constructor(node: string, wallClock: () => number = Date.now, last?: string | null) {
    this.node = node;
    this.wallClock = wallClock;
    const restored = last ? parseHlc(last) : null;
    this.lastTs = restored ? { ms: restored.ms, counter: restored.counter, node } : { ms: 0, counter: 0, node };
  }

  /** The most recently issued or observed timestamp, encoded. */
  get last(): string {
    return formatHlc(this.lastTs);
  }

  /**
   * Issues a new timestamp for a local event.
   *
   * @returns A clock string strictly greater than every clock this instance has issued or
   *   received.
   */
  now(): string {
    const wall = this.wallClock();
    const ms = Math.max(wall, this.lastTs.ms);
    const counter = ms === this.lastTs.ms ? this.lastTs.counter + 1 : 0;
    this.lastTs = this.normalise(ms, counter);
    return formatHlc(this.lastTs);
  }

  /**
   * Advances the clock past a timestamp received from another node, but never more than
   * {@link MAX_AHEAD_MS} past the wall clock.
   *
   * Malformed remote clocks are ignored; callers validate input separately.
   *
   * @param remote - The remote clock string.
   * @returns The new local clock string.
   */
  receive(remote: string): string {
    const r = parseHlc(remote);
    if (!r) {
      return this.last;
    }
    const wall = this.wallClock();
    const last = this.lastTs;
    // A clock cut back to the limit brings no counter of its own.
    const seen = r.ms > wall + MAX_AHEAD_MS ? { ms: wall + MAX_AHEAD_MS, counter: 0 } : r;
    const ms = Math.max(wall, last.ms, seen.ms);
    let counter: number;
    if (ms === last.ms && ms === seen.ms) {
      counter = Math.max(last.counter, seen.counter) + 1;
    } else if (ms === last.ms) {
      counter = last.counter + 1;
    } else if (ms === seen.ms) {
      counter = seen.counter + 1;
    } else {
      counter = 0;
    }
    this.lastTs = this.normalise(ms, counter);
    return formatHlc(this.lastTs);
  }

  // Counter overflow carries into the next millisecond (SYNC.md §2), which keeps the fixed
  // width and the ordering intact; it only happens after 100k events in 1 ms.
  private normalise(ms: number, counter: number): HlcTimestamp {
    if (counter > MAX_COUNTER) {
      return { ms: Math.min(ms + 1, MAX_MS), counter: 0, node: this.node };
    }
    return { ms: Math.min(ms, MAX_MS), counter, node: this.node };
  }
}

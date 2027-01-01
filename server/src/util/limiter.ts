/**
 * Caps how many async tasks run at once; protects small hosts (Raspberry Pi) from
 * running several jsdom or Calibre instances in parallel.
 */
export class Limiter {
  private active = 0;
  private readonly waiting: (() => void)[] = [];

  /**
   * @param max - Maximum number of concurrently running tasks (at least 1).
   */
  constructor(private readonly max: number) {}

  /** Tasks waiting for a slot. */
  get queued(): number {
    return this.waiting.length;
  }

  /**
   * Runs `task` as soon as a slot is free.
   *
   * @param task - Async work.
   * @returns The task's result.
   */
  async run<T>(task: () => Promise<T>): Promise<T> {
    if (this.active >= this.max) {
      await new Promise<void>((resolve) => this.waiting.push(resolve));
    }
    this.active++;
    try {
      return await task();
    } finally {
      this.active--;
      this.waiting.shift()?.();
    }
  }
}

/**
 * Maps items with bounded parallelism, preserving input order in the result.
 *
 * @param items - Inputs.
 * @param concurrency - Maximum parallel calls.
 * @param fn - Async mapper.
 * @returns Results in input order.
 */
export async function mapLimit<T, R>(items: readonly T[], concurrency: number, fn: (item: T, index: number) => Promise<R>): Promise<R[]> {
  const results = new Array<R>(items.length);
  let next = 0;
  const workers = Array.from({ length: Math.min(concurrency, items.length) }, async () => {
    while (next < items.length) {
      const index = next++;
      results[index] = await fn(items[index] as T, index);
    }
  });
  await Promise.all(workers);
  return results;
}

const collator = new Intl.Collator('en', { numeric: true, sensitivity: 'base' });

/**
 * Compares strings in "natural" order, so `page2` sorts before `page10`.
 *
 * @param a - First string.
 * @param b - Second string.
 * @returns Negative, zero or positive like `Array.prototype.sort` expects.
 */
export function naturalCompare(a: string, b: string): number {
  return collator.compare(a, b);
}

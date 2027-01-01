/** Wrong passwords one account takes within {@link WINDOW_MS}. */
export const MAX_LOGIN_FAILURES = 10;

/** How long failures count, from the first one. */
const WINDOW_MS = 15 * 60 * 1000;

/** Accounts tracked at once; the oldest entry goes first. */
const MAX_TRACKED = 10_000;

/**
 * Slows down password guessing against one account from many addresses, which the per-IP
 * rate limit cannot see: after {@link MAX_LOGIN_FAILURES} wrong passwords within 15
 * minutes of the first, the account takes no login attempts until those 15 minutes are up.
 *
 * Unknown usernames are counted like real ones, so the lock does not tell which exist.
 * Counts live in memory and reset on restart, like the per-IP limit.
 */
export class LoginThrottle {
  private readonly failures = new Map<string, { since: number; count: number }>();

  /**
   * @param now - Source of time in ms; injectable for tests.
   */
  constructor(private readonly now: () => number = Date.now) {}

  /**
   * How long `username` has to wait before the next attempt.
   *
   * @param username - The name as entered.
   * @returns Milliseconds to wait, 0 if an attempt is allowed.
   */
  retryAfter(username: string): number {
    const key = keyOf(username);
    const entry = this.failures.get(key);
    if (!entry) {
      return 0;
    }
    const left = entry.since + WINDOW_MS - this.now();
    if (left <= 0) {
      this.failures.delete(key);
      return 0;
    }
    return entry.count >= MAX_LOGIN_FAILURES ? left : 0;
  }

  /**
   * Counts a wrong password.
   *
   * @param username - The name as entered.
   */
  failed(username: string): void {
    const key = keyOf(username);
    const now = this.now();
    const entry = this.failures.get(key);
    if (entry && entry.since + WINDOW_MS > now) {
      entry.count++;
      return;
    }
    this.failures.delete(key);
    this.failures.set(key, { since: now, count: 1 });
    if (this.failures.size > MAX_TRACKED) {
      const oldest = this.failures.keys().next().value;
      if (oldest !== undefined) {
        this.failures.delete(oldest);
      }
    }
  }

  /**
   * Forgets the failures of an account after a correct password.
   *
   * @param username - The name as entered.
   */
  succeeded(username: string): void {
    this.failures.delete(keyOf(username));
  }
}

// Usernames compare case-insensitively (COLLATE NOCASE), so "Alice" and "alice" share a count.
function keyOf(username: string): string {
  return username.toLowerCase();
}

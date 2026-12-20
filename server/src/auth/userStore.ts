import { randomUUID } from 'node:crypto';
import { DEFAULT_SESSION_TTL_DAYS } from '../config.js';
import { type Db, transaction } from '../db/database.js';

/** Public user representation (SYNC.md §7 Auth). */
export interface User {
  /** User id (UUID). */
  id: string;
  /** Login name, 3–32 chars `[a-zA-Z0-9._-]`. */
  username: string;
  /** Name shown in the UI. */
  displayName: string;
  /** True for the first registered user and for users an admin promoted. */
  isAdmin: boolean;
  /** Creation time in epoch ms. */
  createdAt: number;
}

/** A device login. */
export interface Session {
  /** Session id (UUID), embedded in the token. */
  id: string;
  /** Owner. */
  userId: string;
  /** Human readable device name chosen at login. */
  deviceName: string;
  /** Login time in epoch ms. */
  createdAt: number;
  /** Last authenticated request in epoch ms (updated at most once a minute). */
  lastSeenAt: number;
  /** Revocation time, `null` while active. */
  revokedAt: number | null;
}

interface UserRow {
  id: string;
  username: string;
  display_name: string;
  password_hash: string;
  is_admin: number;
  created_at: number;
}

interface SessionRow {
  id: string;
  user_id: string;
  device_name: string;
  created_at: number;
  last_seen_at: number;
  revoked_at: number | null;
}

/** Changes an administrator can make to an account. */
export interface UserChanges {
  /** New display name. */
  displayName?: string;
  /** Grant or remove admin rights. */
  isAdmin?: boolean;
  /** New password hash; signs out every device of the user. */
  passwordHash?: string;
}

/** Minimum interval between `lastSeenAt` writes, to avoid a write per request. */
const LAST_SEEN_THROTTLE_MS = 60_000;

const DAY_MS = 24 * 60 * 60 * 1000;

/**
 * Persistence for users and device sessions.
 *
 * A session counts as active while it is not revoked and was used within the session TTL
 * (sliding expiry); expired sessions are revoked when they next authenticate.
 */
export class UserStore {
  private readonly sessionTtlMs: number;

  /**
   * @param db - Database handle.
   * @param sessionTtlDays - Days of inactivity after which a session expires.
   */
  constructor(
    private readonly db: Db,
    sessionTtlDays: number = DEFAULT_SESSION_TTL_DAYS,
  ) {
    this.sessionTtlMs = sessionTtlDays * DAY_MS;
  }

  /**
   * Counts registered users.
   *
   * @returns Number of users.
   */
  count(): number {
    const row = this.db.prepare('SELECT count(*) AS n FROM users').get() as { n: number };
    return row.n;
  }

  /**
   * Creates a user if registration is allowed at this moment.
   *
   * The open/closed check and the insert share one transaction so two simultaneous
   * "first user" registrations cannot both become admin.
   *
   * @param input - Username, display name and an already computed password hash.
   * @param allowRegistration - Whether registration is open beyond the first user.
   * @returns The created user, or `'closed'` / `'taken'` on failure.
   */
  create(
    input: { username: string; displayName: string; passwordHash: string },
    allowRegistration: boolean,
  ): User | 'closed' | 'taken' {
    return transaction(this.db, () => {
      const first = this.count() === 0;
      if (!first && !allowRegistration) {
        return 'closed';
      }
      return this.insert({ ...input, isAdmin: first });
    });
  }

  /**
   * Creates a user on behalf of an administrator, regardless of the registration setting.
   * While no admin exists (e.g. the CLI creates the very first account), the new user
   * becomes admin, like the first self-registered user.
   *
   * @param input - Username, display name, password hash and admin flag.
   * @returns The created user, or `'taken'` if the username exists (case-insensitive).
   */
  createByAdmin(input: { username: string; displayName: string; passwordHash: string; isAdmin: boolean }): User | 'taken' {
    return transaction(this.db, () => this.insert({ ...input, isAdmin: input.isAdmin || this.countAdmins() === 0 }));
  }

  private insert(input: { username: string; displayName: string; passwordHash: string; isAdmin: boolean }): User | 'taken' {
    if (this.findByUsername(input.username)) {
      return 'taken';
    }
    const row: UserRow = {
      id: randomUUID(),
      username: input.username,
      display_name: input.displayName,
      password_hash: input.passwordHash,
      is_admin: input.isAdmin ? 1 : 0,
      created_at: Date.now(),
    };
    this.db
      .prepare(
        'INSERT INTO users (id, username, display_name, password_hash, is_admin, created_at) VALUES (?, ?, ?, ?, ?, ?)',
      )
      .run(row.id, row.username, row.display_name, row.password_hash, row.is_admin, row.created_at);
    return toUser(row);
  }

  /**
   * Looks up a user by login name (case-insensitive).
   *
   * @param username - Login name.
   * @returns User and password hash, or `null`.
   */
  findByUsername(username: string): { user: User; passwordHash: string } | null {
    const row = this.db.prepare('SELECT * FROM users WHERE username = ?').get(username) as UserRow | undefined;
    return row ? { user: toUser(row), passwordHash: row.password_hash } : null;
  }

  /**
   * Looks up a user by id.
   *
   * @param id - User id.
   * @returns The user or `null`.
   */
  findById(id: string): User | null {
    const row = this.db.prepare('SELECT * FROM users WHERE id = ?').get(id) as UserRow | undefined;
    return row ? toUser(row) : null;
  }

  /**
   * Lists all users, sorted by username (case-insensitive).
   *
   * @returns All users.
   */
  list(): User[] {
    const rows = this.db.prepare('SELECT * FROM users ORDER BY username').all() as unknown as UserRow[];
    return rows.map(toUser);
  }

  /**
   * Reads a user's password hash.
   *
   * @param id - User id.
   * @returns The stored hash, or `null` if the user does not exist.
   */
  passwordHashOf(id: string): string | null {
    const row = this.db.prepare('SELECT password_hash FROM users WHERE id = ?').get(id) as { password_hash: string } | undefined;
    return row?.password_hash ?? null;
  }

  /**
   * Counts users with admin rights.
   *
   * @returns Number of admins.
   */
  countAdmins(): number {
    const row = this.db.prepare('SELECT count(*) AS n FROM users WHERE is_admin = 1').get() as { n: number };
    return row.n;
  }

  /**
   * Replaces a user's password and, in the same transaction, signs out all of their
   * devices except `keepSessionId`.
   *
   * @param userId - User whose password changes.
   * @param passwordHash - New hash from `hashPassword`.
   * @param keepSessionId - Session that stays signed in (the one that made the change), or
   *   `null` to sign out every device.
   */
  setPassword(userId: string, passwordHash: string, keepSessionId: string | null): void {
    transaction(this.db, () => {
      this.db.prepare('UPDATE users SET password_hash = ? WHERE id = ?').run(passwordHash, userId);
      this.revokeAllSessions(userId, keepSessionId);
    });
  }

  /**
   * Applies administrator changes to an account.
   *
   * The last-admin check and the update share one transaction, so two concurrent demotions
   * cannot leave the server without an admin.
   *
   * @param id - User id.
   * @param changes - Fields to change; omitted fields stay as they are.
   * @returns The updated user, `'not_found'`, or `'last_admin'` if the change would remove
   *   the only remaining admin.
   */
  update(id: string, changes: UserChanges): User | 'not_found' | 'last_admin' {
    return transaction(this.db, () => {
      const user = this.findById(id);
      if (!user) {
        return 'not_found';
      }
      if (changes.isAdmin === false && user.isAdmin && this.countAdmins() <= 1) {
        return 'last_admin';
      }
      if (changes.displayName !== undefined) {
        this.db.prepare('UPDATE users SET display_name = ? WHERE id = ?').run(changes.displayName, id);
      }
      if (changes.isAdmin !== undefined) {
        this.db.prepare('UPDATE users SET is_admin = ? WHERE id = ?').run(changes.isAdmin ? 1 : 0, id);
      }
      if (changes.passwordHash !== undefined) {
        this.setPassword(id, changes.passwordHash, null);
      }
      return this.findById(id) as User;
    });
  }

  /**
   * Deletes a user row; sessions, records, file rows, conversions and OCR jobs follow via
   * `ON DELETE CASCADE`. Search index rows and blobs on disk are the caller's job.
   *
   * @param id - User id.
   * @returns The deleted user, `'not_found'`, or `'last_admin'` if it is the only admin.
   */
  delete(id: string): User | 'not_found' | 'last_admin' {
    return transaction(this.db, () => {
      const user = this.findById(id);
      if (!user) {
        return 'not_found';
      }
      if (user.isAdmin && this.countAdmins() <= 1) {
        return 'last_admin';
      }
      this.db.prepare('DELETE FROM users WHERE id = ?').run(id);
      return user;
    });
  }

  /**
   * Opens a new device session.
   *
   * @param userId - Owner.
   * @param deviceName - Name shown in the session list.
   * @returns The new session.
   */
  createSession(userId: string, deviceName: string): Session {
    const now = Date.now();
    const session: Session = { id: randomUUID(), userId, deviceName, createdAt: now, lastSeenAt: now, revokedAt: null };
    this.db
      .prepare('INSERT INTO sessions (id, user_id, device_name, created_at, last_seen_at) VALUES (?, ?, ?, ?, ?)')
      .run(session.id, userId, deviceName, now, now);
    return session;
  }

  /**
   * Loads a session by id.
   *
   * @param id - Session id.
   * @returns The session or `null`.
   */
  findSession(id: string): Session | null {
    const row = this.db.prepare('SELECT * FROM sessions WHERE id = ?').get(id) as SessionRow | undefined;
    return row ? toSession(row) : null;
  }

  /**
   * Checks whether a session has been idle for longer than the session TTL.
   *
   * @param session - The session to check.
   * @returns True if the session must no longer be accepted.
   */
  isExpired(session: Session): boolean {
    return session.lastSeenAt < this.activeSince();
  }

  /**
   * Oldest `lastSeenAt` that still counts as active.
   *
   * @returns Epoch ms.
   */
  activeSince(): number {
    return Date.now() - this.sessionTtlMs;
  }

  /**
   * Records activity on a session, throttled to one write per minute.
   *
   * @param session - The session that just authenticated.
   */
  touchSession(session: Session): void {
    const now = Date.now();
    if (now - session.lastSeenAt >= LAST_SEEN_THROTTLE_MS) {
      this.db.prepare('UPDATE sessions SET last_seen_at = ? WHERE id = ?').run(now, session.id);
    }
  }

  /**
   * Lists a user's active sessions (not revoked, not expired), most recently used first.
   *
   * @param userId - Owner.
   * @returns Active sessions.
   */
  listSessions(userId: string): Session[] {
    const rows = this.db
      .prepare('SELECT * FROM sessions WHERE user_id = ? AND revoked_at IS NULL AND last_seen_at >= ? ORDER BY last_seen_at DESC')
      .all(userId, this.activeSince()) as unknown as SessionRow[];
    return rows.map(toSession);
  }

  /**
   * Revokes all of a user's active sessions, optionally except one.
   *
   * @param userId - Owner.
   * @param exceptSessionId - Session to keep, or `null` to revoke all.
   * @returns Number of sessions revoked.
   */
  revokeAllSessions(userId: string, exceptSessionId: string | null): number {
    const result = this.db
      .prepare('UPDATE sessions SET revoked_at = ? WHERE user_id = ? AND revoked_at IS NULL AND id IS NOT ?')
      .run(Date.now(), userId, exceptSessionId);
    return Number(result.changes);
  }

  /**
   * Revokes one of the user's sessions; its token is rejected from then on.
   *
   * @param userId - Owner (sessions of other users are never touched).
   * @param sessionId - Session to revoke.
   * @returns True if an active session was revoked.
   */
  revokeSession(userId: string, sessionId: string): boolean {
    const result = this.db
      .prepare('UPDATE sessions SET revoked_at = ? WHERE id = ? AND user_id = ? AND revoked_at IS NULL')
      .run(Date.now(), sessionId, userId);
    return Number(result.changes) > 0;
  }
}

function toUser(row: UserRow): User {
  return {
    id: row.id,
    username: row.username,
    displayName: row.display_name,
    isAdmin: row.is_admin === 1,
    createdAt: row.created_at,
  };
}

function toSession(row: SessionRow): Session {
  return {
    id: row.id,
    userId: row.user_id,
    deviceName: row.device_name,
    createdAt: row.created_at,
    lastSeenAt: row.last_seen_at,
    revokedAt: row.revoked_at,
  };
}

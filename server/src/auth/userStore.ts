import { randomUUID } from 'node:crypto';
import { type Db, transaction } from '../db/database.js';

/** Public user representation (SYNC.md §7 Auth). */
export interface User {
  /** User id (UUID). */
  id: string;
  /** Login name, 3–32 chars `[a-zA-Z0-9._-]`. */
  username: string;
  /** Name shown in the UI. */
  displayName: string;
  /** True for the first registered user. */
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

/** Minimum interval between `lastSeenAt` writes, to avoid a write per request. */
const LAST_SEEN_THROTTLE_MS = 60_000;

/**
 * Persistence for users and device sessions.
 */
export class UserStore {
  /**
   * @param db - Database handle.
   */
  constructor(private readonly db: Db) {}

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
      if (this.findByUsername(input.username)) {
        return 'taken';
      }
      const row: UserRow = {
        id: randomUUID(),
        username: input.username,
        display_name: input.displayName,
        password_hash: input.passwordHash,
        is_admin: first ? 1 : 0,
        created_at: Date.now(),
      };
      this.db
        .prepare(
          'INSERT INTO users (id, username, display_name, password_hash, is_admin, created_at) VALUES (?, ?, ?, ?, ?, ?)',
        )
        .run(row.id, row.username, row.display_name, row.password_hash, row.is_admin, row.created_at);
      return toUser(row);
    });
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
   * Lists a user's active sessions, most recently used first.
   *
   * @param userId - Owner.
   * @returns Active sessions.
   */
  listSessions(userId: string): Session[] {
    const rows = this.db
      .prepare('SELECT * FROM sessions WHERE user_id = ? AND revoked_at IS NULL ORDER BY last_seen_at DESC')
      .all(userId) as unknown as SessionRow[];
    return rows.map(toSession);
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

import { type Db, transaction } from '../db/database.js';
import type { FileStore } from '../files/fileStore.js';
import { ApiError } from '../http/errors.js';
import { displayNameProblem, passwordProblem, usernameProblem } from './accountRules.js';
import { hashPassword } from './passwords.js';
import type { User, UserStore } from './userStore.js';

/** A user as shown in the admin user list. */
export interface UserSummary extends User {
  /** Most recent activity across the user's active sessions, `null` without any. */
  lastSeenAt: number | null;
  /** Number of active (not revoked, not expired) sessions. */
  sessionCount: number;
  /** Total size of the user's stored files in bytes. */
  storageBytes: number;
}

/** Input for creating an account as administrator. */
export interface NewUserInput {
  /** Login name. */
  username: string;
  /** Plain-text password. */
  password: string;
  /** Display name; defaults to the username. */
  displayName?: string;
  /** Grant admin rights; defaults to false. */
  isAdmin?: boolean;
}

/** Input for changing an account as administrator; omitted fields stay unchanged. */
export interface UserUpdateInput {
  /** New display name; blank resets it to the username. */
  displayName?: string;
  /** Grant or remove admin rights. */
  isAdmin?: boolean;
  /** New plain-text password; signs out every device of the user. */
  password?: string;
}

interface StatsRow {
  id: string;
  last_seen_at: number | null;
  session_count: number;
  storage_bytes: number;
}

/**
 * Account management shared by the admin API and the admin CLI, so both enforce the
 * same rules (password policy, last admin, no self-deletion).
 */
export class UserAdmin {
  /**
   * @param db - Database handle.
   * @param users - User and session store.
   * @param files - File storage, used to delete a removed user's blobs.
   */
  constructor(
    private readonly db: Db,
    private readonly users: UserStore,
    private readonly files: FileStore,
  ) {}

  /**
   * Lists all users with activity and storage statistics, sorted by username.
   *
   * @returns One summary per user.
   */
  list(): UserSummary[] {
    const rows = this.db
      .prepare(
        `SELECT u.id AS id,
           (SELECT max(s.last_seen_at) FROM sessions s
             WHERE s.user_id = u.id AND s.revoked_at IS NULL AND s.last_seen_at >= ?) AS last_seen_at,
           (SELECT count(*) FROM sessions s
             WHERE s.user_id = u.id AND s.revoked_at IS NULL AND s.last_seen_at >= ?) AS session_count,
           (SELECT coalesce(sum(f.size), 0) FROM files f WHERE f.user_id = u.id) AS storage_bytes
         FROM users u`,
      )
      .all(this.users.activeSince(), this.users.activeSince()) as unknown as StatsRow[];
    const stats = new Map(rows.map((row) => [row.id, row]));
    return this.users.list().map((user) => {
      const row = stats.get(user.id);
      return {
        ...user,
        lastSeenAt: row?.last_seen_at ?? null,
        sessionCount: row?.session_count ?? 0,
        storageBytes: row?.storage_bytes ?? 0,
      };
    });
  }

  /**
   * Looks up a user by login name (case-insensitive).
   *
   * @param username - Login name.
   * @returns The user.
   * @throws {ApiError} 404 `not_found` if no such user exists.
   */
  getByUsername(username: string): User {
    const found = this.users.findByUsername(username);
    if (!found) {
      throw new ApiError(404, 'not_found', `No user named "${username}"`);
    }
    return found.user;
  }

  /**
   * Creates an account, independent of `ALLOW_REGISTRATION`.
   *
   * @param input - Username, password and optional display name and admin flag.
   * @returns The created user.
   * @throws {ApiError} 400 `invalid_request` if a field breaks the registration rules,
   *   409 `username_taken`.
   */
  async create(input: NewUserInput): Promise<User> {
    const problem =
      usernameProblem(input.username) ??
      passwordProblem(input.password) ??
      (input.displayName !== undefined ? displayNameProblem(input.displayName) : null);
    if (problem) {
      throw new ApiError(400, 'invalid_request', problem);
    }
    // Hash before the transaction: scrypt is async and must not hold the write lock.
    const passwordHash = await hashPassword(input.password);
    const result = this.users.createByAdmin({
      username: input.username,
      displayName: input.displayName?.trim() || input.username,
      passwordHash,
      isAdmin: input.isAdmin ?? false,
    });
    if (result === 'taken') {
      throw new ApiError(409, 'username_taken', 'This username is already taken');
    }
    return result;
  }

  /**
   * Changes display name, admin flag and/or password of an account. A new password signs
   * out all of the user's devices.
   *
   * @param id - User id.
   * @param input - Fields to change.
   * @returns The updated user.
   * @throws {ApiError} 400 `invalid_request` for an invalid password or display name, 404
   *   `not_found`, 409 `last_admin` when removing admin rights from the only admin.
   */
  async update(id: string, input: UserUpdateInput): Promise<User> {
    const problem =
      (input.password !== undefined ? passwordProblem(input.password) : null) ??
      (input.displayName !== undefined ? displayNameProblem(input.displayName) : null);
    if (problem) {
      throw new ApiError(400, 'invalid_request', problem);
    }
    const existing = this.users.findById(id);
    if (!existing) {
      throw notFound();
    }
    const passwordHash = input.password !== undefined ? await hashPassword(input.password) : undefined;
    const result = this.users.update(id, {
      displayName: input.displayName !== undefined ? input.displayName.trim() || existing.username : undefined,
      isAdmin: input.isAdmin,
      passwordHash,
    });
    if (result === 'not_found') {
      throw notFound();
    }
    if (result === 'last_admin') {
      throw lastAdmin();
    }
    return result;
  }

  /**
   * Deletes an account and all of its data: records, sessions, file rows, conversion and
   * OCR jobs, search index rows and the blobs on disk.
   *
   * @param id - User id.
   * @param actorId - The admin performing the deletion, or `null` (CLI).
   * @returns The deleted user.
   * @throws {ApiError} 404 `not_found`, 409 `cannot_delete_self`, 409 `last_admin`.
   */
  async delete(id: string, actorId: string | null): Promise<User> {
    if (actorId !== null && id === actorId) {
      throw new ApiError(409, 'cannot_delete_self', 'You cannot delete your own account');
    }
    // The size of the user's files limits the delete on disk; the rows go with the user.
    const recorded = this.files.usage(id);
    const deleted = transaction(this.db, () => {
      const result = this.users.delete(id);
      if (result === 'not_found') {
        throw notFound();
      }
      if (result === 'last_admin') {
        throw lastAdmin();
      }
      // The search tables have no foreign key (FTS external content), so no cascade.
      this.db.prepare('DELETE FROM search_docs WHERE user_id = ?').run(id);
      this.db.prepare('DELETE FROM search_state WHERE user_id = ?').run(id);
      return result;
    });
    await this.files.removeUser(id, recorded);
    return deleted;
  }
}

function notFound(): ApiError {
  return new ApiError(404, 'not_found', 'No such user');
}

function lastAdmin(): ApiError {
  return new ApiError(409, 'last_admin', 'The server needs at least one admin');
}

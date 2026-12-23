import { randomInt } from 'node:crypto';
import type { UserAdmin } from './userAdmin.js';
import type { UserStore } from './userStore.js';

/** Characters of generated passwords, without look-alikes such as 0/O and 1/l/I. */
const PASSWORD_ALPHABET = 'abcdefghijkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789';

/**
 * Creates a random password that is easy to copy from a log.
 *
 * @param length - Number of characters.
 * @returns The password.
 */
export function generatePassword(length = 16): string {
  let out = '';
  for (let i = 0; i < length; i++) {
    out += PASSWORD_ALPHABET[randomInt(PASSWORD_ALPHABET.length)];
  }
  return out;
}

/** The admin account created on first start. */
export interface BootstrapAdmin {
  /** Login name. */
  username: string;
  /** The password, or `null` when it came from `ADMIN_PASSWORD` and must not be logged. */
  generatedPassword: string | null;
}

/**
 * Creates the first admin while the server has no accounts, so nobody can take over a
 * fresh server by registering first. The caller logs the credentials.
 *
 * @param users - User store, to see whether any account exists.
 * @param admin - Account management that creates the admin.
 * @param options - `ADMIN_USERNAME` and, if set, `ADMIN_PASSWORD`.
 * @returns The new admin, or `null` if the server already has accounts.
 * @throws {ApiError} 400 `invalid_request` if the configured name or password breaks the rules.
 */
export async function ensureAdmin(
  users: UserStore,
  admin: UserAdmin,
  options: { username: string; password: string | null },
): Promise<BootstrapAdmin | null> {
  if (users.count() > 0) {
    return null;
  }
  const password = options.password ?? generatePassword();
  const user = await admin.create({ username: options.username, password, displayName: 'Admin', isAdmin: true });
  return { username: user.username, generatedPassword: options.password ? null : password };
}

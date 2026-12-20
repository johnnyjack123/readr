/** Login names: 3–32 characters from `[a-zA-Z0-9._-]` (SYNC.md §7 Auth). */
export const USERNAME_PATTERN = '^[a-zA-Z0-9._-]{3,32}$';

/** Shortest accepted password, in Unicode code points. */
export const PASSWORD_MIN_LENGTH = 8;

/** Longest accepted password; bounds the scrypt input. */
export const PASSWORD_MAX_LENGTH = 1024;

/** Longest accepted display name. */
export const DISPLAY_NAME_MAX_LENGTH = 64;

/** JSON schema for a new username; violations answer 400 `invalid_request`. */
export const USERNAME_SCHEMA = { type: 'string', pattern: USERNAME_PATTERN } as const;

/** JSON schema for a new password; violations answer 400 `invalid_request`. */
export const PASSWORD_SCHEMA = { type: 'string', minLength: PASSWORD_MIN_LENGTH, maxLength: PASSWORD_MAX_LENGTH } as const;

/** JSON schema for a display name. */
export const DISPLAY_NAME_SCHEMA = { type: 'string', maxLength: DISPLAY_NAME_MAX_LENGTH } as const;

const USERNAME_REGEX = new RegExp(USERNAME_PATTERN);

/**
 * Checks a username against the registration rules (for callers without JSON schema
 * validation, such as the admin CLI).
 *
 * @param username - Candidate login name.
 * @returns An English error message, or `null` if the name is valid.
 */
export function usernameProblem(username: string): string | null {
  return USERNAME_REGEX.test(username) ? null : 'Usernames are 3–32 characters: letters, digits, ".", "_" or "-"';
}

/**
 * Checks a password against the registration rules. Length is counted in code points,
 * exactly like the JSON schema validator does.
 *
 * @param password - Candidate password.
 * @returns An English error message, or `null` if the password is acceptable.
 */
export function passwordProblem(password: string): string | null {
  const length = [...password].length;
  if (length < PASSWORD_MIN_LENGTH) {
    return `Passwords need at least ${PASSWORD_MIN_LENGTH} characters`;
  }
  if (length > PASSWORD_MAX_LENGTH) {
    return `Passwords may have at most ${PASSWORD_MAX_LENGTH} characters`;
  }
  return null;
}

/**
 * Checks a display name against the registration rules.
 *
 * @param displayName - Candidate display name.
 * @returns An English error message, or `null` if it is acceptable.
 */
export function displayNameProblem(displayName: string): string | null {
  return [...displayName].length > DISPLAY_NAME_MAX_LENGTH ? `Display names may have at most ${DISPLAY_NAME_MAX_LENGTH} characters` : null;
}

import { randomBytes } from 'node:crypto';
import { accessSync, constants, readFileSync, existsSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { createRoot, writeFileSync } from './util/fsGuard.js';

/** Version reported by `/api/health`; bump together with the protocol in docs/SYNC.md. */
export const SERVER_VERSION = '1.1.0';

/** Release this build belongs to (`1.0.<run>`), set by the image build; `null` in development. */
export const RELEASE_VERSION: string | null = process.env.READR_VERSION || null;

/** Default for `SESSION_TTL_DAYS`: half a year without any request signs a device out. */
export const DEFAULT_SESSION_TTL_DAYS = 180;

/** Fully resolved runtime configuration of the server. */
export interface Config {
  /** TCP port to listen on. */
  port: number;
  /** Interface to bind, `0.0.0.0` inside containers. */
  host: string;
  /** Absolute path of the directory holding the database, files and secrets. */
  dataDir: string;
  /** HS256 signing secret for session tokens. */
  jwtSecret: string;
  /** Whether anyone may register, until an admin changes it in the app. */
  allowRegistration: boolean;
  /** Login name of the admin created on first start. */
  adminUsername: string;
  /** Password of that admin; generated and logged once when not set. */
  adminPassword: string | null;
  /** Upload limit for a single file in bytes. */
  maxUploadBytes: number;
  /** Optional directory with a Flutter web build served for non-API paths. */
  staticDir: string | null;
  /** Pino log level (`fatal` … `trace`, or `silent`). */
  logLevel: string;
  /** Trust `X-Forwarded-*` headers from a reverse proxy (needed for per-client rate limits). */
  trustProxy: boolean;
  /** Tesseract language list, e.g. `deu+eng`. */
  ocrLangs: string;
  /** Days of inactivity after which a device session expires (sliding window). */
  sessionTtlDays: number;
  /** Let server-side fetches (articles by URL, images) reach private and reserved addresses. */
  fetchAllowPrivate: boolean;
}

/**
 * Builds the configuration from environment variables, creating `DATA_DIR` if needed.
 *
 * When `JWT_SECRET` is not set, a random secret is generated once and persisted in
 * `DATA_DIR/jwt-secret`, so tokens survive restarts without manual setup.
 *
 * @param env - Environment to read, defaults to `process.env`.
 * @returns The resolved configuration.
 * @throws {Error} If a numeric variable is not a valid number, or `DATA_DIR` is not writable.
 */
export function loadConfig(env: NodeJS.ProcessEnv = process.env): Config {
  const dataDir = resolveDataDir(env);
  // The data directory is the server's own: everything it writes goes below it.
  createRoot(dataDir);
  assertWritable(dataDir);

  return {
    port: parseInteger(env.PORT, 8080, 'PORT'),
    host: env.HOST ?? '0.0.0.0',
    dataDir,
    jwtSecret: env.JWT_SECRET && env.JWT_SECRET.length > 0 ? env.JWT_SECRET : loadOrCreateSecret(dataDir),
    allowRegistration: parseBoolean(env.ALLOW_REGISTRATION),
    adminUsername: env.ADMIN_USERNAME?.trim() || 'admin',
    adminPassword: env.ADMIN_PASSWORD && env.ADMIN_PASSWORD.length > 0 ? env.ADMIN_PASSWORD : null,
    maxUploadBytes: parseInteger(env.MAX_UPLOAD_MB, 500, 'MAX_UPLOAD_MB') * 1024 * 1024,
    staticDir: env.STATIC_DIR ? resolve(env.STATIC_DIR) : null,
    logLevel: env.LOG_LEVEL ?? 'info',
    trustProxy: parseBoolean(env.TRUST_PROXY),
    ocrLangs: sanitizeOcrLangs(env.OCR_LANGS) ?? 'deu+eng',
    sessionTtlDays: parseInteger(env.SESSION_TTL_DAYS, DEFAULT_SESSION_TTL_DAYS, 'SESSION_TTL_DAYS'),
    fetchAllowPrivate: parseBoolean(env.FETCH_ALLOW_PRIVATE),
  };
}

/**
 * Resolves `DATA_DIR` to an absolute path without touching the file system.
 *
 * @param env - Environment to read, defaults to `process.env`.
 * @returns The absolute data directory (`./data` when unset).
 */
export function resolveDataDir(env: NodeJS.ProcessEnv = process.env): string {
  return resolve(env.DATA_DIR ?? './data');
}

/**
 * Fails with a fix the operator can copy when `DATA_DIR` or the database in it is not writable.
 *
 * SQLite would otherwise only say "unable to open database file". The usual cause is a host
 * folder owned by root (Docker creates a missing bind-mount source as root) while the server
 * runs as uid 1000.
 *
 * @param dataDir - Absolute path of the data directory.
 * @throws {Error} If the directory, or a database file already in it, cannot be written.
 */
export function assertWritable(dataDir: string): void {
  const paths = [dataDir, ...['readr.db', 'readr.db-wal', 'readr.db-shm'].map((name) => join(dataDir, name))];
  const blocked = paths.find((path) => existsSync(path) && !canWrite(path));
  if (blocked === undefined) {
    return;
  }
  const uid = process.getuid?.() ?? 'the server user';
  const gid = process.getgid?.() ?? '';
  const owner = gid === '' ? `${uid}` : `${uid}:${gid}`;
  throw new Error(
    `${blocked} is not writable for ${owner}. Give the data folder to that user on the host, ` +
      `e.g. "sudo chown -R ${owner} ./data" next to docker-compose.yml.`,
  );
}

function canWrite(path: string): boolean {
  try {
    accessSync(path, constants.W_OK);
    return true;
  } catch {
    return false;
  }
}

/**
 * Reads the persisted JWT secret or creates a new random one.
 *
 * @param dataDir - Data directory that holds the `jwt-secret` file.
 * @returns The secret as a base64url string.
 */
export function loadOrCreateSecret(dataDir: string): string {
  const path = join(dataDir, 'jwt-secret');
  if (existsSync(path)) {
    const stored = readFileSync(path, 'utf8').trim();
    if (stored.length >= 32) {
      return stored;
    }
  }
  const secret = randomBytes(48).toString('base64url');
  // 0600: the secret lets anyone mint tokens for every account.
  writeFileSync(path, secret, { mode: 0o600 });
  return secret;
}

function parseInteger(raw: string | undefined, fallback: number, name: string): number {
  if (raw === undefined || raw.trim() === '') {
    return fallback;
  }
  const value = Number(raw);
  if (!Number.isInteger(value) || value <= 0) {
    throw new Error(`${name} must be a positive integer, got "${raw}"`);
  }
  return value;
}

function parseBoolean(raw: string | undefined): boolean {
  return raw !== undefined && ['1', 'true', 'yes', 'on'].includes(raw.trim().toLowerCase());
}

// The value ends up as a command-line argument, so only allow tesseract's own syntax.
function sanitizeOcrLangs(raw: string | undefined): string | null {
  if (!raw) {
    return null;
  }
  const trimmed = raw.trim();
  return /^[A-Za-z0-9_]+(\+[A-Za-z0-9_]+)*$/.test(trimmed) ? trimmed : null;
}

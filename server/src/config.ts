import { randomBytes } from 'node:crypto';
// eslint-disable-next-line no-restricted-imports -- fsguard: allow(permission probes and a descriptor the guard opened)
import { accessSync, closeSync, constants, existsSync, fchmodSync, writeSync } from 'node:fs';
import { isIP } from 'node:net';
import { join, resolve } from 'node:path';
import type { Guard } from 'fsguard';
import { createGuard } from './util/guard.js';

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
  /** Which reverse proxies' `X-Forwarded-*` headers to trust, see {@link parseTrustProxy}. */
  trustProxy: TrustProxy;
  /** Tesseract language list, e.g. `deu+eng`. */
  ocrLangs: string;
  /** Days of inactivity after which a device session expires (sliding window). */
  sessionTtlDays: number;
  /** Let server-side fetches (articles by URL, images) reach private and reserved addresses. */
  fetchAllowPrivate: boolean;
  /** Web origins besides the server's own that may call the API, see {@link parseCorsOrigins}. */
  corsOrigins: string[];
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
  assertWritable(dataDir);
  // Creates DATA_DIR and its folders; the app builds its own guard from the same roots.
  const guard = createGuard(dataDir);

  return {
    port: parseInteger(env.PORT, 8080, 'PORT'),
    host: env.HOST ?? '0.0.0.0',
    dataDir,
    jwtSecret: env.JWT_SECRET && env.JWT_SECRET.length > 0 ? checkSecret(env.JWT_SECRET) : loadOrCreateSecret(guard, dataDir),
    allowRegistration: parseBoolean(env.ALLOW_REGISTRATION),
    adminUsername: env.ADMIN_USERNAME?.trim() || 'admin',
    adminPassword: env.ADMIN_PASSWORD && env.ADMIN_PASSWORD.length > 0 ? env.ADMIN_PASSWORD : null,
    maxUploadBytes: parseInteger(env.MAX_UPLOAD_MB, 500, 'MAX_UPLOAD_MB') * 1024 * 1024,
    staticDir: env.STATIC_DIR ? resolve(env.STATIC_DIR) : null,
    logLevel: env.LOG_LEVEL ?? 'info',
    trustProxy: parseTrustProxy(env.TRUST_PROXY),
    ocrLangs: sanitizeOcrLangs(env.OCR_LANGS) ?? 'deu+eng',
    sessionTtlDays: parseInteger(env.SESSION_TTL_DAYS, DEFAULT_SESSION_TTL_DAYS, 'SESSION_TTL_DAYS'),
    fetchAllowPrivate: parseBoolean(env.FETCH_ALLOW_PRIVATE),
    corsOrigins: parseCorsOrigins(env.CORS_ORIGINS),
  };
}

/**
 * Reads `CORS_ORIGINS`: web origins (`https://readr.example`, `http://localhost:5000`) that
 * may call the API from a browser besides the server's own web app, comma-separated.
 *
 * @param raw - The variable's value.
 * @returns The origins, normalised (`https://Readr.Example/` becomes `https://readr.example`).
 * @throws {Error} If an entry is not an http(s) origin without a path.
 */
export function parseCorsOrigins(raw: string | undefined): string[] {
  const origins: string[] = [];
  for (const entry of (raw ?? '').split(',').map((part) => part.trim())) {
    if (entry.length === 0) {
      continue;
    }
    let url: URL | null = null;
    try {
      url = new URL(entry);
    } catch {
      // Reported below.
    }
    if (!url || (url.protocol !== 'http:' && url.protocol !== 'https:') || url.pathname !== '/' || url.search || url.hash || url.username) {
      throw new Error(`CORS_ORIGINS: "${entry}" is not an origin like https://readr.example or http://localhost:5000`);
    }
    origins.push(url.origin);
  }
  return origins;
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
 * Only asks the OS (`access`); it reads and changes nothing, so it runs before the guard exists.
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
 * @param guard - The server's file guard.
 * @param dataDir - Data directory that holds the `jwt-secret` file.
 * @returns The secret as a base64url string.
 */
export function loadOrCreateSecret(guard: Guard, dataDir: string): string {
  const path = join(dataDir, 'jwt-secret');
  if (guard.existsSync(path)) {
    const stored = guard.readTextSync(path, 'utf8').trim();
    if (stored.length >= 32) {
      return stored;
    }
  }
  const secret = randomBytes(48).toString('base64url');
  // 0600 before the first byte: the secret lets anyone mint tokens for every account. The
  // guard opens the file; the descriptor is only narrowed and written.
  const fd = guard.openSync(path, guard.existsSync(path) ? 'w' : 'x');
  try {
    fchmodSync(fd, 0o600);
    writeSync(fd, secret);
  } finally {
    closeSync(fd);
  }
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

/**
 * Which proxies' `X-Forwarded-For` entries the server believes: none (`false`), the nearest
 * N proxies (a number), or proxies at these addresses (Fastify's comma-separated list).
 */
export type TrustProxy = false | number | string;

const PROXY_RANGES = new Set(['loopback', 'linklocal', 'uniquelocal']);

/**
 * Reads `TRUST_PROXY`: off by default; `true` for the one proxy in front of the server; a
 * number of proxies in a row; or the proxies' addresses (IPs, CIDR ranges, `loopback`,
 * `linklocal`, `uniquelocal`), comma-separated.
 *
 * `true` trusts only the entry the nearest proxy added. Trusting every entry, as before, let
 * a client name its own address in the header, and with it get a fresh rate limit for each
 * request. A number still believes whatever reaches the port directly, so it fits a port
 * that only the proxy can reach; an address list also holds when the port is open.
 *
 * @param raw - The variable's value.
 * @returns The setting for Fastify's `trustProxy`.
 * @throws {Error} If a list entry is not an address, a range or one of the names.
 */
export function parseTrustProxy(raw: string | undefined): TrustProxy {
  const value = raw?.trim().toLowerCase() ?? '';
  if (['', '0', 'false', 'no', 'off'].includes(value)) {
    return false;
  }
  if (['true', 'yes', 'on'].includes(value)) {
    return 1;
  }
  if (/^[0-9]+$/.test(value)) {
    return Number(value);
  }
  const entries = value
    .split(',')
    .map((entry) => entry.trim())
    .filter((entry) => entry.length > 0);
  const bad = entries.find((entry) => !isProxyAddress(entry));
  if (bad !== undefined) {
    throw new Error(`TRUST_PROXY: "${bad}" is not an IP address, a CIDR range or one of loopback, linklocal, uniquelocal`);
  }
  return entries.join(',');
}

function isProxyAddress(entry: string): boolean {
  if (PROXY_RANGES.has(entry)) {
    return true;
  }
  const [address = '', bits, ...rest] = entry.split('/');
  const version = isIP(address);
  if (version === 0 || rest.length > 0) {
    return false;
  }
  return bits === undefined || (/^[0-9]{1,3}$/.test(bits) && Number(bits) <= (version === 4 ? 32 : 128));
}

/** Shortest `JWT_SECRET` accepted; 32 characters of `openssl rand -hex` are 128 bits. */
export const MIN_SECRET_LENGTH = 32;

// Anyone holding one token can test guesses for the secret offline, as fast as HMAC runs;
// a short or word-like secret falls, and with it every account (tokens can be forged).
function checkSecret(secret: string): string {
  if (secret.length < MIN_SECRET_LENGTH) {
    throw new Error(
      `JWT_SECRET has ${secret.length} characters; use at least ${MIN_SECRET_LENGTH} (openssl rand -hex 32), ` +
        'or leave it empty and the server keeps a random one in DATA_DIR/jwt-secret. A new secret signs out every device.',
    );
  }
  return secret;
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

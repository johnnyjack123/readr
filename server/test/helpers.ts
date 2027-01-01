import { createHash } from 'node:crypto';
import { mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import type { FastifyInstance } from 'fastify';
import { buildApp, type BuildOptions } from '../src/app.js';
import type { Config } from '../src/config.js';
import type { Services } from '../src/services.js';
import { formatHlc } from '../src/sync/hlc.js';
import { NO_TOOLS } from '../src/tools/detect.js';

/** A server instance backed by its own temporary data directory. */
export interface TestServer {
  /** Fastify app (use `inject`). */
  app: FastifyInstance;
  /** Services for direct assertions. */
  services: Services;
  /** Temporary DATA_DIR. */
  dataDir: string;
  /** Closes the app and deletes the data directory. */
  close(): Promise<void>;
}

/**
 * Builds a server with an isolated temp DATA_DIR, no logging and no external tools.
 *
 * @param overrides - Config fields and tool overrides.
 * @returns The running test server.
 */
export async function createTestServer(
  overrides: Partial<Config> & Pick<BuildOptions, 'tools' | 'pdfText' | 'ocrEngine' | 'resolveHost'> = {},
): Promise<TestServer> {
  const dataDir = await mkdtemp(join(tmpdir(), 'readr-test-'));
  const { tools, pdfText, ocrEngine, resolveHost, ...configOverrides } = overrides;
  const config: Config = {
    port: 0,
    host: '127.0.0.1',
    dataDir,
    jwtSecret: 'test-secret-that-is-long-enough-for-hs256',
    allowRegistration: false,
    adminUsername: 'admin',
    adminPassword: null,
    maxUploadBytes: 10 * 1024 * 1024,
    staticDir: null,
    logLevel: 'silent',
    trustProxy: false,
    ocrLangs: 'deu+eng',
    sessionTtlDays: 180,
    fetchAllowPrivate: false,
    corsOrigins: [],
    ...configOverrides,
  };
  const { app, services } = await buildApp({
    config,
    logger: false,
    tools: tools ?? NO_TOOLS,
    pdfText: pdfText ?? null,
    ocrEngine: ocrEngine ?? null,
    ...(resolveHost ? { resolveHost } : {}),
  });
  await app.ready();
  return {
    app,
    services,
    dataDir,
    async close() {
      await app.close();
      // SQLite on Windows can hold the WAL file for a moment after close.
      await rm(dataDir, { recursive: true, force: true, maxRetries: 10, retryDelay: 50 });
    },
  };
}

/** Result of a successful registration or login. */
export interface Login {
  /** Bearer token. */
  token: string;
  /** Session id. */
  sessionId: string;
  /** User id. */
  userId: string;
}

/**
 * Registers a user and returns its token.
 *
 * @param app - Test app.
 * @param username - Login name.
 * @param password - Password.
 * @returns Token, session and user id.
 */
export async function register(app: FastifyInstance, username = 'alice', password = 'correct horse battery'): Promise<Login> {
  const res = await app.inject({ method: 'POST', url: '/api/auth/register', payload: { username, password } });
  if (res.statusCode !== 201) {
    throw new Error(`register failed: ${res.statusCode} ${res.body}`);
  }
  const body = res.json() as { token: string; sessionId: string; user: { id: string } };
  return { token: body.token, sessionId: body.sessionId, userId: body.user.id };
}

/**
 * Authorization header for a token.
 *
 * @param token - Bearer token.
 * @returns Header object for `inject`.
 */
export function bearer(token: string): Record<string, string> {
  return { authorization: `Bearer ${token}` };
}

/**
 * Builds a clock string.
 *
 * @param ms - Milliseconds.
 * @param counter - Counter.
 * @param node - Node id.
 * @returns The encoded clock.
 */
export function clock(ms: number, counter = 0, node = 'aaaaaaaa'): string {
  return formatHlc({ ms, counter, node });
}

/**
 * sha256 hex digest of a buffer.
 *
 * @param data - Content.
 * @returns Hex digest.
 */
export function sha256(data: Buffer | string): string {
  return createHash('sha256').update(data).digest('hex');
}

/** A record as returned by the sync endpoint. */
export interface WireRecord {
  /** Type. */
  type: string;
  /** Id. */
  id: string;
  /** Fields. */
  fields: Record<string, unknown>;
  /** Clocks. */
  clocks: Record<string, string>;
}

/** Response body of `POST /api/sync`. */
export interface SyncBody {
  /** Next cursor. */
  cursor: number;
  /** Returned records. */
  changes: WireRecord[];
  /** More pages available. */
  hasMore: boolean;
  /** Server time. */
  serverTime: number;
}

/**
 * Calls `POST /api/sync` and returns the parsed body, failing on non-200.
 *
 * @param app - Test app.
 * @param token - Bearer token.
 * @param body - Request body.
 * @returns The response body.
 */
export async function syncCall(app: FastifyInstance, token: string, body: Record<string, unknown>): Promise<SyncBody> {
  const res = await app.inject({ method: 'POST', url: '/api/sync', headers: bearer(token), payload: body });
  if (res.statusCode !== 200) {
    throw new Error(`sync failed: ${res.statusCode} ${res.body}`);
  }
  return res.json() as SyncBody;
}

/**
 * Uploads a file through `PUT /api/files/:hash`.
 *
 * @param app - Test app.
 * @param token - Bearer token.
 * @param data - Content.
 * @param mime - MIME type for `X-Content-Type`.
 * @param name - Original file name.
 * @returns The file hash.
 */
export async function upload(app: FastifyInstance, token: string, data: Buffer, mime: string, name = 'file.bin'): Promise<string> {
  const hash = sha256(data);
  const res = await app.inject({
    method: 'PUT',
    url: `/api/files/${hash}`,
    headers: { ...bearer(token), 'content-type': 'application/octet-stream', 'x-content-type': mime, 'x-file-name': encodeURIComponent(name) },
    payload: data,
  });
  if (res.statusCode !== 201 && res.statusCode !== 200) {
    throw new Error(`upload failed: ${res.statusCode} ${res.body}`);
  }
  return hash;
}

/**
 * Minimal client for the readr server API (docs/SYNC.md §7).
 *
 * The server answers CORS preflights for any origin, so plain fetch from extension
 * pages and the service worker works without host permissions.
 */

import { t } from './i18n.js';

const DEFAULT_TIMEOUT_MS = 20_000;
// Server-side extraction downloads up to 40 images, which can take a while on a Pi.
const ARTICLE_TIMEOUT_MS = 120_000;

/**
 * Error raised for every failed API call, carrying the server's error code.
 */
export class ApiError extends Error {
  /**
   * @param {number} status - HTTP status, or 0 when no response arrived.
   * @param {string} code - Machine readable code (`error` field of the server, or a local code).
   * @param {string} [message] - Server-provided human readable message, for logs only.
   */
  constructor(status, code, message) {
    super(message || code);
    this.name = 'ApiError';
    /** @type {number} HTTP status, 0 for network failures and local validation. */
    this.status = status;
    /** @type {string} Machine readable error code. */
    this.code = code;
  }
}

/**
 * Maps an error to a German, user-facing sentence.
 *
 * @param {unknown} error - Anything thrown by this module or by chrome APIs.
 * @returns {string} Message suitable for display.
 */
export function describeError(error) {
  if (!(error instanceof ApiError)) {
    return t('error_unknown', [error instanceof Error ? error.name : 'unknown']);
  }
  const byCode = {
    network: 'error_network',
    timeout: 'error_timeout',
    empty_url: 'error_empty_url',
    invalid_url: 'error_invalid_url',
    not_readr: 'error_not_readr',
    missing_fields: 'error_missing_fields',
    invalid_credentials: 'error_invalid_credentials',
    rate_limited: 'error_rate_limited',
    too_large: 'error_too_large',
    extraction_failed: 'error_extraction_failed',
    fetch_failed: 'error_fetch_failed',
    unsupported_page: 'error_unsupported_page',
    not_configured: 'error_not_configured',
  };
  if (Object.hasOwn(byCode, error.code)) {
    return t(byCode[/** @type {keyof typeof byCode} */ (error.code)]);
  }
  if (error.status === 401) {
    return t('error_unauthorized');
  }
  if (error.status === 413) {
    return t('error_too_large');
  }
  if (error.status === 429) {
    return t('error_rate_limited');
  }
  if (error.status >= 500) {
    return t('error_server');
  }
  return t('error_unknown', [error.code]);
}

/**
 * Tells whether an error means the stored token is no longer accepted.
 *
 * @param {unknown} error - Error from an authenticated call.
 * @returns {boolean} True for HTTP 401.
 */
export function isAuthError(error) {
  return error instanceof ApiError && error.status === 401;
}

/**
 * Turns user input into a canonical server base URL.
 *
 * Adds a scheme when missing (http for obviously local hosts, https otherwise),
 * drops query, fragment, trailing slashes and a trailing `/api` that people copy
 * from the API docs.
 *
 * @param {string} input - Raw text from the options page.
 * @returns {string} e.g. `https://readr.example.com` or `http://192.168.1.10:8080/readr`.
 * @throws {ApiError} `empty_url` or `invalid_url`.
 */
export function normalizeServerUrl(input) {
  let value = input.trim();
  if (!value) {
    throw new ApiError(0, 'empty_url');
  }
  if (!/^[a-z][a-z0-9+.-]*:\/\//i.test(value)) {
    value = `${looksLocal(value) ? 'http' : 'https'}://${value}`;
  }
  let url;
  try {
    url = new URL(value);
  } catch {
    throw new ApiError(0, 'invalid_url');
  }
  if ((url.protocol !== 'http:' && url.protocol !== 'https:') || !url.hostname) {
    throw new ApiError(0, 'invalid_url');
  }
  const path = url.pathname.replace(/\/+$/, '').replace(/\/api$/i, '');
  return `${url.origin}${path}`;
}

/**
 * Heuristic for hosts that usually run without TLS in a home network.
 *
 * @param {string} hostAndRest - Input without scheme.
 * @returns {boolean} True for localhost, private IPv4 ranges, IPv6 literals and LAN suffixes.
 */
function looksLocal(hostAndRest) {
  if (hostAndRest.startsWith('[')) {
    return true;
  }
  const host = hostAndRest.split(/[/:?#]/)[0]?.toLowerCase() ?? '';
  if (host === 'localhost' || /\.(local|lan|home|internal|home\.arpa)$/.test(host)) {
    return true;
  }
  const octets = host.split('.').map(Number);
  if (octets.length !== 4 || octets.some((part) => !Number.isInteger(part) || part < 0 || part > 255)) {
    return false;
  }
  const [a, b] = /** @type {[number, number, number, number]} */ (octets);
  return (
    a === 10 ||
    a === 127 ||
    (a === 192 && b === 168) ||
    (a === 172 && b >= 16 && b <= 31) ||
    // 100.64.0.0/10 is carrier-grade NAT, which Tailscale uses for its addresses.
    (a === 100 && b >= 64 && b <= 127)
  );
}

/**
 * Performs a JSON request against the server.
 *
 * @param {string} serverUrl - Normalised base URL.
 * @param {string} path - Path below `/api`, starting with a slash.
 * @param {{ method?: string, token?: string|null, body?: unknown, timeoutMs?: number }} [options]
 * @returns {Promise<{ status: number, data: any }>} Parsed JSON body (or null) and status.
 * @throws {ApiError} On network failure, timeout or any non-2xx status.
 */
async function request(serverUrl, path, options = {}) {
  /** @type {Record<string, string>} */
  const headers = { Accept: 'application/json' };
  if (options.token) {
    headers.Authorization = `Bearer ${options.token}`;
  }
  let body;
  if (options.body !== undefined) {
    headers['Content-Type'] = 'application/json';
    body = JSON.stringify(options.body);
  }

  let response;
  try {
    response = await fetch(`${serverUrl}/api${path}`, {
      method: options.method ?? (body === undefined ? 'GET' : 'POST'),
      headers,
      body,
      // Never send or store cookies of the server's origin; auth is the bearer token only.
      credentials: 'omit',
      cache: 'no-store',
      signal: AbortSignal.timeout(options.timeoutMs ?? DEFAULT_TIMEOUT_MS),
    });
  } catch (error) {
    const timedOut = error instanceof DOMException && error.name === 'TimeoutError';
    throw new ApiError(0, timedOut ? 'timeout' : 'network');
  }

  let data = null;
  const text = await response.text();
  if (text) {
    try {
      data = JSON.parse(text);
    } catch {
      data = null;
    }
  }
  if (!response.ok) {
    const code = data && typeof data.error === 'string' ? data.error : `http_${response.status}`;
    const message = data && typeof data.message === 'string' ? data.message : undefined;
    throw new ApiError(response.status, code, message);
  }
  return { status: response.status, data };
}

/**
 * @typedef {object} Health
 * @property {string} name
 * @property {string} version
 * @property {boolean} registrationOpen
 * @property {Record<string, boolean>} converters
 */

/**
 * Checks that a readr server answers at `serverUrl`.
 *
 * @param {string} serverUrl - Normalised base URL.
 * @returns {Promise<Health>} The server's health document.
 * @throws {ApiError} `not_readr` if something else answers, or a network error.
 */
export async function fetchHealth(serverUrl) {
  let result;
  try {
    result = await request(serverUrl, '/health', { timeoutMs: 8_000 });
  } catch (error) {
    // A 404 or HTML page means the host is up but is not a readr server.
    if (error instanceof ApiError && error.status !== 0) {
      throw new ApiError(error.status, 'not_readr');
    }
    throw error;
  }
  if (!result.data || result.data.name !== 'readr') {
    throw new ApiError(result.status, 'not_readr');
  }
  return result.data;
}

/**
 * Logs in and creates a device session.
 *
 * @param {string} serverUrl - Normalised base URL.
 * @param {string} username - Account name.
 * @param {string} password - Plain password; sent once, never stored.
 * @param {string} deviceName - Name shown in the account's session list.
 * @returns {Promise<{ token: string, sessionId: string, user: import('./settings.js').ReadrUser }>}
 * @throws {ApiError} `invalid_credentials`, `rate_limited`, network errors.
 */
export async function login(serverUrl, username, password, deviceName) {
  const { data } = await request(serverUrl, '/auth/login', {
    body: { username, password, deviceName },
  });
  return { token: data.token, sessionId: data.sessionId, user: data.user };
}

/**
 * Revokes a session on the server. Used for logout, failures are the caller's to ignore.
 *
 * @param {string} serverUrl - Normalised base URL.
 * @param {string} token - Bearer token.
 * @param {string} sessionId - Session to revoke.
 * @returns {Promise<void>}
 */
export async function revokeSession(serverUrl, token, sessionId) {
  await request(serverUrl, `/auth/sessions/${encodeURIComponent(sessionId)}`, {
    method: 'DELETE',
    token,
  });
}

/**
 * @typedef {object} Collection
 * @property {string} id
 * @property {string} name
 * @property {string|null} emoji
 * @property {string|null} color - `#rrggbb` or null for the theme default.
 */

/**
 * Loads the user's non-deleted collections, ordered like the app shows them.
 *
 * @param {string} serverUrl - Normalised base URL.
 * @param {string} token - Bearer token.
 * @returns {Promise<Collection[]>} Collections sorted by `sort`, then name.
 */
export async function fetchCollections(serverUrl, token) {
  const { data } = await request(serverUrl, '/records?type=collection', { token });
  const records = Array.isArray(data?.records) ? data.records : [];
  return records
    .filter((record) => record?.fields && record.fields.deleted !== true)
    .map((record) => ({
      id: String(record.id),
      name: typeof record.fields.name === 'string' ? record.fields.name : '',
      emoji: typeof record.fields.emoji === 'string' && record.fields.emoji ? record.fields.emoji : null,
      color: typeof record.fields.color === 'string' && /^#[0-9a-f]{6}$/i.test(record.fields.color)
        ? record.fields.color
        : null,
      sort: typeof record.fields.sort === 'number' ? record.fields.sort : Number.MAX_SAFE_INTEGER,
    }))
    .filter((collection) => collection.name)
    .sort((a, b) => a.sort - b.sort || a.name.localeCompare(b.name, t('locale_code')))
    .map(({ sort: _sort, ...collection }) => collection);
}

/**
 * @typedef {object} SaveArticleInput
 * @property {string} url - Page URL.
 * @property {string} [html] - Live DOM; omitted when the page could not be captured.
 * @property {string[]} [pages] - Further pages of a split article, in order (with `html`).
 * @property {string} [title] - Tab title as a fallback for the extracted title.
 * @property {string[]} [collectionIds] - Collections to add the article to.
 * @property {boolean} [force] - Save again even if the URL is already in the library.
 */

/**
 * @typedef {object} SaveArticleResult
 * @property {boolean} duplicate - True if the server returned an existing book.
 * @property {{ id: string, fields: Record<string, unknown> }} record - The book record.
 */

/**
 * Sends a page to the server's web-clipping pipeline.
 *
 * @param {string} serverUrl - Normalised base URL.
 * @param {string} token - Bearer token.
 * @param {SaveArticleInput} input - Article payload.
 * @returns {Promise<SaveArticleResult>} The created or existing book.
 * @throws {ApiError} e.g. `too_large`, `extraction_failed`, `fetch_failed`, 401.
 */
export async function saveArticle(serverUrl, token, input) {
  const { data } = await request(serverUrl, '/articles', {
    token,
    body: input,
    timeoutMs: ARTICLE_TIMEOUT_MS,
  });
  return { duplicate: Boolean(data?.duplicate), record: data?.record };
}

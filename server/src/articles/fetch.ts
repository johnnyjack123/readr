import { lookup } from 'node:dns/promises';
import { request as httpRequest, type IncomingMessage, type OutgoingHttpHeaders } from 'node:http';
import { request as httpsRequest } from 'node:https';
import { isIP, type LookupFunction } from 'node:net';
import { pipeline, type Readable, type Transform } from 'node:stream';
import { constants as zlib, createBrotliDecompress, createGunzip, createInflate } from 'node:zlib';
import { ApiError } from '../http/errors.js';
import { isBlockedAddress } from '../net/addresses.js';

/** Browser-like User-Agent; many sites serve consent walls or 403s to unknown agents. */
export const BROWSER_USER_AGENT =
  'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36 readr/1.0';

/** Limits for fetching the article page itself (SYNC.md §7 Articles). */
export const PAGE_LIMITS = { timeoutMs: 15_000, maxBytes: 10 * 1024 * 1024 } as const;

/** Limits for each article image. */
export const IMAGE_LIMITS = { timeoutMs: 15_000, maxBytes: 8 * 1024 * 1024 } as const;

/** Redirects followed per request before giving up. */
export const MAX_REDIRECTS = 5;

const REDIRECT_STATUSES = new Set([301, 302, 303, 307, 308]);

/** One address a hostname resolved to. */
export interface ResolvedAddress {
  /** IPv4 or IPv6 address. */
  address: string;
  /** Address family. */
  family: 4 | 6;
}

/** Resolves a hostname to all of its addresses (rejects if it does not resolve). */
export type HostResolver = (hostname: string) => Promise<ResolvedAddress[]>;

/** Rules for server-side requests to user-supplied URLs (SSRF protection). */
export interface FetchPolicy {
  /** Allow loopback, private and reserved targets (`FETCH_ALLOW_PRIVATE`). */
  allowPrivate: boolean;
  /** DNS resolver; the system resolver when omitted. Tests stub it. */
  resolve?: HostResolver;
  /**
   * Address filter; {@link isBlockedAddress} when omitted. Tests override it so a loopback
   * test server can stand in for a public host.
   */
  isBlocked?: (address: string) => boolean;
}

/** Default policy: only public addresses may be fetched. */
export const STRICT_FETCH_POLICY: FetchPolicy = { allowPrivate: false };

/** A downloaded resource. */
export interface Fetched {
  /** Body bytes. */
  data: Buffer;
  /** `Content-Type` header without parameters, lower case. */
  contentType: string;
  /** Raw `Content-Type` header (with charset). */
  rawContentType: string;
  /** URL after redirects. */
  finalUrl: string;
}

const systemResolver: HostResolver = async (hostname) =>
  (await lookup(hostname, { all: true, order: 'verbatim' })).map((entry) => ({
    address: entry.address,
    family: entry.family === 6 ? 6 : 4,
  }));

function bareHost(url: URL): string {
  return url.hostname.startsWith('[') ? url.hostname.slice(1, -1) : url.hostname;
}

function abortable<T>(promise: Promise<T>, signal: AbortSignal): Promise<T> {
  return new Promise<T>((resolve, reject) => {
    if (signal.aborted) {
      reject(new Error('aborted'));
      return;
    }
    const onAbort = (): void => reject(new Error('aborted'));
    signal.addEventListener('abort', onAbort, { once: true });
    promise.then(resolve, reject).finally(() => signal.removeEventListener('abort', onAbort));
  });
}

/**
 * Hands the connection exactly the addresses that were validated, so a DNS answer that
 * changes between the check and the connect (DNS rebinding) cannot redirect it.
 */
function pinnedLookup(addresses: ResolvedAddress[]): LookupFunction {
  return (_hostname, options, callback) => {
    const family = options.family === 'IPv4' ? 4 : options.family === 'IPv6' ? 6 : options.family;
    const usable = family === 4 || family === 6 ? addresses.filter((entry) => entry.family === family) : addresses;
    const first = usable[0];
    if (!first) {
      callback(Object.assign(new Error('No address of the requested family'), { code: 'ENOTFOUND' }), '');
      return;
    }
    if (options.all) {
      callback(null, usable);
    } else {
      callback(null, first.address, first.family);
    }
  };
}

/**
 * Validates one hop of a request against the policy.
 *
 * @returns A lookup function pinned to the validated addresses, or `undefined` when the
 *   host is an IP literal (no DNS involved) or the policy allows everything.
 */
async function checkTarget(url: URL, policy: FetchPolicy, signal: AbortSignal): Promise<LookupFunction | undefined> {
  if (url.protocol !== 'http:' && url.protocol !== 'https:') {
    throw new ApiError(422, 'fetch_failed', `Unsupported URL scheme ${url.protocol}`);
  }
  if (policy.allowPrivate) {
    return undefined;
  }
  const isBlocked = policy.isBlocked ?? isBlockedAddress;
  const host = bareHost(url);
  const blocked = new ApiError(422, 'blocked_address', `${url.host} points to a private or reserved address`);
  if (isIP(host) !== 0) {
    if (isBlocked(host)) {
      throw blocked;
    }
    return undefined;
  }
  let addresses: ResolvedAddress[];
  try {
    addresses = await abortable((policy.resolve ?? systemResolver)(host), signal);
  } catch {
    throw new ApiError(422, 'fetch_failed', `Fetching ${url.href} ${signal.aborted ? 'timed out' : `failed: ${host} does not resolve`}`);
  }
  if (addresses.length === 0) {
    throw new ApiError(422, 'fetch_failed', `Fetching ${url.href} failed: ${host} does not resolve`);
  }
  // One private answer is enough: the client may pick any of them.
  if (addresses.some((entry) => isBlocked(entry.address))) {
    throw blocked;
  }
  return pinnedLookup(addresses);
}

function requestOnce(url: URL, headers: OutgoingHttpHeaders, lookupFn: LookupFunction | undefined, signal: AbortSignal): Promise<IncomingMessage> {
  return new Promise((resolve, reject) => {
    const send = url.protocol === 'https:' ? httpsRequest : httpRequest;
    const request = send(
      {
        protocol: url.protocol,
        hostname: bareHost(url),
        port: url.port || undefined,
        path: `${url.pathname}${url.search}`,
        method: 'GET',
        headers,
        signal,
        // A fresh agent per request: pooled sockets would bypass the per-hop address check.
        agent: false,
        ...(lookupFn ? { lookup: lookupFn } : {}),
      },
      resolve,
    );
    request.on('error', reject);
    request.end();
  });
}

function decoderFor(encoding: string | undefined): Transform | null {
  // Lenient flushing like browsers: some servers end compressed bodies early.
  switch ((encoding ?? '').trim().toLowerCase()) {
    case 'gzip':
    case 'x-gzip':
      return createGunzip({ flush: zlib.Z_SYNC_FLUSH, finishFlush: zlib.Z_SYNC_FLUSH });
    case 'deflate':
      return createInflate({ flush: zlib.Z_SYNC_FLUSH, finishFlush: zlib.Z_SYNC_FLUSH });
    case 'br':
      return createBrotliDecompress({ flush: zlib.BROTLI_OPERATION_FLUSH, finishFlush: zlib.BROTLI_OPERATION_FLUSH });
    default:
      return null;
  }
}

/** Bytes of a body that {@link FetchLimits.limitFor} gets to see. */
const HEAD_BYTES = 5;

async function readBody(response: IncomingMessage, maxBytes: number, url: string, limitFor?: (head: Buffer) => number): Promise<Buffer> {
  const decoder = decoderFor(response.headers['content-encoding']);
  const body = (decoder ? pipeline(response, decoder, () => undefined) : response) as Readable;
  const chunks: Buffer[] = [];
  let size = 0;
  let limit = maxBytes;
  let decided = limitFor === undefined;
  for await (const chunk of body) {
    const buffer = Buffer.isBuffer(chunk) ? chunk : Buffer.from(chunk as Uint8Array);
    chunks.push(buffer);
    // Counted after decompression, so a compression bomb stops at the limit as well.
    size += buffer.length;
    if (!decided && size >= HEAD_BYTES) {
      limit = Math.min(maxBytes, limitFor?.(Buffer.concat(chunks).subarray(0, HEAD_BYTES)) ?? maxBytes);
      decided = true;
    }
    if (size > limit) {
      response.destroy();
      throw new ApiError(413, 'too_large', `${url} is larger than ${limit} bytes`);
    }
  }
  return Buffer.concat(chunks);
}

/** Time and size limits of {@link fetchLimited}. */
export interface FetchLimits {
  /** For all hops together. */
  timeoutMs: number;
  /** Largest body, counted after decompression. */
  maxBytes: number;
  /**
   * A lower limit once the content type and the body's first bytes are known, so a body
   * that only one kind of content may fill (a large PDF) is not read that far for others.
   */
  limitFor?: (contentType: string, head: Buffer) => number;
}

/**
 * Downloads a URL with a timeout and a hard size limit (the body is read incrementally and
 * aborted once the limit is crossed, so a huge response never sits in memory).
 *
 * Unless the policy allows private targets, every hop is checked before connecting: the
 * host's addresses must all be public, and the connection is pinned to exactly those
 * addresses. Redirects are followed manually (at most {@link MAX_REDIRECTS}) so each one is
 * checked the same way.
 *
 * @param url - Absolute http(s) URL.
 * @param limits - Timeout (for all hops together) and size limit.
 * @param headers - Extra request headers.
 * @param policy - Address rules; {@link STRICT_FETCH_POLICY} when omitted.
 * @returns The response body and metadata.
 * @throws {ApiError} 422 `blocked_address` if a hop targets a private or reserved address,
 *   422 `fetch_failed` on network errors, non-2xx status or too many redirects, 413
 *   `too_large` beyond the size limit.
 */
export async function fetchLimited(
  url: string,
  limits: FetchLimits,
  headers: Record<string, string> = {},
  policy: FetchPolicy = STRICT_FETCH_POLICY,
): Promise<Fetched> {
  let current: URL;
  try {
    current = new URL(url);
  } catch {
    throw new ApiError(422, 'fetch_failed', `Invalid URL ${url}`);
  }
  const requestHeaders: OutgoingHttpHeaders = {
    'User-Agent': BROWSER_USER_AGENT,
    'Accept-Language': 'de,en;q=0.8',
    'Accept-Encoding': 'gzip, br',
    ...headers,
  };
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), limits.timeoutMs);
  try {
    for (let redirects = 0; ; redirects++) {
      const lookupFn = await checkTarget(current, policy, controller.signal);
      let response: IncomingMessage;
      try {
        response = await requestOnce(current, requestHeaders, lookupFn, controller.signal);
      } catch (error) {
        const reason = controller.signal.aborted ? 'timed out' : error instanceof Error ? error.message : 'failed';
        throw new ApiError(422, 'fetch_failed', `Fetching ${current.href} ${reason}`);
      }
      const status = response.statusCode ?? 0;
      const location = response.headers.location;
      if (REDIRECT_STATUSES.has(status) && location) {
        response.destroy();
        if (redirects >= MAX_REDIRECTS) {
          throw new ApiError(422, 'fetch_failed', `Fetching ${url} exceeded ${MAX_REDIRECTS} redirects`);
        }
        try {
          current = new URL(location, current);
        } catch {
          throw new ApiError(422, 'fetch_failed', `Fetching ${current.href} returned an invalid redirect`);
        }
        continue;
      }
      if (status < 200 || status >= 300) {
        response.destroy();
        throw new ApiError(422, 'fetch_failed', `Fetching ${current.href} failed with HTTP ${status}`);
      }
      const declared = Number(response.headers['content-length'] ?? 0);
      if (declared > limits.maxBytes) {
        response.destroy();
        throw new ApiError(413, 'too_large', `${current.href} is larger than ${limits.maxBytes} bytes`);
      }
      const rawContentType = response.headers['content-type'] ?? '';
      const contentType = rawContentType.split(';')[0]?.trim().toLowerCase() ?? '';
      const { limitFor } = limits;
      const data = await readBody(response, limits.maxBytes, current.href, limitFor && ((head) => limitFor(contentType, head)));
      return { data, contentType, rawContentType, finalUrl: current.href };
    }
  } catch (error) {
    if (error instanceof ApiError) {
      throw error;
    }
    throw new ApiError(422, 'fetch_failed', `Fetching ${url} ${controller.signal.aborted ? 'timed out' : 'failed'}`);
  } finally {
    clearTimeout(timer);
  }
}

/**
 * Decodes an HTML response using the charset from the header, a `<meta>` tag, or UTF-8.
 *
 * @param data - Raw body.
 * @param rawContentType - `Content-Type` header value.
 * @returns The decoded markup.
 */
export function decodeHtml(data: Buffer, rawContentType: string): string {
  const fromHeader = /charset\s*=\s*"?([\w.:-]+)/i.exec(rawContentType)?.[1];
  const head = data.subarray(0, 4096).toString('latin1');
  const fromMeta =
    /<meta[^>]+charset\s*=\s*["']?([\w.:-]+)/i.exec(head)?.[1] ??
    /<meta[^>]+content\s*=\s*["'][^"']*charset=([\w.:-]+)/i.exec(head)?.[1];
  for (const label of [fromHeader, fromMeta, 'utf-8']) {
    if (!label) {
      continue;
    }
    try {
      return new TextDecoder(label).decode(data);
    } catch {
      // Unknown label: try the next candidate.
    }
  }
  return data.toString('utf8');
}

/** What a clipped URL turned out to be. */
export type FetchedDocument =
  | { kind: 'html'; html: string; finalUrl: string }
  | { kind: 'pdf'; data: Buffer; finalUrl: string };

/**
 * Fetches a URL for the article pipeline. HTML pages are decoded; PDFs (by MIME type or
 * magic bytes) are returned raw so they can be stored as PDF books — the extension sends
 * only the URL for PDF tabs because Chrome's viewer cannot be scripted.
 *
 * @param url - Page URL.
 * @param maxPdfBytes - Size limit for PDFs (HTML stays limited to 10 MB).
 * @param policy - Address rules for the request and its redirects.
 * @returns The decoded page or the PDF bytes.
 * @throws {ApiError} 422 `unsupported_content` for other content types, 413 `too_large`,
 *   plus the errors of {@link fetchLimited} (including 422 `blocked_address`).
 */
export async function fetchDocument(url: string, maxPdfBytes: number, policy: FetchPolicy = STRICT_FETCH_POLICY): Promise<FetchedDocument> {
  const isPdf = (contentType: string, head: Buffer): boolean => contentType === 'application/pdf' || head.subarray(0, 5).toString('latin1') === '%PDF-';
  const fetched = await fetchLimited(
    url,
    {
      timeoutMs: PAGE_LIMITS.timeoutMs * 4,
      maxBytes: Math.max(PAGE_LIMITS.maxBytes, maxPdfBytes),
      // Only a PDF may use the PDF limit; anything else stops at the page limit.
      limitFor: (contentType, head) => (isPdf(contentType, head) ? maxPdfBytes : PAGE_LIMITS.maxBytes),
    },
    { Accept: 'text/html,application/xhtml+xml;q=0.9,application/pdf;q=0.8,*/*;q=0.5' },
    policy,
  );
  if (isPdf(fetched.contentType, fetched.data)) {
    return { kind: 'pdf', data: fetched.data, finalUrl: fetched.finalUrl };
  }
  if (fetched.contentType && !/html|xml/.test(fetched.contentType)) {
    throw new ApiError(422, 'unsupported_content', `${url} is not an HTML page (${fetched.contentType})`);
  }
  if (fetched.data.length > PAGE_LIMITS.maxBytes) {
    throw new ApiError(413, 'too_large', `${url} is larger than ${PAGE_LIMITS.maxBytes} bytes`);
  }
  return { kind: 'html', html: decodeHtml(fetched.data, fetched.rawContentType), finalUrl: fetched.finalUrl };
}

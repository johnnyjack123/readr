import { ApiError } from '../http/errors.js';

/** Browser-like User-Agent; many sites serve consent walls or 403s to unknown agents. */
export const BROWSER_USER_AGENT =
  'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36 readr/1.0';

/** Limits for fetching the article page itself (SYNC.md §7 Articles). */
export const PAGE_LIMITS = { timeoutMs: 15_000, maxBytes: 10 * 1024 * 1024 } as const;

/** Limits for each article image. */
export const IMAGE_LIMITS = { timeoutMs: 15_000, maxBytes: 8 * 1024 * 1024 } as const;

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

/**
 * Downloads a URL with a timeout and a hard size limit (the body is read incrementally and
 * aborted once the limit is crossed, so a huge response never sits in memory).
 *
 * @param url - Absolute http(s) URL.
 * @param limits - Timeout and size limit.
 * @param headers - Extra request headers.
 * @returns The response body and metadata.
 * @throws {ApiError} 422 `fetch_failed` on network errors or non-2xx status, 413
 *   `too_large` beyond the size limit.
 */
export async function fetchLimited(
  url: string,
  limits: { timeoutMs: number; maxBytes: number },
  headers: Record<string, string> = {},
): Promise<Fetched> {
  const protocol = new URL(url).protocol;
  if (protocol !== 'http:' && protocol !== 'https:') {
    throw new ApiError(422, 'fetch_failed', `Unsupported URL scheme ${protocol}`);
  }
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), limits.timeoutMs);
  try {
    let response: Response;
    try {
      response = await fetch(url, {
        redirect: 'follow',
        signal: controller.signal,
        headers: { 'User-Agent': BROWSER_USER_AGENT, 'Accept-Language': 'de,en;q=0.8', ...headers },
      });
    } catch (error) {
      const reason = controller.signal.aborted ? 'timed out' : error instanceof Error ? (error.cause as Error | undefined)?.message ?? error.message : 'failed';
      throw new ApiError(422, 'fetch_failed', `Fetching ${url} ${reason}`);
    }
    if (!response.ok) {
      throw new ApiError(422, 'fetch_failed', `Fetching ${url} failed with HTTP ${response.status}`);
    }
    const declared = Number(response.headers.get('content-length') ?? 0);
    if (declared > limits.maxBytes) {
      throw new ApiError(413, 'too_large', `${url} is larger than ${limits.maxBytes} bytes`);
    }
    const chunks: Buffer[] = [];
    let size = 0;
    if (response.body) {
      for await (const chunk of response.body) {
        size += chunk.byteLength;
        if (size > limits.maxBytes) {
          controller.abort();
          throw new ApiError(413, 'too_large', `${url} is larger than ${limits.maxBytes} bytes`);
        }
        chunks.push(Buffer.from(chunk));
      }
    }
    const rawContentType = response.headers.get('content-type') ?? '';
    return {
      data: Buffer.concat(chunks),
      contentType: rawContentType.split(';')[0]?.trim().toLowerCase() ?? '',
      rawContentType,
      finalUrl: response.url || url,
    };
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
 * @returns The decoded page or the PDF bytes.
 * @throws {ApiError} 422 `unsupported_content` for other content types, 413 `too_large`,
 *   plus the errors of {@link fetchLimited}.
 */
export async function fetchDocument(url: string, maxPdfBytes: number): Promise<FetchedDocument> {
  const fetched = await fetchLimited(
    url,
    { timeoutMs: PAGE_LIMITS.timeoutMs * 4, maxBytes: Math.max(PAGE_LIMITS.maxBytes, maxPdfBytes) },
    { Accept: 'text/html,application/xhtml+xml;q=0.9,application/pdf;q=0.8,*/*;q=0.5' },
  );
  if (fetched.contentType === 'application/pdf' || fetched.data.subarray(0, 5).toString('latin1') === '%PDF-') {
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

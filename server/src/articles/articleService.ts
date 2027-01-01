import { randomUUID } from 'node:crypto';
import type { FastifyBaseLogger } from 'fastify';
import type { FileStore } from '../files/fileStore.js';
import { ApiError } from '../http/errors.js';
import type { FieldValue, SyncRecord } from '../sync/merge.js';
import type { RecordStore } from '../sync/recordStore.js';
import { Limiter, mapLimit } from '../util/limiter.js';
import { buildEpub, type EpubImage } from './epub.js';
import { extractArticle } from './extract.js';
import { fetchDocument, type FetchPolicy } from './fetch.js';
import { loadImage, makeCover, processImage } from './images.js';
import { findAll, mapElements, serializeXhtml, textContent } from './sanitize.js';

/** Body of `POST /api/articles` (SYNC.md §7 Articles). */
export interface SaveArticleRequest {
  /** Page URL. */
  url: string;
  /** Live DOM captured by the extension; the server fetches `url` when absent. */
  html?: string;
  /**
   * The article's further pages, in order, when the site splits it and offers no single
   * page; their text is appended to the first page's (only together with `html`).
   */
  pages?: string[];
  /** Title override. */
  title?: string;
  /** Collections the new book is added to. */
  collectionIds?: string[];
  /** Save even if a book with the same source URL exists. */
  force?: boolean;
}

/** Result of saving an article. */
export interface SaveArticleResult {
  /** The created or existing book record. */
  record: SyncRecord;
  /** True if an existing book was returned instead of creating one. */
  duplicate: boolean;
}

const MAX_IMAGES = 40;
const CHARS_PER_PAGE = 1800;
const TRACKING_PARAMS = /^(utm_[a-z]+|fbclid|gclid|dclid|msclkid|mc_cid|mc_eid|igshid|ref_src|_hsenc|_hsmi)$/i;
// Readability over a big page takes a few hundred MB in jsdom; two at a time is plenty.
const PIPELINE_CONCURRENCY = 2;
const MAX_PDF_BY_URL = 200 * 1024 * 1024;
/** Saves waiting for a free slot before new ones are turned away. */
const MAX_QUEUED = 8;

/**
 * Normalises a URL for duplicate detection: drops the fragment and common tracking
 * parameters, keeps everything else verbatim.
 *
 * @param raw - URL as sent by the client.
 * @returns The normalised absolute URL.
 * @throws {ApiError} 400 `invalid_url` for anything but http(s) URLs.
 */
export function normaliseSourceUrl(raw: string): string {
  let url: URL;
  try {
    url = new URL(raw.trim());
  } catch {
    throw new ApiError(400, 'invalid_url', 'url must be an absolute http(s) URL');
  }
  if (url.protocol !== 'http:' && url.protocol !== 'https:') {
    throw new ApiError(400, 'invalid_url', 'url must be an absolute http(s) URL');
  }
  url.hash = '';
  const tracking = [...url.searchParams.keys()].filter((key) => TRACKING_PARAMS.test(key));
  for (const key of tracking) {
    url.searchParams.delete(key);
  }
  return url.toString();
}

function slugify(title: string): string {
  const slug = title
    .normalize('NFKD')
    .replace(/[\u0300-\u036f]/g, '')
    .replace(/ß/g, 'ss')
    .replace(/[^a-zA-Z0-9]+/g, '-')
    .replace(/^-+|-+$/g, '')
    .toLowerCase()
    .slice(0, 80)
    .replace(/-+$/g, '');
  return slug || 'article';
}

function countWords(text: string): number {
  return text.match(/[\p{L}\p{N}][\p{L}\p{N}'’-]*/gu)?.length ?? 0;
}

/**
 * Web clipping: turns a page into a sanitised single-chapter EPUB and a `book` record.
 */
export class ArticleService {
  private readonly limiter = new Limiter(PIPELINE_CONCURRENCY);

  /**
   * @param files - File storage for the EPUB and cover.
   * @param records - Record storage for the book.
   * @param maxUploadBytes - Upload limit, also applied to PDFs fetched by URL.
   * @param log - Logger.
   * @param fetchPolicy - Address rules for fetching pages and images (SSRF protection).
   */
  constructor(
    private readonly files: FileStore,
    private readonly records: RecordStore,
    private readonly maxUploadBytes: number,
    private readonly log: FastifyBaseLogger,
    private readonly fetchPolicy: FetchPolicy,
  ) {}

  /**
   * Saves a web page as an article book (or returns the existing one).
   *
   * @param userId - Owner.
   * @param request - URL, optional live HTML and options.
   * @returns The book record and whether it was a duplicate.
   * @throws {ApiError} 400 `invalid_url`, 422 `fetch_failed` / `blocked_address` /
   *   `unsupported_content` / `extraction_failed`, 413 `too_large`, 429 `rate_limited` while
   *   {@link MAX_QUEUED} saves are waiting.
   */
  async save(userId: string, request: SaveArticleRequest): Promise<SaveArticleResult> {
    const sourceUrl = normaliseSourceUrl(request.url);
    const collections: Record<string, FieldValue> = {};
    for (const id of request.collectionIds ?? []) {
      collections[`col.${id}`] = true;
    }

    if (!request.force) {
      const existing = this.records.findBookBySourceUrl(userId, sourceUrl);
      if (existing) {
        // Choosing collections while re-saving is an explicit wish; honour it on the existing book.
        const missing = Object.fromEntries(Object.entries(collections).filter(([key]) => existing.fields[key] !== true));
        const record = Object.keys(missing).length > 0 ? this.records.writeServerFields(userId, 'book', existing.id, missing) : existing;
        return { record: { type: record.type, id: record.id, fields: record.fields, clocks: record.clocks }, duplicate: true };
      }
    }

    // Every waiting save holds its request body (up to 32 MB); a full queue turns new ones
    // away with the code the app and the extension already explain as "wait a moment".
    if (this.limiter.queued >= MAX_QUEUED) {
      throw new ApiError(429, 'rate_limited', 'The server is saving other pages; try again in a moment');
    }
    return this.limiter.run(async () => {
      let html = request.html;
      let baseUrl = request.url;
      if (html === undefined) {
        const fetched = await fetchDocument(request.url, Math.min(this.maxUploadBytes, MAX_PDF_BY_URL), this.fetchPolicy);
        if (fetched.kind === 'pdf') {
          return { record: await this.savePdf(userId, fetched.data, fetched.finalUrl, sourceUrl, request.title, collections), duplicate: false };
        }
        html = fetched.html;
        baseUrl = fetched.finalUrl;
      }
      const pages = request.html === undefined ? [] : (request.pages ?? []);
      return {
        record: await this.saveHtml(userId, html, baseUrl, sourceUrl, request.title, collections, pages),
        duplicate: false,
      };
    });
  }

  private async saveHtml(
    userId: string,
    html: string,
    baseUrl: string,
    sourceUrl: string,
    titleOverride: string | undefined,
    collections: Record<string, FieldValue>,
    pages: string[] = [],
  ): Promise<SyncRecord> {
    const article = extractArticle(html, baseUrl, titleOverride);
    if (!article) {
      throw new ApiError(422, 'extraction_failed', 'The page contains no readable text');
    }
    // A split article reads on with the text of its further pages.
    for (const page of pages) {
      const next = extractArticle(page, baseUrl);
      if (next) {
        article.content = [...article.content, ...next.content];
      }
    }

    const sources = [...new Set(findAll(article.content, 'img').map((img) => img.attrs.src ?? ''))].filter(Boolean).slice(0, MAX_IMAGES);
    const images = new Map<string, EpubImage>();
    await mapLimit(sources, 4, async (src, index) => {
      const data = await loadImage(src, baseUrl, this.fetchPolicy);
      const processed = data ? await processImage(data) : null;
      if (processed) {
        images.set(src, {
          href: `images/img-${String(index + 1).padStart(3, '0')}.${processed.ext}`,
          data: processed.data,
          mediaType: processed.mediaType,
        });
      }
    });
    const content = mapElements(article.content, (el) => {
      if (el.tag !== 'img') {
        return undefined;
      }
      const image = images.get(el.attrs.src ?? '');
      return image ? [{ ...el, attrs: { ...el.attrs, src: image.href } }] : [];
    });

    // The lead image comes from page metadata if possible; otherwise the first content
    // image that survived processing (already ≤ 1600 px, so no second download).
    let coverSource: Buffer | null = null;
    if (article.leadImageUrl) {
      coverSource = images.get(article.leadImageUrl)?.data ?? (await loadImage(article.leadImageUrl, baseUrl, this.fetchPolicy));
    }
    const firstImage = sources.map((src) => images.get(src)).find((image) => image !== undefined);
    let coverJpeg = coverSource ? await makeCover(coverSource) : null;
    if (!coverJpeg && firstImage) {
      coverJpeg = await makeCover(firstImage.data);
    }

    const text = textContent(content).replace(/\s+/g, ' ').trim();
    const charCount = text.length;
    const id = randomUUID();
    const epub = await buildEpub({
      id,
      title: article.title,
      author: article.byline,
      publisher: article.siteName,
      date: article.publishedDate,
      language: article.language,
      source: sourceUrl,
      description: article.excerpt,
      bodyXhtml: serializeXhtml(content),
      images: [...images.values()],
      cover: coverJpeg ? { href: 'images/cover.jpg', data: coverJpeg, mediaType: 'image/jpeg' } : null,
      modified: new Date(),
    });

    const fileName = `${slugify(article.title)}.epub`;
    const stored = await this.files.putBuffer(userId, epub, { mime: 'application/epub+zip', name: fileName });
    const cover = coverJpeg ? await this.files.putBuffer(userId, coverJpeg, { mime: 'image/jpeg', name: 'cover.jpg' }) : null;

    const record = this.records.writeServerFields(userId, 'book', id, {
      title: article.title,
      author: article.byline,
      format: 'article',
      mime: 'application/epub+zip',
      siteName: article.siteName,
      sourceUrl,
      description: article.excerpt,
      publishedDate: article.publishedDate,
      language: article.language === 'und' ? null : article.language,
      wordCount: countWords(text),
      charCount,
      pageCount: Math.max(1, Math.ceil(charCount / CHARS_PER_PAGE)),
      fileHash: stored.hash,
      fileName,
      fileSize: stored.size,
      coverHash: cover?.hash ?? null,
      addedAt: Date.now(),
      favorite: false,
      deleted: false,
      ...collections,
    });
    this.log.info({ bookId: id, images: images.size, bytes: stored.size }, 'Article saved');
    return record;
  }

  private async savePdf(
    userId: string,
    data: Buffer,
    finalUrl: string,
    sourceUrl: string,
    titleOverride: string | undefined,
    collections: Record<string, FieldValue>,
  ): Promise<SyncRecord> {
    const url = new URL(finalUrl);
    let name = 'document.pdf';
    try {
      name = decodeURIComponent(url.pathname.split('/').filter(Boolean).at(-1) ?? name) || name;
    } catch {
      // Malformed escape sequences: keep the generic name.
    }
    if (!/\.pdf$/i.test(name)) {
      name = `${name}.pdf`;
    }
    const stored = await this.files.putBuffer(userId, data, { mime: 'application/pdf', name });
    return this.records.writeServerFields(userId, 'book', randomUUID(), {
      title: (titleOverride?.trim() || name.replace(/\.pdf$/i, '').replace(/[_-]+/g, ' ')).slice(0, 500),
      author: null,
      format: 'pdf',
      mime: 'application/pdf',
      siteName: url.hostname.replace(/^www\./, ''),
      sourceUrl,
      fileHash: stored.hash,
      fileName: name,
      fileSize: stored.size,
      coverHash: null,
      addedAt: Date.now(),
      favorite: false,
      deleted: false,
      ...collections,
    });
  }
}

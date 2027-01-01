import { Readability } from '@mozilla/readability';
import { JSDOM, VirtualConsole } from 'jsdom';
import { resolveUrl, sanitizeDom, type CleanNode, type DomNode } from './sanitize.js';
import { scanMarkup } from '../util/html.js';

/** Result of running Readability on a page. */
export interface ExtractedArticle {
  /** Article title. */
  title: string;
  /** Author line, if any. */
  byline: string | null;
  /** Site name, if known. */
  siteName: string | null;
  /** Short summary. */
  excerpt: string | null;
  /** Publication date as `YYYY`, `YYYY-MM-DD`, or `null`. */
  publishedDate: string | null;
  /** BCP 47 language tag, `und` when unknown. */
  language: string;
  /** Sanitised content. */
  content: CleanNode[];
  /** Lead image URL from page metadata (`og:image` …), if any. */
  leadImageUrl: string | null;
}

interface MetaReader {
  querySelector(selector: string): { getAttribute(name: string): string | null; textContent: string | null } | null;
  documentElement: { getAttribute(name: string): string | null };
  title: string;
}

function meta(doc: MetaReader, selectors: string[]): string | null {
  for (const selector of selectors) {
    const el = doc.querySelector(selector);
    const value = el?.getAttribute('content') ?? el?.getAttribute('datetime') ?? el?.getAttribute('href');
    if (value && value.trim() !== '') {
      return value.trim();
    }
  }
  return null;
}

/**
 * Normalises a language hint (`de_DE`, `en-us`, `de`) to a BCP 47 tag.
 *
 * @param raw - Raw hint.
 * @returns A tag such as `de-DE`, or `null` if the hint is not usable.
 */
export function normaliseLanguage(raw: string | null | undefined): string | null {
  if (!raw) {
    return null;
  }
  const tag = raw.trim().replace(/_/g, '-').split(/[,;\s]/)[0] ?? '';
  if (!/^[a-zA-Z]{2,3}(-[a-zA-Z0-9]{1,8})*$/.test(tag)) {
    return null;
  }
  const [primary = '', ...rest] = tag.split('-');
  return [primary.toLowerCase(), ...rest.map((part) => (part.length === 2 ? part.toUpperCase() : part))].join('-');
}

/**
 * Normalises a publication date to `YYYY-MM-DD` (or keeps a bare year).
 *
 * @param raw - Date string from metadata.
 * @returns The normalised date, or `null`.
 */
export function normaliseDate(raw: string | null | undefined): string | null {
  if (!raw) {
    return null;
  }
  const trimmed = raw.trim();
  if (/^\d{4}$/.test(trimmed)) {
    return trimmed;
  }
  const parsed = new Date(trimmed);
  if (Number.isNaN(parsed.getTime()) || parsed.getUTCFullYear() < 1000) {
    return null;
  }
  return parsed.toISOString().slice(0, 10);
}

function cleanByline(raw: string | null | undefined): string | null {
  if (!raw) {
    return null;
  }
  const cleaned = raw
    .replace(/\s+/g, ' ')
    .replace(/^(by|von|from)\s+/i, '')
    .trim();
  return cleaned.length > 0 ? cleaned.slice(0, 200) : null;
}

// Scripts never run (jsdom default) but their text still costs parse time and memory;
// JSON-LD is kept because Readability reads author and date from it. One linear pass
// (see scanMarkup): the regexes used before stalled the server on crafted pages.
function stripHeavyMarkup(html: string): string {
  const parts: string[] = [];
  scanMarkup(html, {
    text: (text) => parts.push(text),
    tag: ({ raw }) => parts.push(raw),
    drop: ({ name, raw }) => name === 'style' || (name === 'script' && !/ld\+json/i.test(raw)),
  });
  return parts.join('');
}

/** Custom elements that stand for an image: `<a-img>` (heise), `<amp-img>`. */
const IMAGE_COMPONENT = /-(img|image)$/;

/**
 * Hands the URL of an image component to the `<img>` inside it. The component keeps the
 * real URL on itself and only a placeholder inside until its script runs, which never
 * happens on the server and only on screen in the browser; without an `<img>` inside, one
 * is added.
 *
 * @param doc - Parsed page, changed in place.
 */
function promoteImageComponents(doc: JSDOM['window']['document']): void {
  for (const component of Array.from(doc.querySelectorAll('[src]'))) {
    const src = component.getAttribute('src')?.trim();
    if (!IMAGE_COMPONENT.test(component.localName) || !src || src.startsWith('data:')) {
      continue;
    }
    const images = Array.from(component.querySelectorAll('img'));
    if (images.length === 0) {
      const img = doc.createElement('img');
      for (const name of ['srcset', 'alt', 'width', 'height']) {
        const value = component.getAttribute(name);
        if (value !== null) {
          img.setAttribute(name, value);
        }
      }
      img.setAttribute('src', src);
      component.append(img);
      continue;
    }
    for (const img of images) {
      const own = img.getAttribute('src');
      if (!own || own.startsWith('data:')) {
        img.setAttribute('src', src);
      }
    }
  }
}

/**
 * Extracts the readable article from a page with Mozilla Readability and sanitises it.
 *
 * jsdom runs with its defaults: no script execution and no subresource loading, so the
 * page cannot make the server fetch anything during parsing.
 *
 * @param html - Page markup.
 * @param url - Page URL, used as base URL.
 * @param titleOverride - Title supplied by the client, preferred when present.
 * @returns The extracted article, or `null` if the page has no readable text.
 */
export function extractArticle(html: string, url: string, titleOverride?: string): ExtractedArticle | null {
  const dom = new JSDOM(stripHeavyMarkup(html), { url, virtualConsole: new VirtualConsole() });
  try {
    const doc = dom.window.document;
    const reader = doc as unknown as MetaReader;
    const leadImage = meta(reader, [
      'meta[property="og:image:secure_url"]',
      'meta[property="og:image"]',
      'meta[name="twitter:image"]',
      'meta[name="twitter:image:src"]',
      'link[rel="image_src"]',
    ]);
    const metaSiteName = meta(reader, ['meta[property="og:site_name"]', 'meta[name="application-name"]']);
    const metaDate = meta(reader, [
      'meta[property="article:published_time"]',
      'meta[name="date"]',
      'meta[itemprop="datePublished"]',
      'meta[name="DC.date.issued"]',
      'time[datetime]',
    ]);
    const metaLanguage =
      reader.documentElement.getAttribute('lang') ??
      meta(reader, ['meta[http-equiv="content-language"]', 'meta[property="og:locale"]']);
    const metaDescription = meta(reader, ['meta[property="og:description"]', 'meta[name="description"]']);
    const documentTitle = doc.title;

    promoteImageComponents(doc);
    const parsed = new Readability(doc as unknown as ConstructorParameters<typeof Readability>[0]).parse();
    const container = doc.createElement('div');
    if (parsed?.content) {
      container.innerHTML = parsed.content;
    } else if (doc.body) {
      container.innerHTML = doc.body.innerHTML;
    }
    const content = sanitizeDom(container as unknown as DomNode, url);
    const plain = container.textContent?.trim() ?? '';
    if (plain.length === 0) {
      return null;
    }

    const host = new URL(url).hostname.replace(/^www\./, '');
    return {
      title: (titleOverride?.trim() || parsed?.title?.trim() || documentTitle.trim() || host).slice(0, 500),
      byline: cleanByline(parsed?.byline),
      siteName: (parsed?.siteName?.trim() || metaSiteName || host).slice(0, 200),
      excerpt: (parsed?.excerpt?.trim() || metaDescription || '').slice(0, 1000) || null,
      publishedDate: normaliseDate(parsed?.publishedTime ?? metaDate),
      language: normaliseLanguage(parsed?.lang) ?? normaliseLanguage(metaLanguage) ?? 'und',
      content,
      leadImageUrl: resolveUrl(leadImage, url, ['http:', 'https:']),
    };
  } finally {
    dom.window.close();
  }
}

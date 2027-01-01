import sharp from 'sharp';
import { fetchLimited, IMAGE_LIMITS, STRICT_FETCH_POLICY, type FetchPolicy } from './fetch.js';

/** A downscaled, re-encoded image ready for the EPUB. */
export interface ProcessedImage {
  /** Encoded bytes. */
  data: Buffer;
  /** File extension. */
  ext: 'jpg' | 'png';
  /** MIME type for the OPF manifest. */
  mediaType: 'image/jpeg' | 'image/png';
}

const MAX_SIDE = 1600;
const COVER_WIDTH = 600;
const MIN_SIDE = 16;

// Bounds decoder memory: a hostile 50k×50k PNG would otherwise allocate gigabytes.
const SHARP_OPTIONS = { limitInputPixels: 80_000_000, failOn: 'error' } as const;

// Caps libvips' cache and threads; defaults are tuned for servers with plenty of RAM.
sharp.cache({ memory: 32, files: 0, items: 50 });
sharp.concurrency(2);

function isSvg(data: Buffer): boolean {
  const head = data.subarray(0, 512).toString('utf8').trimStart();
  return head.startsWith('<svg') || (head.startsWith('<?xml') && head.includes('<svg'));
}

function open(data: Buffer): ReturnType<typeof sharp> {
  // SVGs rasterise at 72 dpi by default, which is too small for a 1600 px target.
  return sharp(data, { ...SHARP_OPTIONS, density: isSvg(data) ? 192 : 72 });
}

/**
 * Downscales an image to at most 1600 px on the long side and re-encodes it: JPEG q82, or
 * PNG when the image has an alpha channel (SYNC.md §7 Articles, step 3).
 *
 * @param input - Original image bytes in any format sharp can read.
 * @returns The processed image, or `null` for undecodable images and spacer pixels.
 */
export async function processImage(input: Buffer): Promise<ProcessedImage | null> {
  try {
    const meta = await open(input).metadata();
    if (!meta.width || !meta.height || meta.width < MIN_SIDE || meta.height < MIN_SIDE) {
      return null;
    }
    const base = open(input)
      .rotate()
      .resize({ width: MAX_SIDE, height: MAX_SIDE, fit: 'inside', withoutEnlargement: true });
    if (meta.hasAlpha && meta.format !== 'jpeg') {
      return { data: await base.png({ compressionLevel: 9 }).toBuffer(), ext: 'png', mediaType: 'image/png' };
    }
    return {
      data: await base.flatten({ background: '#ffffff' }).jpeg({ quality: 82, progressive: true }).toBuffer(),
      ext: 'jpg',
      mediaType: 'image/jpeg',
    };
  } catch {
    return null;
  }
}

/**
 * Renders the lead image as a 600 px wide JPEG cover. Very tall images are cropped to a 2:3
 * portrait from the top, where the subject usually is.
 *
 * @param input - Original image bytes.
 * @returns JPEG bytes, or `null` if the image is undecodable or too small to be a cover.
 */
export async function makeCover(input: Buffer): Promise<Buffer | null> {
  try {
    const meta = await open(input).metadata();
    if (!meta.width || !meta.height || meta.width < 200 || meta.height < 100) {
      return null;
    }
    const tall = meta.height / meta.width > 1.5;
    return await open(input)
      .rotate()
      .resize(tall ? { width: COVER_WIDTH, height: 900, fit: 'cover', position: 'top' } : { width: COVER_WIDTH })
      .flatten({ background: '#ffffff' })
      .jpeg({ quality: 82, progressive: true })
      .toBuffer();
  } catch {
    return null;
  }
}

/**
 * The Referer a browser sends by default (`strict-origin-when-cross-origin`): the whole page
 * URL to the page's own site, only its origin to other sites, nothing from https to http.
 * The page address can name what the user reads; an image CDN needs no more than the site.
 *
 * @param pageUrl - Address of the article.
 * @param target - Address of the image.
 * @returns The header value, or `undefined` for none.
 */
export function refererFor(pageUrl: string, target: string): string | undefined {
  let page: URL;
  let to: URL;
  try {
    page = new URL(pageUrl);
    to = new URL(target);
  } catch {
    return undefined;
  }
  if (page.protocol === 'https:' && to.protocol !== 'https:') {
    return undefined;
  }
  page.hash = '';
  page.username = '';
  page.password = '';
  return page.origin === to.origin ? page.href : `${page.origin}/`;
}

/**
 * Loads image bytes from a `data:` URI or over HTTP.
 *
 * @param src - Absolute http(s) URL or `data:image/...` URI.
 * @param referer - Article URL; some CDNs refuse hotlinking without it. Other sites get only
 *   its origin, like from a browser ({@link refererFor}).
 * @param policy - Address rules; images on blocked addresses are skipped like failed ones.
 * @returns The bytes, or `null` on any failure (failed images are skipped, never fatal).
 */
export async function loadImage(src: string, referer: string, policy: FetchPolicy = STRICT_FETCH_POLICY): Promise<Buffer | null> {
  try {
    if (src.startsWith('data:')) {
      const match = /^data:image\/[\w.+-]+(;[\w=.-]+)*?(;base64)?,(.*)$/s.exec(src);
      if (!match) {
        return null;
      }
      const payload = match[3] ?? '';
      const data = match[2] ? Buffer.from(payload, 'base64') : Buffer.from(decodeURIComponent(payload), 'utf8');
      return data.length > 0 && data.length <= IMAGE_LIMITS.maxBytes ? data : null;
    }
    const sentReferer = refererFor(referer, src);
    const fetched = await fetchLimited(
      src,
      IMAGE_LIMITS,
      {
        Accept: 'image/avif,image/webp,image/png,image/jpeg,image/*;q=0.8,*/*;q=0.5',
        ...(sentReferer ? { Referer: sentReferer } : {}),
      },
      policy,
    );
    return fetched.data.length > 0 ? fetched.data : null;
  } catch {
    return null;
  }
}

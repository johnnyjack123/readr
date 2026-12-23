/**
 * Captures pages and hands them to the server. Shared by the popup and the
 * service worker so both entry points behave identically.
 */

import { ApiError, saveArticle } from './api.js';
import { getSettings, isConfigured } from './settings.js';

/**
 * Tells whether a URL points to something the server can fetch or clip.
 *
 * @param {string|undefined} url - Tab or link URL.
 * @returns {boolean} True for http(s) URLs.
 */
export function isSavableUrl(url) {
  if (!url) {
    return false;
  }
  try {
    const { protocol } = new URL(url);
    return protocol === 'http:' || protocol === 'https:';
  } catch {
    return false;
  }
}

/**
 * @typedef {object} CapturedPage
 * @property {string} url - `location.href` at capture time (may differ from tab.url after pushState).
 * @property {string} title - `document.title`.
 * @property {string|null} html - Serialised DOM, or null when it is not an HTML document.
 *   For an article split over several pages it is the site's single-page version where
 *   there is one.
 * @property {string[]} pages - The article's further pages when the site splits it and
 *   offers no single page (empty otherwise).
 */

/**
 * Serialises the live DOM of a tab. The live DOM (not a refetch) is what makes
 * paywalled or logged-in pages work.
 *
 * Articles split over several pages are gathered from inside the tab, with the
 * user's session: first the site's own single-page version (heise names it in
 * `<link rel="canonical" href="…?seite=all">`), otherwise the pages that
 * `rel="next"` leads to.
 *
 * Needs a host grant for the tab, which activeTab provides after the user clicked
 * the action, a context menu entry or pressed the shortcut.
 *
 * @param {number} tabId - Tab to capture.
 * @returns {Promise<CapturedPage|null>} The page, or null where scripting is impossible
 *   (chrome://, the Web Store, other extensions' pages).
 */
export async function capturePage(tabId) {
  try {
    const [injection] = await chrome.scripting.executeScript({
      target: { tabId },
      func: collectPage,
    });
    const result = injection?.result;
    if (!result || typeof result.url !== 'string') {
      return null;
    }
    return {
      url: result.url,
      title: String(result.title ?? ''),
      html: result.html ?? null,
      pages: Array.isArray(result.pages) ? result.pages.filter((p) => typeof p === 'string') : [],
    };
  } catch {
    return null;
  }
}

/**
 * Runs inside the tab (it is serialised by `chrome.scripting`, so everything it
 * needs is defined inside): the live DOM, and for an article split over several
 * pages either the site's single-page version or its further pages.
 *
 * @returns {Promise<{ url: string, title: string, html: string|null, pages: string[] }>}
 *   The page as {@link CapturedPage}.
 */
export async function collectPage() {
    const isHtml = document.contentType === 'text/html' || document.contentType === 'application/xhtml+xml';
    const page = {
      url: location.href,
      title: document.title,
      // Chrome's PDF and image viewers wrap the file in a synthetic document that
      // only contains an <embed>; the server does better fetching the URL itself.
      html: isHtml ? document.documentElement.outerHTML : null,
      /** @type {string[]} */
      pages: [],
    };
    if (!isHtml) {
      return page;
    }
    const here = new URL(location.href);
    here.hash = '';
    /** @param {string|null} href @param {string} base */
    const sameSite = (href, base) => {
      try {
        const url = href ? new URL(href, base) : null;
        if (!url || url.origin !== location.origin) {
          return null;
        }
        url.hash = '';
        return url;
      } catch {
        return null;
      }
    };
    /** @param {string} url */
    const load = async (url) => {
      const response = await fetch(url, { credentials: 'include', signal: AbortSignal.timeout(20000) });
      return response.ok ? response.text() : null;
    };
    try {
      // The single-page version: same path, a query like seite=all or page=all.
      /** @param {URL|null} url */
      const isWhole = (url) =>
        url !== null &&
        url.pathname === here.pathname &&
        ['seite', 'page', 'pages', 'view'].some((key) => url.searchParams.get(key)?.toLowerCase() === 'all');
      const candidates = [
        document.querySelector('link[rel="canonical"]')?.getAttribute('href') ?? null,
        ...Array.from(document.querySelectorAll('a[href]'), (a) => a.getAttribute('href')),
      ];
      const whole = candidates.map((href) => sameSite(href, location.href)).find(isWhole);
      if (whole && whole.href !== here.href) {
        const html = await load(whole.href);
        if (html) {
          page.html = html;
          return page;
        }
      }
      if (isWhole(here)) {
        return page;
      }
      // Otherwise follow rel=next, but only to pages of this article: the same path
      // with another query, or the path with a page number added.
      const stem = here.pathname.replace(/\/$/, '').replace(/\.[a-z0-9]+$/i, '');
      /** @param {ParentNode} doc @param {string} base */
      const nextOf = (doc, base) => {
        const link = doc.querySelector('link[rel~="next"][href], a[rel~="next"][href]');
        const url = sameSite(link?.getAttribute('href') ?? null, base);
        const ours =
          url !== null &&
          (url.pathname === here.pathname ||
            (url.pathname.startsWith(stem) && /\d+(\/|\.[a-z0-9]+)?$/i.test(url.pathname)));
        return ours ? url : null;
      };
      const seen = new Set([here.href]);
      let next = nextOf(document, location.href);
      while (next && !seen.has(next.href) && page.pages.length < 20) {
        seen.add(next.href);
        const html = await load(next.href);
        if (!html) {
          break;
        }
        page.pages.push(html);
        next = nextOf(new DOMParser().parseFromString(html, 'text/html'), next.href);
      }
    } catch {
      // The page as shown is still worth saving.
    }
    return page;
}

/**
 * @typedef {object} SaveOptions
 * @property {string[]} [collectionIds] - Collections to file the article under.
 * @property {boolean} [force] - Save even if the URL already exists.
 */

/**
 * Captures a tab and saves it. Falls back to sending only the URL when the page
 * cannot be scripted or its HTML is too large for the server.
 *
 * @param {chrome.tabs.Tab} tab - The tab to save.
 * @param {SaveOptions} [options] - Collections and force flag.
 * @returns {Promise<import('./api.js').SaveArticleResult>} Server response.
 * @throws {ApiError} `not_configured`, `unsupported_page` or any server error.
 */
export async function saveTab(tab, options = {}) {
  const settings = await requireConfigured();
  const captured = tab.id === undefined ? null : await capturePage(tab.id);
  const url = captured && isSavableUrl(captured.url) ? captured.url : tab.url;
  if (!isSavableUrl(url)) {
    throw new ApiError(0, 'unsupported_page');
  }
  const base = {
    url: /** @type {string} */ (url),
    title: captured?.title || tab.title || undefined,
    collectionIds: options.collectionIds?.length ? options.collectionIds : undefined,
    force: options.force || undefined,
  };
  if (!captured?.html) {
    return saveArticle(settings.serverUrl, settings.token, base);
  }
  const pages = captured.pages.length > 0 ? captured.pages : undefined;
  try {
    return await saveArticle(settings.serverUrl, settings.token, { ...base, html: captured.html, pages });
  } catch (error) {
    if (!(error instanceof ApiError && error.status === 413)) {
      throw error;
    }
  }
  // Pages with megabytes of inline data can exceed the body limit: the first page
  // alone, then the public version the server fetches itself.
  if (pages) {
    try {
      return await saveArticle(settings.serverUrl, settings.token, { ...base, html: captured.html });
    } catch (error) {
      if (!(error instanceof ApiError && error.status === 413)) {
        throw error;
      }
    }
  }
  return saveArticle(settings.serverUrl, settings.token, base);
}

/**
 * Saves a bare URL (context menu on a link); the server fetches the page itself.
 *
 * @param {string} url - Link target.
 * @param {SaveOptions} [options] - Collections and force flag.
 * @returns {Promise<import('./api.js').SaveArticleResult>} Server response.
 * @throws {ApiError} `not_configured`, `unsupported_page` or any server error.
 */
export async function saveUrl(url, options = {}) {
  const settings = await requireConfigured();
  if (!isSavableUrl(url)) {
    throw new ApiError(0, 'unsupported_page');
  }
  return saveArticle(settings.serverUrl, settings.token, {
    url,
    collectionIds: options.collectionIds?.length ? options.collectionIds : undefined,
    force: options.force || undefined,
  });
}

/**
 * Loads settings and fails early when there is nothing to talk to.
 *
 * @returns {Promise<{ serverUrl: string, token: string }>} Server URL and token.
 * @throws {ApiError} `not_configured`.
 */
async function requireConfigured() {
  const settings = await getSettings();
  if (!isConfigured(settings)) {
    throw new ApiError(0, 'not_configured');
  }
  return {
    serverUrl: /** @type {string} */ (settings.serverUrl),
    token: /** @type {string} */ (settings.token),
  };
}

/**
 * Builds the device name shown in the account's session list, e.g. "Chrome – Windows".
 *
 * @returns {Promise<string>} Human readable device name.
 */
export async function deviceName() {
  const names = {
    win: 'Windows',
    mac: 'macOS',
    linux: 'Linux',
    cros: 'ChromeOS',
    android: 'Android',
    openbsd: 'OpenBSD',
    fuchsia: 'Fuchsia',
  };
  let os = 'Desktop';
  try {
    const info = await chrome.runtime.getPlatformInfo();
    os = names[/** @type {keyof typeof names} */ (info.os)] ?? info.os;
  } catch {
    // getPlatformInfo only fails in exotic embedders; a generic name is fine there.
  }
  return `Chrome – ${os}`;
}

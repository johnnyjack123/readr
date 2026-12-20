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
 */

/**
 * Serialises the live DOM of a tab. The live DOM (not a refetch) is what makes
 * paywalled or logged-in pages work.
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
      func: () => {
        const isHtml = document.contentType === 'text/html' || document.contentType === 'application/xhtml+xml';
        return {
          url: location.href,
          title: document.title,
          // Chrome's PDF and image viewers wrap the file in a synthetic document that
          // only contains an <embed>; the server does better fetching the URL itself.
          html: isHtml ? document.documentElement.outerHTML : null,
        };
      },
    });
    const result = injection?.result;
    if (!result || typeof result.url !== 'string') {
      return null;
    }
    return { url: result.url, title: String(result.title ?? ''), html: result.html ?? null };
  } catch {
    return null;
  }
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
  try {
    return await saveArticle(settings.serverUrl, settings.token, { ...base, html: captured.html });
  } catch (error) {
    // Pages with megabytes of inline data can exceed the body limit; the server can
    // still fetch the public version itself.
    if (error instanceof ApiError && error.status === 413) {
      return saveArticle(settings.serverUrl, settings.token, base);
    }
    throw error;
  }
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

/**
 * Service worker: context menu entries, the save shortcut and badge feedback for
 * saves that happen without the popup.
 */

import { describeError, isAuthError } from './lib/api.js';
import { saveTab, saveUrl } from './lib/capture.js';
import { t } from './lib/i18n.js';
import { clearLogin } from './lib/settings.js';

const MENU_SAVE_PAGE = 'readr-save-page';
const MENU_SAVE_LINK = 'readr-save-link';
const COMMAND_SAVE_PAGE = 'save-page';

// Badge colours cannot read CSS custom properties; these mirror the Blush tokens
// --success / --on-success and --danger / --on-danger in styles/tokens.css.
const BADGE = {
  saving: { text: '…', background: '#4A3E43', foreground: '#F6E1E6', clearAfterMs: 0 },
  success: { text: '✓', background: '#213F2C', foreground: '#F6E1E6', clearAfterMs: 2_000 },
  error: { text: '!', background: '#B3261E', foreground: '#FFFFFF', clearAfterMs: 4_000 },
};

/** @type {Map<number, ReturnType<typeof setTimeout>>} */
const badgeTimers = new Map();

chrome.runtime.onInstalled.addListener(() => {
  // removeAll first: onInstalled also fires on updates, and duplicate ids would throw.
  chrome.contextMenus.removeAll(() => {
    chrome.contextMenus.create({
      id: MENU_SAVE_PAGE,
      title: t('menu_save_page'),
      contexts: ['page'],
      documentUrlPatterns: ['http://*/*', 'https://*/*'],
    });
    chrome.contextMenus.create({
      id: MENU_SAVE_LINK,
      title: t('menu_save_link'),
      contexts: ['link'],
      targetUrlPatterns: ['http://*/*', 'https://*/*'],
    });
  });
});

chrome.contextMenus.onClicked.addListener((info, tab) => {
  if (info.menuItemId === MENU_SAVE_LINK && info.linkUrl) {
    void runWithFeedback(tab?.id, () => saveUrl(/** @type {string} */ (info.linkUrl)));
    return;
  }
  if (info.menuItemId === MENU_SAVE_PAGE && tab) {
    void runWithFeedback(tab.id, () => saveTab(tab));
  }
});

chrome.commands.onCommand.addListener(async (command, tab) => {
  if (command !== COMMAND_SAVE_PAGE) {
    return;
  }
  const target = tab ?? (await chrome.tabs.query({ active: true, currentWindow: true }))[0];
  if (target) {
    void runWithFeedback(target.id, () => saveTab(target));
  }
});

/**
 * Runs a save and reflects its outcome on the toolbar badge of the given tab.
 *
 * @param {number|undefined} tabId - Tab whose badge shows the result.
 * @param {() => Promise<import('./lib/api.js').SaveArticleResult>} save - The save operation.
 * @returns {Promise<void>}
 */
async function runWithFeedback(tabId, save) {
  await showBadge(tabId, 'saving', t('badge_saving_title'));
  try {
    const result = await save();
    await showBadge(tabId, 'success', t(result.duplicate ? 'badge_duplicate_title' : 'badge_saved_title'));
  } catch (error) {
    if (error instanceof Error && 'code' in error && error.code === 'not_configured') {
      await clearBadge(tabId);
      await chrome.runtime.openOptionsPage();
      return;
    }
    if (isAuthError(error)) {
      await clearLogin();
      await clearBadge(tabId);
      await chrome.runtime.openOptionsPage();
      return;
    }
    await showBadge(tabId, 'error', t('badge_error_title', [describeError(error)]));
  }
}

/**
 * Shows a badge state and schedules its removal.
 *
 * @param {number|undefined} tabId - Tab to decorate; the global badge when undefined.
 * @param {keyof typeof BADGE} kind - Badge state.
 * @param {string} title - Tooltip of the toolbar button while the badge is visible.
 * @returns {Promise<void>}
 */
async function showBadge(tabId, kind, title) {
  const style = BADGE[kind];
  const pending = tabId === undefined ? undefined : badgeTimers.get(tabId);
  if (pending !== undefined) {
    clearTimeout(pending);
  }
  try {
    await chrome.action.setBadgeBackgroundColor({ tabId, color: style.background });
    await chrome.action.setBadgeTextColor({ tabId, color: style.foreground });
    await chrome.action.setBadgeText({ tabId, text: style.text });
    await chrome.action.setTitle({ tabId, title });
  } catch {
    // The tab may have been closed while saving; nothing left to decorate.
    return;
  }
  if (style.clearAfterMs > 0 && tabId !== undefined) {
    badgeTimers.set(
      tabId,
      setTimeout(() => {
        badgeTimers.delete(tabId);
        void clearBadge(tabId);
      }, style.clearAfterMs),
    );
  }
}

/**
 * Removes badge text and restores the default tooltip.
 *
 * @param {number|undefined} tabId - Tab to reset.
 * @returns {Promise<void>}
 */
async function clearBadge(tabId) {
  try {
    await chrome.action.setBadgeText({ tabId, text: '' });
    await chrome.action.setTitle({ tabId, title: t('action_title') });
  } catch {
    // Tab already gone.
  }
}

/**
 * Thin wrapper around chrome.i18n so all user-facing text lives in
 * `_locales/<lang>/messages.json` and never inline in code or markup.
 */

/**
 * Looks up a localised message.
 *
 * @param {string} key - Message key from messages.json.
 * @param {string|string[]} [substitutions] - Values for `$1`…`$9`.
 * @returns {string} The message, or the key itself if it is missing so gaps are visible.
 */
export function t(key, substitutions) {
  const message = chrome.i18n.getMessage(key, substitutions);
  return message || key;
}

/**
 * Fills every element below `root` that carries localisation attributes:
 * `data-i18n` (text content), `data-i18n-placeholder`, `data-i18n-aria-label`
 * and `data-i18n-title`. For a whole document it also sets `<html lang>` to
 * the language of the messages in use.
 *
 * @param {ParentNode} root - Document or element to localise.
 * @returns {void}
 */
export function applyI18n(root) {
  if (root instanceof Document) {
    root.documentElement.lang = t('locale_code');
  }
  for (const element of root.querySelectorAll('[data-i18n]')) {
    element.textContent = t(element.getAttribute('data-i18n') ?? '');
  }
  const attributeMap = [
    ['data-i18n-placeholder', 'placeholder'],
    ['data-i18n-aria-label', 'aria-label'],
    ['data-i18n-title', 'title'],
  ];
  for (const [source, target] of attributeMap) {
    for (const element of root.querySelectorAll(`[${source}]`)) {
      element.setAttribute(target, t(element.getAttribute(source) ?? ''));
    }
  }
}

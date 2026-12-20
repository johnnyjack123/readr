/**
 * Popup: shows the current tab, optional collection chips and the save button.
 * All visual states are driven by body[data-state]; see popup.css.
 */

import { describeError, fetchCollections, isAuthError } from '../lib/api.js';
import { isSavableUrl, saveTab } from '../lib/capture.js';
import { applyI18n, t } from '../lib/i18n.js';
import { clearLogin, getSettings, isConfigured } from '../lib/settings.js';

/**
 * @typedef {'loading'|'setup'|'idle'|'saving'|'success'|'duplicate'|'error'|'unsupported'} PopupState
 */

const elements = {
  openOptions: /** @type {HTMLButtonElement} */ (byId('open-options')),
  setupButton: /** @type {HTMLButtonElement} */ (byId('setup-button')),
  setupText: byId('setup-text'),
  favicon: /** @type {HTMLImageElement} */ (byId('page-favicon')),
  initial: byId('page-initial'),
  title: byId('page-title'),
  host: byId('page-host'),
  collections: byId('collections'),
  chipRow: byId('chip-row'),
  statusTitle: byId('status-title'),
  statusDetail: byId('status-detail'),
  saveButton: /** @type {HTMLButtonElement} */ (byId('save-button')),
  saveLabel: byId('save-label'),
  account: byId('account'),
  live: byId('live'),
};

const SKELETON_WIDTHS = [2.6, 3.4, 2.2];

/** @type {{ tab: chrome.tabs.Tab|null, selected: Set<string>, force: boolean }} */
const session = { tab: null, selected: new Set(), force: false };

void init();

/**
 * Wires events and decides between setup and save view.
 *
 * @returns {Promise<void>}
 */
async function init() {
  applyI18n(document);
  elements.openOptions.addEventListener('click', openOptions);
  elements.setupButton.addEventListener('click', openOptions);
  elements.saveButton.addEventListener('click', onSaveClick);

  const settings = await getSettings();
  if (!isConfigured(settings)) {
    showSetup(false);
    return;
  }

  const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
  session.tab = tab ?? null;
  renderPage(session.tab);
  renderAccount(settings);

  if (!isSavableUrl(session.tab?.url)) {
    showStatus(t('error_unsupported_page'), '');
    setState('unsupported');
    elements.collections.hidden = true;
    return;
  }

  setState('idle');
  document.body.classList.add('quiet-focus');
  /** @param {KeyboardEvent} event */
  const revealFocus = (event) => {
    if (event.key !== 'Enter' && event.key !== ' ') {
      document.body.classList.remove('quiet-focus');
      document.removeEventListener('keydown', revealFocus);
    }
  };
  document.addEventListener('keydown', revealFocus);
  elements.saveButton.focus();
  void loadCollections(/** @type {string} */ (settings.serverUrl), /** @type {string} */ (settings.token));
}

/**
 * Switches the visual state and updates the button to match it.
 *
 * @param {PopupState} state - Next state.
 * @returns {void}
 */
function setState(state) {
  document.body.dataset.state = state;
  const labels = {
    idle: 'popup_save',
    saving: 'popup_saving',
    success: 'popup_saved_title',
    duplicate: 'popup_force',
    error: 'popup_retry',
    unsupported: 'popup_save',
  };
  if (state in labels) {
    setButtonLabel(t(labels[/** @type {keyof typeof labels} */ (state)]));
  }
  const locked = state === 'saving' || state === 'success' || state === 'unsupported';
  elements.saveButton.disabled = locked;
  elements.saveButton.classList.toggle('is-busy', state === 'saving');
  elements.saveButton.setAttribute('aria-busy', String(state === 'saving'));
  for (const chip of elements.chipRow.querySelectorAll('button')) {
    chip.disabled = locked;
  }
}

/**
 * Replaces the button label with a fresh node so its entrance animation replays.
 *
 * @param {string} text - New label.
 * @returns {void}
 */
function setButtonLabel(text) {
  if (elements.saveLabel.textContent === text) {
    return;
  }
  const label = /** @type {HTMLElement} */ (elements.saveLabel.cloneNode(false));
  label.textContent = text;
  elements.saveLabel.replaceWith(label);
  elements.saveLabel = label;
}

/**
 * Shows the "connect first" view.
 *
 * @param {boolean} expired - True when an existing login was rejected by the server.
 * @returns {void}
 */
function showSetup(expired) {
  elements.setupText.textContent = t(expired ? 'popup_setup_relogin' : 'popup_setup_text');
  setState('setup');
  elements.setupButton.focus();
}

/**
 * Fills the page card from the tab.
 *
 * @param {chrome.tabs.Tab|null} tab - Active tab.
 * @returns {void}
 */
function renderPage(tab) {
  const host = hostOf(tab?.url);
  elements.title.textContent = tab?.title?.trim() || t('popup_untitled');
  elements.host.textContent = host || tab?.url || '';
  elements.initial.textContent = (host || 'r').charAt(0).toUpperCase();

  const favicon = tab?.favIconUrl;
  if (favicon && /^(https?:|data:image\/)/.test(favicon)) {
    elements.favicon.addEventListener('load', () => {
      elements.favicon.hidden = false;
    }, { once: true });
    elements.favicon.addEventListener('error', () => {
      elements.favicon.hidden = true;
    }, { once: true });
    elements.favicon.src = favicon;
  }
}

/**
 * Shows which account and server the popup saves to.
 *
 * @param {import('../lib/settings.js').Settings} settings - Current settings.
 * @returns {void}
 */
function renderAccount(settings) {
  if (!settings.user) {
    return;
  }
  const server = hostOf(settings.serverUrl ?? undefined);
  const who = t('popup_account', [`@${settings.user.username}`]);
  elements.account.textContent = server ? `${who} · ${server}` : who;
  elements.account.hidden = false;
}

/**
 * Loads collection chips. Collections are optional, so failures just hide the row
 * (except a rejected token, which means the user must log in again).
 *
 * @param {string} serverUrl - Server base URL.
 * @param {string} token - Bearer token.
 * @returns {Promise<void>}
 */
async function loadCollections(serverUrl, token) {
  renderSkeletonChips();
  let collections;
  try {
    collections = await fetchCollections(serverUrl, token);
  } catch (error) {
    if (isAuthError(error)) {
      await clearLogin();
      showSetup(true);
      return;
    }
    elements.collections.hidden = true;
    return;
  }
  if (collections.length === 0) {
    elements.collections.hidden = true;
    return;
  }
  const locked = elements.saveButton.disabled;
  elements.chipRow.replaceChildren(
    ...collections.map((collection, index) => createChip(collection, index, locked)),
  );
}

/**
 * Shows placeholder chips while collections load, so the layout does not jump.
 *
 * @returns {void}
 */
function renderSkeletonChips() {
  elements.chipRow.replaceChildren(
    ...SKELETON_WIDTHS.map((width, index) => {
      const skeleton = document.createElement('span');
      skeleton.className = 'skeleton skeleton-chip';
      skeleton.style.setProperty('--w', String(width));
      skeleton.style.setProperty('--i', String(index));
      skeleton.setAttribute('aria-hidden', 'true');
      return skeleton;
    }),
  );
}

/**
 * Builds a toggleable collection chip.
 *
 * @param {import('../lib/api.js').Collection} collection - Collection to show.
 * @param {number} index - Position, used to stagger the entrance animation.
 * @param {boolean} disabled - Whether the chip starts disabled (save in progress).
 * @returns {HTMLButtonElement} The chip.
 */
function createChip(collection, index, disabled) {
  const chip = document.createElement('button');
  chip.type = 'button';
  chip.className = 'chip';
  chip.disabled = disabled;
  chip.setAttribute('aria-pressed', String(session.selected.has(collection.id)));
  chip.style.setProperty('--i', String(index));

  if (collection.emoji || collection.color) {
    const lead = document.createElement('span');
    lead.className = 'chip-lead';
    lead.setAttribute('aria-hidden', 'true');
    if (collection.emoji) {
      const emoji = document.createElement('span');
      emoji.className = 'chip-emoji';
      emoji.textContent = collection.emoji;
      lead.append(emoji);
    } else {
      const dot = document.createElement('span');
      dot.className = 'chip-dot';
      dot.style.setProperty('--chip-dot', /** @type {string} */ (collection.color));
      lead.append(dot);
    }
    chip.append(lead);
  }

  chip.append(createCheckIcon());
  const name = document.createElement('span');
  name.textContent = collection.name;
  chip.append(name);

  chip.addEventListener('click', () => {
    const selected = !session.selected.has(collection.id);
    if (selected) {
      session.selected.add(collection.id);
    } else {
      session.selected.delete(collection.id);
    }
    chip.setAttribute('aria-pressed', String(selected));
  });
  return chip;
}

/**
 * Small check mark that slides in on selected chips.
 *
 * @returns {SVGSVGElement} The icon.
 */
function createCheckIcon() {
  const svgNs = 'http://www.w3.org/2000/svg';
  const svg = document.createElementNS(svgNs, 'svg');
  svg.setAttribute('viewBox', '0 0 24 24');
  svg.setAttribute('fill', 'none');
  svg.setAttribute('stroke', 'currentColor');
  svg.setAttribute('stroke-width', '3');
  svg.setAttribute('stroke-linecap', 'round');
  svg.setAttribute('stroke-linejoin', 'round');
  svg.setAttribute('aria-hidden', 'true');
  svg.classList.add('chip-check');
  const path = document.createElementNS(svgNs, 'path');
  path.setAttribute('d', 'M5 12.5l4.5 4.5L19 7.5');
  svg.append(path);
  return svg;
}

/**
 * Maps the button to the action of the current state.
 *
 * @returns {void}
 */
function onSaveClick() {
  const state = document.body.dataset.state;
  if (state === 'idle') {
    void save(false);
  } else if (state === 'duplicate') {
    void save(true);
  } else if (state === 'error') {
    void save(session.force);
  }
}

/**
 * Saves the tab and moves to the matching result state.
 *
 * @param {boolean} force - Save even if the URL already exists.
 * @returns {Promise<void>}
 */
async function save(force) {
  if (!session.tab) {
    return;
  }
  session.force = force;
  setState('saving');
  announce(t('popup_saving'));

  // Keeps the progress state visible long enough to read as a transition even when
  // the server answers instantly; collapses to ~0 with reduced motion.
  const minimumVisible = delay(motionMs('--motion-slow'));
  try {
    const [result] = await Promise.all([
      saveTab(session.tab, { collectionIds: [...session.selected], force }),
      minimumVisible,
    ]);
    if (result.duplicate) {
      showStatus(t('popup_duplicate_title'), t('popup_duplicate_text'));
      setState('duplicate');
      announce(`${t('popup_duplicate_title')}. ${t('popup_duplicate_text')}`);
    } else {
      setState('success');
      announce(t('popup_saved_title'));
    }
  } catch (error) {
    await minimumVisible;
    if (isAuthError(error) || (error instanceof Error && 'code' in error && error.code === 'not_configured')) {
      await clearLogin();
      showSetup(true);
      return;
    }
    const message = describeError(error);
    showStatus(t('popup_error_title'), message);
    setState('error');
    announce(`${t('popup_error_title')}. ${message}`);
  }
}

/**
 * Sets the text of the expanding status box.
 *
 * @param {string} title - Bold first line.
 * @param {string} detail - Secondary line; hidden when empty.
 * @returns {void}
 */
function showStatus(title, detail) {
  elements.statusTitle.textContent = title;
  elements.statusDetail.textContent = detail;
}

/**
 * Speaks a state change to screen readers.
 *
 * @param {string} text - Announcement.
 * @returns {void}
 */
function announce(text) {
  elements.live.textContent = text;
}

/**
 * Opens the options page and closes the popup.
 *
 * @returns {void}
 */
function openOptions() {
  void chrome.runtime.openOptionsPage();
  window.close();
}

/**
 * Reads a duration token from CSS so JS timing follows the theme and reduced motion.
 *
 * @param {string} token - Custom property name, e.g. `--motion-slow`.
 * @returns {number} Milliseconds.
 */
function motionMs(token) {
  const raw = getComputedStyle(document.documentElement).getPropertyValue(token).trim();
  const value = Number.parseFloat(raw);
  if (Number.isNaN(value)) {
    return 0;
  }
  return raw.endsWith('ms') ? value : value * 1000;
}

/**
 * @param {number} ms - Milliseconds to wait.
 * @returns {Promise<void>} Resolves after the delay.
 */
function delay(ms) {
  return new Promise((resolve) => {
    setTimeout(resolve, ms);
  });
}

/**
 * @param {string|undefined} url - Any URL.
 * @returns {string} Hostname without a leading `www.`, or an empty string.
 */
function hostOf(url) {
  if (!url) {
    return '';
  }
  try {
    return new URL(url).hostname.replace(/^www\./, '');
  } catch {
    return '';
  }
}

/**
 * @param {string} id - Element id.
 * @returns {HTMLElement} The element.
 * @throws {Error} If the markup and script are out of sync.
 */
function byId(id) {
  const element = document.getElementById(id);
  if (!element) {
    throw new Error(`Missing element #${id}`);
  }
  return element;
}

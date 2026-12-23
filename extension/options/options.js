/**
 * Options page: server address with a live connection check, login/logout and
 * the keyboard shortcut.
 */

import { ApiError, describeError, fetchHealth, login, normalizeServerUrl, revokeSession } from '../lib/api.js';
import { deviceName } from '../lib/capture.js';
import { applyI18n, t } from '../lib/i18n.js';
import { clearLogin, getSettings, onSettingsChanged, saveLogin, saveServerUrl } from '../lib/settings.js';

const SAVE_COMMAND = 'save-page';

const elements = {
  serverForm: /** @type {HTMLFormElement} */ (byId('server-form')),
  serverUrl: /** @type {HTMLInputElement} */ (byId('server-url')),
  serverTest: /** @type {HTMLButtonElement} */ (byId('server-test')),
  connection: byId('connection'),
  connectionText: byId('connection-text'),
  loginForm: /** @type {HTMLFormElement} */ (byId('login-form')),
  username: /** @type {HTMLInputElement} */ (byId('username')),
  password: /** @type {HTMLInputElement} */ (byId('password')),
  loginMessage: byId('login-message'),
  loginButton: /** @type {HTMLButtonElement} */ (byId('login-button')),
  loginLabel: byId('login-label'),
  accountCard: byId('account-card'),
  avatar: byId('avatar'),
  accountName: byId('account-name'),
  accountDetail: byId('account-detail'),
  accountDevice: byId('account-device'),
  logoutButton: /** @type {HTMLButtonElement} */ (byId('logout-button')),
  shortcutKeys: byId('shortcut-keys'),
  shortcutButton: /** @type {HTMLButtonElement} */ (byId('shortcut-button')),
  version: byId('version'),
};

void init();

/**
 * Restores stored values, wires events and re-checks a stored server.
 *
 * @returns {Promise<void>}
 */
async function init() {
  applyI18n(document);
  // CI stamps the release number into the manifest, so this tells whether
  // an update arrived.
  elements.version.textContent = t('options_version', chrome.runtime.getManifest().version);
  elements.serverForm.addEventListener('submit', onServerSubmit);
  elements.loginForm.addEventListener('submit', onLoginSubmit);
  elements.logoutButton.addEventListener('click', onLogout);
  elements.shortcutButton.addEventListener('click', () => {
    void chrome.tabs.create({ url: 'chrome://extensions/shortcuts' });
  });
  // The popup or service worker may drop the login after a 401.
  onSettingsChanged(() => {
    void renderAccount();
  });

  const settings = await getSettings();
  if (settings.serverUrl) {
    elements.serverUrl.value = settings.serverUrl;
    void checkServer(settings.serverUrl);
  }
  await renderAccount();
  await renderShortcut();
}

/**
 * Normalises the entered URL, checks it and stores it on success.
 *
 * @param {SubmitEvent} event - Form submission.
 * @returns {Promise<void>}
 */
async function onServerSubmit(event) {
  event.preventDefault();
  let serverUrl;
  try {
    serverUrl = normalizeServerUrl(elements.serverUrl.value);
  } catch (error) {
    setConnection('error', describeError(error));
    elements.serverUrl.focus();
    return;
  }
  elements.serverUrl.value = serverUrl;
  const ok = await checkServer(serverUrl);
  if (!ok) {
    return;
  }
  const loginDropped = await saveServerUrl(serverUrl);
  await renderAccount();
  if (loginDropped) {
    showLoginMessage(t('options_server_changed'), 'info');
  }
  if (elements.accountCard.hidden) {
    elements.username.focus();
  }
}

/**
 * Calls /api/health and reflects the result in the status line.
 *
 * @param {string} serverUrl - Normalised server URL.
 * @returns {Promise<boolean>} True if a readr server answered.
 */
async function checkServer(serverUrl) {
  setConnection('checking', t('options_status_checking'));
  elements.serverTest.disabled = true;
  elements.serverTest.classList.add('is-busy');
  try {
    const health = await fetchHealth(serverUrl);
    const parts = [t('options_status_ok', [String(health.version ?? '')])];
    if (health.registrationOpen) {
      parts.push(t('options_status_registration'));
    }
    setConnection('ok', parts.join(' · '));
    return true;
  } catch (error) {
    setConnection('error', describeError(error));
    return false;
  } finally {
    elements.serverTest.disabled = false;
    elements.serverTest.classList.remove('is-busy');
  }
}

/**
 * @param {'idle'|'checking'|'ok'|'error'} status - Connection state.
 * @param {string} text - Status line text.
 * @returns {void}
 */
function setConnection(status, text) {
  elements.connection.dataset.status = status;
  // A fresh node replays the entrance animation for every new message.
  const next = /** @type {HTMLElement} */ (elements.connectionText.cloneNode(false));
  next.removeAttribute('data-i18n');
  next.textContent = text;
  elements.connectionText.replaceWith(next);
  elements.connectionText = next;
}

/**
 * Logs in with the form values and stores the session.
 *
 * @param {SubmitEvent} event - Form submission.
 * @returns {Promise<void>}
 */
async function onLoginSubmit(event) {
  event.preventDefault();
  const settings = await getSettings();
  if (!settings.serverUrl) {
    showLoginMessage(t('options_need_server'), 'error');
    elements.serverUrl.focus();
    return;
  }
  const username = elements.username.value.trim();
  const password = elements.password.value;
  if (!username || !password) {
    showLoginMessage(describeError(new ApiError(0, 'missing_fields')), 'error');
    return;
  }

  setLoginBusy(true);
  showLoginMessage('', 'error');
  try {
    const name = await deviceName();
    const result = await login(settings.serverUrl, username, password, name);
    await saveLogin({ ...result, deviceName: name });
    elements.password.value = '';
    await renderAccount();
    elements.logoutButton.focus();
  } catch (error) {
    showLoginMessage(describeError(error), 'error');
    elements.password.select();
  } finally {
    setLoginBusy(false);
  }
}

/**
 * Revokes this browser's session (best effort) and forgets the token.
 *
 * @returns {Promise<void>}
 */
async function onLogout() {
  const settings = await getSettings();
  elements.logoutButton.disabled = true;
  if (settings.serverUrl && settings.token && settings.sessionId) {
    try {
      await revokeSession(settings.serverUrl, settings.token, settings.sessionId);
    } catch {
      // Offline or already revoked: forgetting the token locally is what matters.
    }
  }
  await clearLogin();
  elements.logoutButton.disabled = false;
  await renderAccount();
  elements.username.focus();
}

/**
 * Shows either the login form or the logged-in account card.
 *
 * @returns {Promise<void>}
 */
async function renderAccount() {
  const settings = await getSettings();
  const loggedIn = Boolean(settings.token && settings.user);
  elements.loginForm.hidden = loggedIn;
  elements.accountCard.hidden = !loggedIn;
  elements.loginButton.disabled = !settings.serverUrl;
  if (!settings.serverUrl && !loggedIn) {
    showLoginMessage(t('options_need_server'), 'info');
  } else if (elements.loginMessage.dataset.tone === 'info' && elements.loginMessage.textContent === t('options_need_server')) {
    showLoginMessage('', 'info');
  }
  if (!loggedIn || !settings.user) {
    return;
  }
  const user = settings.user;
  const display = user.displayName || user.username;
  elements.avatar.textContent = display.charAt(0).toUpperCase();
  elements.accountName.textContent = display;
  const server = settings.serverUrl ? new URL(settings.serverUrl).host : '';
  elements.accountDetail.textContent = server ? `@${user.username} · ${server}` : `@${user.username}`;
  elements.accountDevice.textContent = settings.deviceName ? t('options_device', [settings.deviceName]) : '';
}

/**
 * @param {string} text - Message; empty hides the line.
 * @param {'error'|'info'} tone - Visual tone.
 * @returns {void}
 */
function showLoginMessage(text, tone) {
  elements.loginMessage.textContent = text;
  elements.loginMessage.dataset.tone = tone;
  elements.loginMessage.hidden = !text;
}

/**
 * @param {boolean} busy - Whether a login request is running.
 * @returns {void}
 */
function setLoginBusy(busy) {
  elements.loginButton.disabled = busy;
  elements.loginButton.classList.toggle('is-busy', busy);
  elements.loginLabel.textContent = t(busy ? 'options_logging_in' : 'options_login');
}

/**
 * Renders the currently assigned shortcut as keycaps.
 *
 * @returns {Promise<void>}
 */
async function renderShortcut() {
  const commands = await chrome.commands.getAll();
  const shortcut = commands.find((command) => command.name === SAVE_COMMAND)?.shortcut;
  if (!shortcut) {
    elements.shortcutKeys.textContent = t('options_shortcut_none');
    return;
  }
  // macOS reports symbols without separators (⌥⇧S), other platforms use "Alt+Shift+S".
  const keys = shortcut.includes('+') ? shortcut.split('+') : [...shortcut];
  elements.shortcutKeys.replaceChildren(
    ...keys.map((key) => {
      const kbd = document.createElement('kbd');
      kbd.textContent = key;
      return kbd;
    }),
  );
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

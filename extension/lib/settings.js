/**
 * Persistent extension settings in chrome.storage.local.
 *
 * storage.local (not sync) on purpose: the token is a device credential and must
 * not travel to other browsers signed into the same Google account.
 */

/**
 * @typedef {object} ReadrUser
 * @property {string} id
 * @property {string} username
 * @property {string} displayName
 * @property {boolean} isAdmin
 * @property {number} createdAt
 */

/**
 * @typedef {object} Settings
 * @property {string|null} serverUrl - Normalised server origin plus optional base path, no trailing slash.
 * @property {string|null} token - Bearer token of this browser's session.
 * @property {string|null} sessionId - Server-side session id, used to revoke on logout.
 * @property {ReadrUser|null} user - Account the token belongs to.
 * @property {string|null} deviceName - Name this browser registered under.
 */

const KEYS = ['serverUrl', 'token', 'sessionId', 'user', 'deviceName'];

/**
 * Reads all settings, filling missing values with `null`.
 *
 * @returns {Promise<Settings>} The stored settings.
 */
export async function getSettings() {
  const stored = await chrome.storage.local.get(KEYS);
  return {
    serverUrl: stored.serverUrl ?? null,
    token: stored.token ?? null,
    sessionId: stored.sessionId ?? null,
    user: stored.user ?? null,
    deviceName: stored.deviceName ?? null,
  };
}

/**
 * Tells whether the extension can talk to a server on behalf of a user.
 *
 * @param {Settings} settings - Settings as returned by {@link getSettings}.
 * @returns {boolean} True when both a server URL and a token are present.
 */
export function isConfigured(settings) {
  return Boolean(settings.serverUrl && settings.token);
}

/**
 * Stores a new server URL. Changing the server drops the login, because a token
 * is only valid on the server that issued it.
 *
 * @param {string} serverUrl - Already normalised server URL.
 * @returns {Promise<boolean>} True if the URL differed from the stored one and the login was cleared.
 */
export async function saveServerUrl(serverUrl) {
  const current = await getSettings();
  if (current.serverUrl === serverUrl) {
    return false;
  }
  await chrome.storage.local.set({ serverUrl });
  if (current.token) {
    await clearLogin();
    return true;
  }
  return false;
}

/**
 * Stores the result of a successful login.
 *
 * @param {{ token: string, sessionId: string, user: ReadrUser, deviceName: string }} login - Login data.
 * @returns {Promise<void>}
 */
export async function saveLogin(login) {
  await chrome.storage.local.set({
    token: login.token,
    sessionId: login.sessionId,
    user: login.user,
    deviceName: login.deviceName,
  });
}

/**
 * Forgets the login but keeps the server URL.
 *
 * @returns {Promise<void>}
 */
export async function clearLogin() {
  await chrome.storage.local.remove(['token', 'sessionId', 'user', 'deviceName']);
}

/**
 * Subscribes to settings changes made by any extension page or the service worker.
 *
 * @param {() => void} listener - Called after any relevant key changed.
 * @returns {() => void} Function that removes the listener.
 */
export function onSettingsChanged(listener) {
  /**
   * @param {Record<string, chrome.storage.StorageChange>} changes
   * @param {string} area
   */
  const handler = (changes, area) => {
    if (area === 'local' && KEYS.some((key) => key in changes)) {
      listener();
    }
  };
  chrome.storage.onChanged.addListener(handler);
  return () => chrome.storage.onChanged.removeListener(handler);
}

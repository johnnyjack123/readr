/**
 * Origins of browser extensions. A web page cannot send one, so an extension (readr's
 * clipper among them) may call the API without being listed; its requests still need a
 * token like any other.
 */
const EXTENSION_ORIGIN = /^(chrome|moz|safari-web)-extension:\/\/[0-9a-z-]+$/;

/**
 * Which browser origins may read API responses and reach a server on the home network
 * (CORS and Private Network Access). The server's own web app needs no entry: it is the
 * same origin. Everything else (any website a user happens to open) gets no CORS headers,
 * so it can neither read answers nor send JSON to the login, which needs a preflight.
 *
 * @param listed - Extra web origins from `CORS_ORIGINS`, e.g. a web app hosted elsewhere.
 * @returns A check for the request's `Origin` header.
 */
export function corsAllows(listed: readonly string[]): (origin: string | undefined) => boolean {
  const origins = new Set(listed);
  return (origin) => origin !== undefined && (origins.has(origin) || EXTENSION_ORIGIN.test(origin));
}

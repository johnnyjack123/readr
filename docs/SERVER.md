# readr server – implementation notes

Complements [SYNC.md](SYNC.md) (the binding protocol) with behaviour SYNC.md leaves open.
Code: `server/src`. Operator docs (German): `server/README.md`.

## Sync

- Clocks are validated strictly against `^\d{15}:\d{5}:[0-9a-z]{8}$` (15-digit millis as in
  the normative text of §2; the "illustrative" example there has 18 digits and is rejected).
  Every field needs exactly one clock and vice versa; violations reject the whole push with
  400 `invalid_change` before anything is written, so the client can retry unchanged.
- A push is one SQLite transaction. Conflict records are written right after the record
  that caused them, so they always arrive in the same or a later page.
- A cursor greater than the user's current sequence (server restored from an older backup)
  is treated as 0: the client receives everything again and merges idempotently.
- `limit` defaults to 1000, maximum 5000. Request body limit 64 MB.
- A missing `base` entry for a conflict-tracked field counts as `null`, so it conflicts
  with any stored clock if the values differ. Clients should always send `base`.
- HLC counter overflow (> 99999 in one ms) carries into the next millisecond.
- The server's last clock is persisted (`meta.hlc`) and restored on start.

## Server-written fields

The server writes with node `00server`:

- `book` records created by `POST /api/articles` (all fields).
- `book.textLayerHash` when OCR finishes (also for books synced later with the same
  `fileHash`).
- `book.col.<id>: true` when an article is saved again as a duplicate with
  `collectionIds` (the user picked collections in the extension).
- `conflict` records.

## Articles

- `sourceUrl` is normalised: fragment removed, tracking parameters (`utm_*`, `fbclid`,
  `gclid`, …) removed. Duplicate detection compares normalised URLs.
- Status 201 for a new book, 200 with `duplicate: true` for an existing one.
- If the server fetches the URL itself and it is a PDF (MIME type or `%PDF-`), it stores
  the PDF and creates a `book` with `format: "pdf"` instead of an article (OCR and search
  indexing then start automatically). Chrome's PDF viewer cannot be scripted, so the
  extension sends only the URL for PDF tabs.
- `language` is `null` when unknown (the EPUB itself says `und`).
- EPUB layout: `OEBPS/article.xhtml` is the only spine item (section 0); it starts with an
  `<h1 class="title">` and a `<p class="meta">` line, then `<div class="content">`.
- Errors: 400 `invalid_url`, 422 `fetch_failed` / `blocked_address` / `unsupported_content` /
  `extraction_failed`, 413 `too_large`, 429 `rate_limited` while 8 saves wait for one of the
  two pipeline slots (each waiting save holds its request body).

## Server-side fetching (SSRF protection)

Saving an article with only a URL makes the server fetch that URL; every article (also with
`html`) makes it download the images. Both go through one guarded client:

- Only `http:` and `https:`. The host is resolved first; the request is refused if **any**
  resolved address is loopback (`127/8`, `::1`), private (`10/8`, `172.16/12`, `192.168/16`),
  carrier-grade NAT (`100.64/10`), link-local (`169.254/16` incl. cloud metadata,
  `fe80::/10`), unique-local (`fc00::/7`), unspecified (`0/8`, `::`), multicast (`224/4`,
  `ff00::/8`), reserved/broadcast (`240/4`), `192.0.0/24`, benchmarking (`198.18/15`) or a
  documentation range (`192.0.2/24`, `198.51.100/24`, `203.0.113/24`, `2001:db8::/32`,
  `3fff::/20`). IPv6 outside global unicast `2000::/3` and the IETF block `2001::/23`
  (Teredo etc.) are refused too. IPv4-mapped (`::ffff:a.b.c.d`), NAT64 (`64:ff9b::/96`) and
  6to4 (`2002::/16`) addresses are judged by the IPv4 address they embed.
- Literal IP hosts are checked the same way, in every notation the URL parser accepts
  (`http://2130706433/`, `http://0x7f.1/`, `http://[::ffff:7f00:1]/` …).
- The TCP connection is pinned to the addresses that passed the check (custom `lookup` on
  `node:http`/`node:https`, one fresh agent per request), so DNS rebinding between check
  and connect cannot change the target.
- Redirects are followed manually, at most 5; every hop is checked again. Too many
  redirects or a redirect to another scheme → `fetch_failed`.
- Limits: page 60 s / 10 MB (PDF by URL: `MAX_UPLOAD_MB`, max 200 MB), image 15 s / 8 MB.
  The timeout covers all hops; the size limit counts decompressed bytes (`gzip`, `deflate`,
  `br` are decoded). Only a body that is a PDF (by `Content-Type` or its first bytes) may
  use the PDF limit; anything else stops at 10 MB while it is read.
- A blocked page answers **422 `blocked_address`**. A blocked image is skipped silently like
  any failed image; the article itself is saved.
- `FETCH_ALLOW_PRIVATE=true` switches the check off (intranet wikis, LAN-only setups).

## Files

- **File guard:** every file access (reads included) goes through
  [fsguard](https://github.com/johnnyjack123/fsguard) 1.0.0, configured in
  `src/util/guard.ts`. It allows only these roots, each with the permissions it needs:
  - `DATA_DIR`: read, create, modify (the database and the JWT secret);
  - `DATA_DIR/users`: read, create, delete (blobs never change);
  - `DATA_DIR/tmp`: read-write (uploads, conversions, OCR);
  - `STATIC_DIR`: read-only.
  `.git`, `.env*`, `*.key` and `*.pem` are denied everywhere. Work directories carry
  fsguard's ownership marker and are deleted only with it; deleting a user's files stops
  if the folder holds clearly more than the `files` table records. Tools that open files
  themselves (SQLite, pdftotext, tesseract, the converters, yauzl, `@fastify/static`) get
  only paths the guard checked first.
- **Enforcement:** `npm run lint` runs fsguard's ESLint rules (`fsguard.eslint.config.mjs`);
  CI also runs fsguard's bypass scanner. `test/guard.test.ts` runs fsguard's confinement
  catalogue (`assertConfined`) against the server's roots.
- `PUT` answers 201 (new) or 200 (already stored); body `{ hash, size, mime, name }`.
- MIME type: `X-Content-Type`, else `Content-Type` unless it is
  `application/octet-stream`. Uploads without a MIME type are sniffed for `%PDF-` so OCR
  still starts.
- `GET` sends `Content-Disposition: inline; filename*=…` when a name is known, honours
  `If-None-Match` (304) and `If-Range`. Multi-range requests get the whole file (200).

## OCR

- Job states: `queued`, `running`, `done`, `not_needed`, plus **`failed`** (with an
  `error` string in `GET /api/ocr/:hash`). `POST /api/ocr` re-queues failed jobs even
  without `force`.
- `GET /api/ocr/:hash` returns 404 `not_found` when no job exists (or
  `{ status: "unavailable" }` if OCR tools are missing).
- Native text detection runs `pdftotext` once per document and splits on form feeds
  (identical to `-f N -l N` per page, without one process per page). It reads the text from
  stdout and stops pdftotext past 64 MiB, since a small PDF can hold far more text.
- A job fails without recognising anything when more than 2000 pages need OCR; jobs run
  one at a time and would otherwise hold the queue for days.
- A page whose recognition fails gets `lines: []`; the job only fails if every scanned
  page fails.
- `POST /api/ocr` answers 400 `not_pdf` for non-PDF files, 404 `file_not_found` if not
  uploaded.

## Search

- `rank` is the raw FTS5 `bm25()` value: **lower (more negative) is better**, the same
  scale as FTS5's own `rank` column in the app's local index.
- The query is tokenised into quoted phrases (AND), the last word matches as prefix.
  `unicode61 remove_diacritics 2` folds `ü`→`u` but does not map `ß`→`ss`.
- Units: PDF → `page` (1-based); EPUB/article/mobi-conversion → `section` = spine index;
  TXT/MD/HTML → one unit with `section: 0` (no finer offset is available).
- A book is (re)indexed when `format`, `fileHash`, `convertedHash`/`convertedFormat` or
  `textLayerHash` changes, or when a referenced file is uploaded later. Deleted books are
  removed from the index immediately.

## Conversion

- 404 `file_not_found`, 400 `unsupported_format`, 422 `converter_unavailable` /
  `conversion_failed`. Results are cached per source hash; concurrent identical requests
  share one run; one conversion runs at a time.
- Archives are listed first (`lsar -j`, or `7z l -slt`) and refused with
  `conversion_failed` above 20,000 entries or 4 GiB unpacked, or when a file does not state
  its size; unar is only used where lsar is installed too (both come in Debian's `unar`).
- CBZ pages are renamed `0001.ext`, `0002.ext`, … in natural order of their original paths;
  `ComicInfo.xml` is kept.

## Auth

- Tokens (HS256) carry no `exp` claim; they are bound to a session row, which is the source
  of truth. `lastSeenAt` is updated at most once a minute.
- **Sliding session expiry:** a session whose `lastSeenAt` is older than `SESSION_TTL_DAYS`
  (default 180) is revoked on its next request, which gets **401 `session_expired`**. From
  then on the token gets 401 `session_revoked`, like every revoked session. Expired sessions
  no longer appear in `GET /api/auth/sessions`. Any authenticated request (e.g. a sync)
  keeps a session alive.
- `POST /api/auth/register` also accepts an optional `deviceName` and returns `sessionId`.
- `POST /api/auth/password` `{ currentPassword, newPassword }` → `{ ok: true }`.
  - Wrong `currentPassword` → 401 `invalid_credentials`.
  - `newPassword` follows the registration policy (8–1024 characters) → else 400
    `invalid_request`.
  - Revokes all **other** sessions of the user; the calling session stays valid.
- Login, register and password change are rate limited to 10 requests per minute per IP
  → 429 `rate_limited`. After 10 wrong passwords for one username within 15 minutes, login
  for that username answers 429 `rate_limited` with `Retry-After` until the 15 minutes
  are up. Register answers 403 `registration_closed` before hashing anything.
- `user` in every response is `{ id, username, displayName, isAdmin, createdAt }`.
- Error codes: 401 `unauthorized` / `session_revoked` / `session_expired` /
  `invalid_credentials`, 403 `registration_closed`, 409 `username_taken`,
  400 `invalid_request`, 429 `rate_limited`.

## Admin user management

Every route needs an authenticated user with `isAdmin: true`; other users get
**403 `forbidden`**, requests without a valid token 401 as usual. The same rules apply to
the CLI below.

- `GET /api/admin/users` →
  `{ users: [{ id, username, displayName, isAdmin, createdAt, lastSeenAt, sessionCount, storageBytes }] }`,
  sorted by username (case-insensitive).
  - `lastSeenAt`: latest `lastSeenAt` of the user's active sessions, `null` without any.
  - `sessionCount`: active sessions (not revoked, not expired).
  - `storageBytes`: sum of the user's stored files (uploads, articles, covers, conversions,
    OCR text layers).
- `POST /api/admin/users` `{ username, password, displayName?, isAdmin? }` → **201**
  `{ user }`. Works regardless of `ALLOW_REGISTRATION`. Same validation as registration
  (400 `invalid_request`), 409 `username_taken`. `displayName` defaults to the username,
  `isAdmin` to false.
- `PATCH /api/admin/users/:id` with any of `{ displayName?, isAdmin?, password? }` →
  `{ user }`.
  - A blank `displayName` resets it to the username.
  - Setting `password` revokes **all** sessions of that user (also the caller's, if they
    change their own password this way; use `POST /api/auth/password` for that).
  - Removing admin rights from the last admin → 409 `last_admin`. Demoting yourself is
    allowed while another admin exists.
  - Unknown id → 404 `not_found`.
- `DELETE /api/admin/users/:id` → `{ ok: true }`.
  - Deletes the user and all of their data: records, sessions, file rows, conversion and
    OCR jobs, search index rows, and the blobs in `DATA_DIR/users/<id>/` (blobs are
    stored per user, so no other account references them).
  - Deleting yourself → 409 `cannot_delete_self`; the last admin → 409 `last_admin`;
    unknown id → 404 `not_found`.
- `GET /api/admin/settings` → `{ registrationOpen }`.
- `PATCH /api/admin/settings` `{ registrationOpen?: boolean }` → the settings after the
  change. Stored in the `meta` table (`registration_open`); it survives restarts and wins
  over `ALLOW_REGISTRATION`, which is only the value until an admin sets one.
- Error codes: 401, 403 `forbidden`, 404 `not_found`, 409 `username_taken` /
  `last_admin` / `cannot_delete_self`, 400 `invalid_request`.

### First admin

Before it listens, a server without any account creates an admin named `ADMIN_USERNAME`
(default `admin`, display name "Admin"). Its password is `ADMIN_PASSWORD`, or, when that is
empty, 16 random characters (no look-alikes such as `l`/`1`/`O`/`0`) that are logged once at
`warn` level. So no stranger can claim a fresh server by registering first. Servers that
already have accounts are left alone.

### Admin CLI

`dist/cli.js` works directly on the database in `DATA_DIR`, without HTTP, so it also helps
when nobody can sign in. It is safe to run while the server is running (SQLite WAL).

```
readr-admin user list
readr-admin user add <username> [--admin] [--display-name <name>] [--password-stdin]
readr-admin user passwd <username> [--password-stdin]
readr-admin user delete <username> [--yes]
readr-admin user admin <username> on|off
readr-admin registration [open|closed]
```

- Docker: `docker compose exec readr readr-admin user add alice --admin`
  (`readr-admin` is a wrapper on `PATH` for `node /app/dist/cli.js`).
  Without Docker: `npm run admin -- user list` or `node dist/cli.js user list`.
- Passwords: with `--password-stdin` the first line of stdin
  (`echo 'secret pw' | docker compose exec -T readr readr-admin user passwd alice --password-stdin`);
  otherwise prompted twice without echo, which needs a terminal.
- `user delete` asks to type the username when stdin is a terminal; `--yes` skips that.
- `user passwd` signs out all devices of the user. The first account created while no admin
  exists always becomes admin.
- `registration` prints whether self-registration is open; `open` / `closed` set it like the
  admin API does. A running server sees the change with the next request.
- Exit codes: `0` success, `1` failure (unknown user, name taken, last admin, invalid
  password, no database), `2` usage error. Messages go to stderr.
- The CLI refuses to run when `DATA_DIR/readr.db` does not exist, so a wrong `DATA_DIR`
  never creates a second, empty database.

## CORS

Allowed origins: browser extensions (`chrome-extension://`, `moz-extension://`,
`safari-web-extension://`; a web page cannot send such an `Origin`) and those in
`CORS_ORIGINS`. The server's own web app is the same origin and needs no CORS. Any other
origin gets no CORS headers: its page can neither read answers nor send the JSON requests
that need a preflight (login, register), so a website a user opens cannot reach a server in
the home network through their browser. Allowed origins get methods
`GET HEAD POST PUT PATCH DELETE`, the headers from §7, exposed `Content-Range`,
`Content-Length`, `Content-Disposition`, `ETag`, `Accept-Ranges`, and
`Access-Control-Allow-Private-Network: true` on preflights that ask for Private Network
Access.

## Security headers

Every response carries `X-Content-Type-Options: nosniff`, `Referrer-Policy: no-referrer`,
`X-Frame-Options: DENY` and, unless the route sets its own,
`Content-Security-Policy: frame-ancestors 'none'; object-src 'none'; base-uri 'self'; form-action 'self'`.
Stored files (`GET /api/files/:hash`) get `Content-Security-Policy: default-src 'none'; sandbox`:
their MIME type is whatever the uploader said, so a browser that opens one must run nothing.
Images fetched for articles send the article's origin as `Referer` to other sites (the
whole URL only to the article's own site, nothing from https to http).

## Container

- The entrypoint starts as root only to give `DATA_DIR` to `READR_UID:READR_GID`, sets
  `umask 077` (everything the server writes is private to it) and switches to that user
  with `setpriv --no-new-privs`.
- `docker-compose.yml` adds `no-new-privileges`, drops every capability but the five the
  entrypoint needs (`CHOWN`, `DAC_READ_SEARCH` to walk private folders, `SETUID`/`SETGID`
  to switch, `KILL` so tini can pass `docker stop` on to the server user), and limits
  memory (`READR_MEMORY`, default `2g`) and processes (512).
  `.github/scripts/image-start-test.sh` runs the image exactly so in CI: first start on a
  root-owned folder, file modes, headers, a clean stop within the timeout, a second start.
- `image-refresh.yml` rebuilds the latest release's image every Monday without cache and
  re-tags `<version>` and `latest` (unless a newer release appeared meanwhile).

## Web app

When `STATIC_DIR/index.html` exists at start-up, the directory is served under `/`:

- API routes (`/api/…`) always win; unknown API paths answer 404 JSON.
- Other `GET`/`HEAD` paths that match no file get `index.html` with
  `Cache-Control: no-cache` (client-side routing of the Flutter web build).
- Without `index.html` (e.g. an image built without the web app) static serving stays off
  and the server starts normally.
- The Docker image copies `server/web-dist/` (filled by CI with
  `flutter build web --no-web-resources-cdn`, so CanvasKit comes from the server, not from
  Google's CDN) to `/app/web` and sets `STATIC_DIR=/app/web`.

## Configuration

| Variable | Default | Meaning |
|---|---|---|
| `PORT` | `8080` | TCP port |
| `HOST` | `0.0.0.0` | Interface to bind |
| `DATA_DIR` | `./data` (Docker: `/data`) | Database, files, generated JWT secret |
| `JWT_SECRET` | generated | Token signing key; empty → random, stored in `DATA_DIR/jwt-secret`. At least 32 characters when set, or the server refuses to start. Changing it signs out all devices. |
| `ADMIN_USERNAME` | `admin` | Name of the admin created on the first start |
| `ADMIN_PASSWORD` | – | Its password; empty → random, written to the log once |
| `ALLOW_REGISTRATION` | `false` | Let anyone register, until an admin opens or closes registration at runtime |
| `MAX_UPLOAD_MB` | `500` | Upload limit per file |
| `STATIC_DIR` | – (Docker: `/app/web`) | Flutter web build served under `/` |
| `LOG_LEVEL` | `info` | `fatal` … `trace`, `silent` |
| `OCR_LANGS` | `deu+eng` | Tesseract languages |
| `TRUST_PROXY` | `false` | Whose `X-Forwarded-For` to believe: `true` = the one proxy in front (only safe when nothing else reaches the port), a number of proxies in a row, or the proxies' IPs/CIDR ranges (`loopback`, `linklocal`, `uniquelocal` too), comma-separated |
| `SESSION_TTL_DAYS` | `180` | Days without any request after which a device is signed out (positive integer) |
| `FETCH_ALLOW_PRIVATE` | `false` | Let article/image fetches reach private and reserved addresses |
| `CORS_ORIGINS` | – | Web origins besides the server's own that may call the API from a browser, comma-separated (see CORS) |

## Known limitations

- **No self-service account deletion or password reset:** a user who forgot their
  password needs an admin (`PATCH /api/admin/users/:id` or `readr-admin user passwd`).
  Accounts can only be deleted, not disabled.
- **Brute-force protection is in memory:** 10 login/register/password requests per minute
  per IP, and 10 wrong passwords per account within 15 minutes (then 429 `rate_limited`
  with `Retry-After` until the 15 minutes are up; unknown usernames count the same). Both
  reset on restart. Someone who knows a username can keep that account from signing in
  new devices, but not sign out the ones it has. There is no second factor. Behind a
  reverse proxy, set `TRUST_PROXY` or all clients share one IP limit.
- **Password policy is length only** (8–1024 characters).
- **Server-side fetches may still reach any port of a public host.** Only the address is
  checked. With `FETCH_ALLOW_PRIVATE=true` there is no SSRF protection at all.
- **Session expiry is checked on use:** an idle session's row stays unrevoked until its
  token is used again (that request revokes it). It is hidden from session lists and admin
  counts as soon as it is past the TTL.

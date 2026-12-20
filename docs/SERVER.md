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
- Errors: 400 `invalid_url`, 422 `fetch_failed` / `unsupported_content` /
  `extraction_failed`, 413 `too_large`.

## Files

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
  (identical to `-f N -l N` per page, without one process per page).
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
- CBZ pages are renamed `0001.ext`, `0002.ext`, … in natural order of their original paths;
  `ComicInfo.xml` is kept.

## Auth

- Tokens (HS256) have no expiry; they are bound to a session row and stop working when the
  session is revoked. `lastSeenAt` is updated at most once a minute.
- `POST /api/auth/register` also accepts an optional `deviceName` and returns `sessionId`.
- Login and register are rate limited to 10 requests per minute per IP.
- Error codes: 401 `unauthorized` / `session_revoked` / `invalid_credentials`,
  403 `registration_closed`, 409 `username_taken`, 400 `invalid_request`.

## CORS

Any origin, the headers from §7, exposed `Content-Range`, `Content-Length`,
`Content-Disposition`, `ETag`, `Accept-Ranges`. Preflights asking for Private Network
Access get `Access-Control-Allow-Private-Network: true`, so the extension can reach a server
on the LAN.

## Known limitations

- **No admin user management:** there is no API to list, disable or delete users. The first account is created while `ALLOW_REGISTRATION` is true or no user exists.
- **Session tokens do not expire:** a device stays signed in until its session is revoked (*Profil › Geräte* in the app).
- **Server-side fetch (SSRF):** `POST /api/articles` with only a URL makes the server fetch that URL, and its images, without blocking private address ranges. A signed-in user can therefore make the server request internal hosts. Restrict registration to trusted users, or put the server in a network segment without sensitive internal services.

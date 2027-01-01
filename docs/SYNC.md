# readr – Sync & Server Protocol

This document is the contract between the Flutter app (`app/`), the server (`server/`)
and the Chrome extension (`extension/`). Change it first, then the implementations.

## 1. Principles

- **Offline first.** Every device keeps a full local copy of the metadata it needs and
  works without a server. The server is a relay and a file store, never a requirement.
- **State-based merge, no locking.** Every record is a *last-writer-wins map*: each field
  carries its own clock. Merging two copies of a record takes, field by field, the value
  with the greater clock. Merging is commutative, associative and idempotent, so the
  order in which devices sync never matters.
- **Small records.** Things that change independently are separate records (each ink
  stroke, highlight, text box and bookmark is its own record). Concurrent edits on two
  devices therefore almost never touch the same field.
- **Collection membership** is stored as one field per collection on the book
  (`col.<collectionId>: true|false`), so adding a book to two collections on two
  offline devices keeps both.
- **True conflicts** (the same free-text field edited on two devices since they last
  synced) are detected by the server and surfaced to the user, see §6.

## 2. Hybrid logical clock (HLC)

A clock is a fixed-width string that sorts lexicographically in causal order:

```
<millis:15 digits, zero padded>:<counter:5 digits, zero padded>:<node:8 chars>
e.g. 001766236800000:00000:ab12cd34   (15 digits of millis, 5 of counter, 8 of node)
```

- `millis` = Unix epoch milliseconds, zero padded to 15 digits.
- `counter` = 0–99999, zero padded to 5 digits.
- `node` = 8 lowercase hex chars. Each device generates a random node id once. The
  server uses the fixed node id `00server`.

Rules (standard HLC):

- `now()`: `ms = max(wallClock, last.ms)`; if `ms == last.ms` then `counter = last.counter + 1`
  else `counter = 0`.
- `receive(remote)`: `ms = max(wallClock, last.ms, remote.ms)`; counter is
  `max(last.counter, remote.counter) + 1` if all three ms are equal, `last.counter + 1`
  if `ms == last.ms`, `remote.counter + 1` if `ms == remote.ms`, else `0`.
- Comparison is plain string comparison. A missing clock compares as the empty string
  (older than everything).
- A counter past 99999 carries into the next millisecond (`ms + 1`, counter 0), so a clock
  keeps its width and order.
- `receive()` never moves a clock more than 24 h past its own wall clock: a remote clock
  beyond that counts as `wallClock + 24 h` with counter 0. The server refuses a push whose
  clocks are more than 24 h ahead of its wall clock (400 `invalid_change`), so one account
  cannot move the server's clock, which stamps the fields it writes for every account.

## 3. Records

```jsonc
{
  "type": "book",                 // record type, see §4
  "id": "0b6c…",                  // UUID v4 (or a deterministic id, see progress)
  "fields": { "title": "Dune", "deleted": false, "col.7f3a…": true },
  "clocks": { "title": "<hlc>", "deleted": "<hlc>", "col.7f3a…": "<hlc>" }
}
```

- `fields` is a flat JSON object. Values are JSON (string, number, bool, null, array,
  object). Arrays/objects are treated as one opaque value (whole-value LWW).
- Every key in `fields` has a clock in `clocks` and vice versa.
- **Deletion** is the regular field `deleted: true` (a tombstone). Records are never
  physically removed by sync. A later `deleted: false` restores a record.
- Dotted keys (`col.<id>`) are ordinary fields; the dot only has meaning to the app.

### Merge (identical on app and server)

```
merge(a, b):
  for key in union(a.clocks.keys, b.clocks.keys):
    if (b.clocks[key] ?? "") > (a.clocks[key] ?? ""): take b.fields[key], b.clocks[key]
    else: keep a
```

## 4. Record types and fields

All timestamps in fields are epoch milliseconds (number). All `bookId` values are book
record ids.

| type | id | fields |
|---|---|---|
| `book` | uuid | `title`, `author`, `format` (`pdf` `epub` `html` `article` `txt` `md` `cbz` `cbr` `mobi` `azw3`), `fileHash` (sha256 hex of the original file), `fileName`, `fileSize`, `mime`, `coverHash`, `pageCount` (real for pdf/cbz, estimated for reflowable), `charCount`, `wordCount`, `publishedDate` (free string, e.g. `2021-03-04` or `1997`), `publisher`, `language`, `description`, `subjects` (string[]), `sourceUrl`, `siteName`, `addedAt`, `favorite` (bool), `finishedAt` (ms or null), `convertedHash` + `convertedFormat` (readable conversion of mobi/azw3/cbr), `textLayerHash` (OCR text layer, see §7), `col.<collectionId>` (bool), `deleted` |
| `collection` | uuid | `name`, `color` (`#rrggbb` or null = theme default), `emoji`, `sort` (number), `createdAt`, `deleted` |
| `bookmark` | uuid | `bookId`, `locator` (object, see §5), `percent` (0..1), `page` (1-based, display only), `label`, `createdAt`, `deleted` |
| `annotation` | uuid | `bookId`, `kind` (`ink` `highlight` `textbox` `note`), `locator` (object), `page` (1-based for fixed-layout docs, else null), `color` (`#rrggbbaa`), `width` (stroke width relative to page width), `tool` (`pen` `marker`), `points` (number[]: x0,y0,x1,y1… normalised 0..1 to page box), `rect` ([x,y,w,h] normalised), `text`, `fontSize` (relative to page width), `note`, `createdAt`, `deleted` |
| `progress` | `<bookId>:<deviceNode>` | `bookId`, `device` (node id), `deviceName`, `locator`, `percent`, `page`, `pageCount`, `updatedAt` |
| `session` | uuid | `bookId`, `device`, `start`, `end`, `seconds`, `pagesTurned`, `startPercent`, `endPercent` (append only) |
| `conflict` | uuid | `recordType`, `recordId`, `field`, `candidates` ([{`value`, `clock`, `device`}]), `resolved` (bool), `createdAt` |

Unknown types and unknown fields **must be stored and synced unchanged** by every
implementation (forward compatibility).

Progress is per device on purpose: devices never overwrite each other's position. The
app shows "Auf <deviceName> warst du weiter (S. 214) – dorthin springen?" when another
device's `progress.updatedAt` is newer and its `percent` differs noticeably.

## 5. Locators

A locator is a JSON object that identifies a position independent of font size or screen.

- Fixed layout (pdf, cbz): `{ "page": 12 }` (1-based) – optionally `"y": 0.42` (fraction).
- Reflowable (epub, html, article, txt, md, and PDF reflow mode):
  `{ "section": 3, "offset": 1834 }` – `section` = index of the reading section produced
  by the app's parser, `offset` = character offset of the plain text inside that section.
  Highlights use `{ "section": 3, "start": 1834, "end": 1910, "quote": "…" }`.
  For PDF reflow, `section` equals `page - 1`.

### Annotation geometry

All coordinates are normalised to the page box: 0..1, origin top-left.

| `kind` | Geometry | Notes |
|---|---|---|
| `highlight` (made on a PDF page) | `points` = rect quadruples `x,y,w,h, x,y,w,h, …`, one per marked text line; `locator` = `{ "page", "quote" }` | Snapped to the PDF text or the OCR text layer |
| `highlight` (made in a reflow view) | No `points`; `locator` = `{ "section", "start", "end", "quote" }` | Shown on the original page by searching `quote` in that page's text; reflow views do the reverse for page highlights |
| `ink` | `points` = `x0,y0,x1,y1,…`; `width` relative to page width; `tool` `pen` or `marker` | A marker stroke that misses the text stays a free `ink` stroke |
| `textbox` | `rect` = `[x,y,w,h]`, `text`, `fontSize` relative to page width | |

`color` is one of the theme-independent document inks (`DocumentInks` in the
app), stored as `#rrggbbaa`. Renderers apply their own translucency to
highlights. Deleting an annotation sets `deleted: true`, so undo works across
sync by setting it back to `false`.

## 6. Conflicts

Fields subject to conflict detection: `annotation.text`, `annotation.note`,
`bookmark.label`, `book.title`, `book.author`, `collection.name`.

When a client pushes a change it sends, per changed field, the clock it edited from
(`base`). On the server, a conflict exists when, for such a field,

- the stored record has a clock for the field, **and**
- `base[field]` differs from the stored clock (someone else changed it meanwhile), **and**
- the stored clock's node differs from the pushed clock's node (a device never conflicts
  with itself, e.g. when it retries a push whose response was lost), **and**
- the stored value differs from the pushed value.

The server then applies normal LWW **and** creates a `conflict` record holding both
candidates. The app shows conflicts ("2 Versionen") and resolves them by writing the
chosen value as a normal change plus `resolved: true` on the conflict record.

## 7. HTTP API

Base path `/api`. JSON unless noted. Auth: `Authorization: Bearer <jwt>` on everything
except `GET /api/health`, `POST /api/auth/login`, `POST /api/auth/register`.
Errors: `{ "error": "<code>", "message": "<human readable>" }` with a fitting status.
CORS: allow any origin, headers `Authorization, Content-Type, X-Content-Type, X-File-Name`.

### Health

`GET /api/health` → `{ "name": "readr", "version": "1.1.0", "release": "1.0.28" | null,
"registrationOpen": bool, "converters": { "ebook": bool, "rar": bool, "ocr": bool } }`.
`release` is the CI build the image came from (`READR_VERSION`), null outside the image.

### Auth

- `POST /api/auth/register` `{ username, password, displayName? }` → `{ token, user }`.
  Allowed when no user exists yet (first user becomes admin) or registration is open (an
  admin's runtime setting, else `ALLOW_REGISTRATION`). The server creates its first admin
  itself at start (see `docs/SERVER.md`), so the first case only happens in tests.
- `POST /api/auth/login` `{ username, password, deviceName }` → `{ token, user, sessionId }`.
- `GET /api/auth/me` → `{ user }`
- `GET /api/auth/sessions` → `{ sessions: [{ id, deviceName, createdAt, lastSeenAt, current }] }`
- `DELETE /api/auth/sessions/:id` → revoke a device.
- `POST /api/auth/password` `{ currentPassword, newPassword }` → `{ ok: true }`; signs out
  all other devices of the user (wrong current password → 401 `invalid_credentials`).
- `user` = `{ id, username, displayName, isAdmin, createdAt }`.
- Passwords: min 8 chars. Usernames: 3–32 chars `[a-zA-Z0-9._-]`.
- 401 `session_revoked` / `session_expired` (idle longer than the server's
  `SESSION_TTL_DAYS`): the device is signed out and must log in again.
- Admins only (else 403 `forbidden`): `GET` / `POST /api/admin/users`,
  `PATCH` / `DELETE /api/admin/users/:id`. Details in [SERVER.md](SERVER.md).

### Sync

`POST /api/sync`

```jsonc
// request
{
  "device": "ab12cd34",
  "cursor": 0,                       // last cursor the device received, 0 = everything
  "changes": [
    { "type": "book", "id": "…",
      "fields": { "title": "Dune" },  // only changed fields
      "clocks": { "title": "<hlc>" },
      "base":   { "title": "<hlc or null>" } }
  ],
  "limit": 1000                      // optional
}
// response
{
  "cursor": 4711,                    // pass back next time
  "changes": [ { "type", "id", "fields", "clocks" } ],   // full records, seq > cursor
  "hasMore": false,
  "serverTime": 1766236800000
}
```

- The server merges each pushed change into its stored record (§3), assigns the record a
  new per-user monotonically increasing `seq` if anything changed, and returns all
  records with `seq > cursor` ordered by `seq` (at most `limit`). The returned `cursor`
  is the `seq` of the last returned record (or the request cursor if none).
- If `hasMore`, the client repeats the call with the new cursor and no changes.
- The server advances its own HLC with every received clock (`receive`).
- Clients merge returned records idempotently, including echoes of their own changes.

`GET /api/records?type=collection` → `{ records: [...] }` (non-deleted records of a type;
convenience for the extension).

### Files (content addressed, per user)

- `POST /api/files/check` `{ hashes: [...] }` → `{ missing: [...] }`
- `HEAD /api/files/:sha256` → 200 / 404
- `PUT /api/files/:sha256` raw body (`application/octet-stream`); header
  `X-Content-Type` carries the real mime type, `X-File-Name` the original name
  (URI-encoded). The server verifies the sha256 and answers 400 `hash_mismatch` if it
  differs. Idempotent. Limit `MAX_UPLOAD_MB` (default 500).
- `GET /api/files/:sha256` → bytes, supports `Range`, sends stored `Content-Type`,
  `ETag: "<sha256>"`, `Cache-Control: private, max-age=31536000, immutable`.

### Conversion

`POST /api/convert` `{ hash, fileName }` → `{ hash, format, fileName, size, mime }`

- The source file must already be uploaded.
- `mobi`, `azw`, `azw3`, `prc`, `fb2` → `epub` with Calibre `ebook-convert`.
- `cbr`/`rar` → `cbz` (extract with `unar` or `7z`, re-zip images in natural order).
- Results are cached by source hash. 422 `converter_unavailable` if the tool is missing,
  422 `conversion_failed` on failure.

### Articles (web clipping)

`POST /api/articles` `{ url, html?, pages?: [], title?, collectionIds?: [] , force?: false }`
→ `{ record, duplicate: bool }`

`pages` (only with `html`, at most 30) holds the further pages of an article the site
splits and offers no single page for; their extracted text is appended in order. The
extension first looks for the site's single-page version (heise: `<link rel="canonical"
href="…?seite=all">`) and sends that as `html` instead.

1. If `html` is given (the extension sends the live DOM, so logged-in pages work) it is
   parsed with `url` as base URL; otherwise the server fetches `url` itself
   (browser-like `User-Agent`, 15 s timeout, 10 MB limit).
2. Mozilla Readability extracts the article; the result is sanitised to an allow list
   of tags (`p h1–h6 a em strong b i u s blockquote ul ol li pre code figure figcaption
   img br hr table thead tbody tr th td sup sub span div`) and attributes (`href`, `src`,
   `alt`, `title`, `colspan`, `rowspan`).
3. Images are downloaded (max 40, max 8 MB each, failures are skipped), downscaled to at
   most 1600 px on the long side and re-encoded (JPEG q82, PNG kept for transparency).
4. The article is packaged as a **valid EPUB 3** (single chapter `article.xhtml`, images in
   `images/`, metadata in the OPF: title, creator = byline, publisher = site name,
   date, language, `dc:source` = URL). This keeps the app on one reflowable code path and
   lets images load lazily from the zip.
5. Stored as a file (sha256), cover = lead image (`og:image` or first image, 600 px wide
   JPEG) stored as a file.
6. A `book` record is created with server clocks: `format: "article"`,
   `mime: "application/epub+zip"`, `title`, `author`, `siteName`, `sourceUrl`,
   `description` (excerpt), `publishedDate`, `language`, `wordCount`, `charCount`,
   `pageCount` (= ceil(charCount / 1800)), `fileHash`, `fileName`, `fileSize`,
   `coverHash`, `addedAt`, `favorite: false`, `deleted: false`, `col.<id>: true` per
   given collection.
7. If a non-deleted book with the same `sourceUrl` exists and `force` is not set, return it
   with `duplicate: true`.

### OCR text layers (scanned PDFs)

The original PDF is never rewritten (its hash and all annotations stay valid). Instead
the server produces a **text layer** file for PDFs whose pages lack a usable text layer.

- Trigger: automatically after a PDF is uploaded (`PUT /api/files/:hash` with mime
  `application/pdf`), plus `POST /api/ocr { hash, force?: false }` →
  `{ status: "queued" | "running" | "done" | "not_needed" | "unavailable", textLayerHash? }`
  and `GET /api/ocr/:hash` → `{ status, pagesDone, pagesTotal, textLayerHash? }`.
- Jobs are persisted (survive restarts) and run one at a time in the background.
- Per page: `pdftotext` (poppler) decides whether the page has text (≥ 20 non-space
  chars → native text, no OCR). Other pages are rasterised with `pdftoppm` at 300 dpi
  and recognised with `tesseract … tsv` using `OCR_LANGS` (default `deu+eng`).
- When done, the layer is stored as a file (mime `application/vnd.readr.textlayer+json`)
  and every non-deleted `book` record of that user whose `fileHash` equals the source
  gets `textLayerHash` (server clock), so it syncs to all devices.
- `health.converters.ocr: bool` reports whether tesseract + poppler are available.

Text layer format (version 1, boxes normalised 0..1, origin top-left, 4 decimals):

```jsonc
{
  "v": 1, "source": "<sha256 of pdf>", "engine": "tesseract 5.3.0", "lang": "deu+eng",
  "pages": [
    { "page": 1, "ocr": false },                       // page had native text
    { "page": 2, "ocr": true, "lines": [
      { "b": [0.081, 0.102, 0.412, 0.018],             // x, y, w, h
        "w": [ { "t": "Hallo", "b": [0.081, 0.102, 0.06, 0.018], "c": 93 } ] }
    ] }
  ]
}
```

`book` gains the field `textLayerHash` (sha256 of the text layer file or absent).

### Search

`GET /api/search?q=<text>&limit=50` →
`{ results: [{ bookId, page?, section?, snippet, rank }] }`

- Server-side SQLite FTS5 index (tokenizer `unicode61 remove_diacritics 2`) over PDF text
  (`pdftotext` per page, OCR layers for scanned pages), EPUB/article text (HTML stripped,
  per spine item) and TXT/MD. Indexed in the background after upload/conversion/OCR.
- `snippet` uses FTS5 `snippet()` with `[[` `]]` around matches.
- The app keeps its own FTS5 index for offline-available books and merges both result
  lists (local results win on duplicates).

## 8. Client sync loop (app)

1. Collect pending local field changes (`pending` = field → base clock).
2. Upload missing files first (`/files/check`, then `PUT`), so records never point to
   files the server lacks.
3. `POST /sync` with the pending changes and the stored cursor; on success clear exactly
   the pending entries that were sent (fields changed again meanwhile stay pending).
4. Merge the returned records, store the new cursor, repeat while `hasMore`.
5. Download files the user marked "offline verfügbar" (and covers always).
6. Triggers: app start, connectivity regained, 5 s after the last local change
   (debounced), every 2 min while in foreground, pull to refresh.

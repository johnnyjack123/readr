# Progress

_Last updated: 2026-12-20 · Server hardened, admin UI, one parallel build+release workflow with Windows ARM64 and GHCR image_

## Where we are

**App:**
- Feed (reels-style cards), library, statistics, profile/sync, search and settings with 4 themes all work.
- Readers:
  - EPUB/articles/HTML/TXT/MD: paged and scroll modes.
  - PDF: original view, plus auto-reflow for multi-column PDFs on phones.
  - Comics.
- Annotations:
  - PDF marker that snaps to text lines.
  - Pen, text box, eraser, undo/redo.
  - Long-press highlighting in the paged reflow view.
- Annotations sync through the server and show up in both views.

**Server:**
- Accounts, offline-first sync, file storage, articles (EPUB), conversion, OCR and FTS search.
- Ships as a Docker image.

**Extension:** saves pages to the server.

**Builds** run only on GitHub Actions (`.github/workflows/build.yml`):
- Every push to `main` creates a release `v1.0.<run number>` with all app builds (including native Windows ARM64), the extension zip and `docker-compose.yml`.
- It also pushes the multi-arch image `ghcr.io/johnnyjack123/readr-server` (`latest`, version and sha tags).
- All build jobs start at once; only the image tags and the release wait for the checks.

**Accounts:** sessions expire after `SESSION_TTL_DAYS` without sync; admins manage users in the app (*Profil → Benutzer verwalten*) or with `readr-admin` in the container. Expired or revoked sessions sign the app out locally with a message.

## Next step

1. **Install the Android APK on a real device** (`readr-<version>-android-arm64-v8a.apk` from the latest release) and test:
   - import
   - sign-in and sync
   - PDF reflow
   - annotations with touch
   - swipe gestures

   Android has been built in CI but never run.
2. **Load `extension/` in real Chrome** and save an article to a running server.
3. **Deploy the image on the Raspberry Pi** with the root `docker-compose.yml` and check OCR and Calibre on arm64.
4. Pick from "Known issues" below. Most valuable:
   - an offline full-text index in the app
   - highlighting in reflow scroll mode

## In flight / half-finished

- `app/lib/reader/screens/reflow_reader.dart`: long-press highlighting is wired into `_pagedView` only.
  - `_hitText` reads the current page from the `PageController`.
  - Scroll mode (`_scrollView`) has no selection gesture yet. It needs a hit test against the sliver item offsets.

## Decisions made this session

- **No local builds.** Builds run on GitHub Actions in the public repo, because parallel local web and Android builds exhausted the 16 GB dev machine and crashed it twice. Local `dart format` and `flutter analyze` are fine.
- **Annotation colours** are `DocumentInks` in `tokens.dart`, not theme tokens, because they are stored with the annotation and must stay visible on white PDF pages in every theme.
- **Highlights carry geometry for the view they were made in:**
  - PDF: rect quadruples plus `quote`.
  - Reflow: `section/start/end` plus `quote`.
  - The other view finds them by regex-searching `quote` in that page's text.
  - This avoids a fragile coordinate mapping between layouts. Spec: `docs/SYNC.md` §5.
- **The PDF marker snaps to whole words between stroke start and end**, like a text selection. A marker stroke that is not on text stays a free `ink` stroke.
- **`FitWordsText` shrinks titles instead of hyphenating**, because Flutter has no hyphenation.
- **Justified text is disabled below 26 em per line.** On phones, justified text without hyphenation produced large gaps.
- **One workflow, release on every push to `main`.** The user tests from releases; versions are `1.0.<run number>` so they always increase.
- **The server image bundles the web app** (`STATIC_DIR=/app/web`), so the Pi serves both the API and the browser UI on one port. On web, the sign-in form prefills the page's own origin.
- **The Android debug keystore is kept in the Actions cache** so APK updates install over each other. A real upload key is still open (see below).
- **Dart formatter page width is 120** (`analysis_options.yaml`). CI enforces it with `dart format --set-exit-if-changed`.

## Open questions for the user

- Licence for the public repo (none yet means "all rights reserved").
- Delete the global caches (~/.gradle 7.5 GB, npm-cache 2 GB, Pub 1.1 GB)? Other projects may use them.
- A real Android upload key (repository secret) for release signing. APKs currently use a cached debug key.

## Known issues / debt

- **[low]** There is no `server/.env.example` (writing `.env*` files is blocked by local permission rules). The README lists every variable with its default instead.
- **[medium]** No offline full-text search in the app. Offline search only matches title, author and subjects; full text needs the server.
- **[medium]** Reflow scroll mode: no highlighting (see "In flight"). Scroll mode itself was never verified visually.
- **[low]** No hyphenation; justify is off on narrow screens.
- **[low]** Not visually verified:
  - PDF annotations under night paper (double colour inversion)
  - the Lagune theme in readers
  - the new `DocumentInks` palette in the toolbar

## Verification state

- **CI run 50651778780 (commit `5adc421`), all 15 jobs green in about 5 minutes:**
  - App: format, analyze, test; builds for web, Android (3 ABIs), Windows x64, Windows ARM64, Linux x64, macOS.
  - Server: lint, tests, tsc build; images for amd64 and arm64, merged and pushed.
  - Release `v1.0.2` has all 10 assets.
- **GHCR:** `ghcr.io/johnnyjack123/readr-server:latest` can be pulled anonymously; the index lists linux/amd64 and linux/arm64.
- **Server locally:** `npm run lint` clean; `npm test` 91 tests, 90 pass, 1 skipped (OCR test needs Poppler/Tesseract, runs in CI).
- **End to end with the `v1.0.2` web zip served by the new server (`STATIC_DIR`):**
  - Checked: index, SPA fallback and API 404.
  - Checked: `readr-admin user add/list/passwd`.
  - Checked in the UI: sign-in with prefilled origin, and the admin entries in the profile.
  - Checked in the UI: create user, toggle admin, delete user (confirmed via CLI).
  - Checked: after `passwd` revoked the session, the app signed out locally with the German message.
- **Windows ARM64 release build:** `readr.exe` is a native ARM64 PE (machine 0xAA64). It started, loaded `pdfium.dll` and `sqlite3.dll`, rendered the empty feed, and used 155 MB.
- **Not verified:**
  - Android on a device.
  - The Docker image running on a Pi (OCR and Calibre on arm64).
  - The extension against the new server.
  - Change-password UI (covered by server tests only).
- **Earlier (headless Chrome, 412×880 and 1280×800):** feed, library, stats, settings, themes, EPUB reader, PDF reflow, all PDF annotation tools, reflow highlight, comic reader. README screenshots come from the CI web build with fictional demo data.

---

## Log

### 2026-12-20 (2)
- Server: session expiry, password change, admin API and `readr-admin` CLI, SSRF protection, web app served from the image.
- App: change password, user management for admins, local sign-out on expired sessions, prefilled sign-in.
- CI: single parallel "Build & release" workflow, Windows ARM64, per-ABI Android jobs, GHCR multi-arch image, release per push.
- README in English with screenshots and the full `.env` reference; `docker-compose.yml` moved to the repo root and pulls the image.

### 2026-12-20
- Built app, server and extension from an empty folder: design system with 4 themes, all readers, PDF reflow, sync engine, OCR, search and stats.
- Annotations: PDF marker with text snapping, pen, text box, eraser, undo/redo; reflow long-press highlighting; highlights shown across views.
- Fixes: PDF covers for server-synced PDFs, mid-word title breaks, settings layout and back buttons, the haptics setting, and reader toasts that lingered after closing.
- App icons generated from the extension's SVG (`app/tool/generate_icons.mjs`); `docs/DESIGN.md` written.
- Public repo `johnnyjack123/readr` with CI for app, server and extension. Local build caches deleted.

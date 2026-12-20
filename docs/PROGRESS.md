# Progress

_Last updated: 2026-12-20 · All phases built; CI green on all platforms; annotations done_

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

**Builds** run only on GitHub Actions; see the README.

## Next step

1. **Install the Android APK on a real device** (artifact `readr-android` from the latest *App* run) and test:
   - import
   - sign-in and sync
   - PDF reflow
   - annotations with touch
   - swipe gestures

   Android has been built in CI but never run.
2. **Load `extension/` in real Chrome** and save an article to a running server.
3. Pick from "Known issues" below. Most valuable:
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
- **Dart formatter page width is 120** (`analysis_options.yaml`). CI enforces it with `dart format --set-exit-if-changed`.

## Open questions for the user

- Licence for the public repo (none yet means "all rights reserved").
- Delete the global caches (~/.gradle 7.5 GB, npm-cache 2 GB, Pub 1.1 GB)? Other projects may use them.
- Publish the server image to GHCR on every push to `main`? Currently it is only built, not pushed.
- A real Android upload key (repository secret) for release signing. APKs currently use the debug key.

## Known issues / debt

- **[high]** Server:
  - no admin user management
  - tokens never expire
  - article fetch allows SSRF for logged-in users (see `docs/SERVER.md`)
- **[high]** `server/.env.example` is missing. Writing it was blocked by local permission rules for `.env*`; create it by hand.
- **[medium]** No offline full-text search in the app. Offline search only matches title, author and subjects; full text needs the server.
- **[medium]** Reflow scroll mode: no highlighting (see "In flight"). Scroll mode itself was never verified visually.
- **[low]** No hyphenation; justify is off on narrow screens.
- **[low]** Windows builds are x64 only; they run on ARM64 via emulation. A `windows-11-arm` runner could add a native build.
- **[low]** Not visually verified:
  - PDF annotations under night paper (double colour inversion)
  - the Lagune theme in readers
  - the new `DocumentInks` palette in the toolbar

## Verification state

- **CI run on 2026-12-20, all green:**
  - App: `dart format`, `flutter analyze`, `flutter test`, and builds for web, Android (split APKs), Windows x64, Linux x64 and macOS.
  - Server: lint, 64/64 tests including the real Tesseract/Poppler OCR test, tsc build, Docker image build.
  - Extension: manifest and JS syntax check, packaged.
- **`flutter test`:** only `test/pdf_reflow_test.dart`. It runs only when `READR_TEST_PDF` is set; it passed locally against the seeded two-column PDF.
- **Headless Chrome screenshots at 412×880 and 1280×800:**
  - Covered: feed, library, stats, settings (Blush, Papier), gallery (Nocturne), EPUB reader, PDF reflow, PDF original with all annotation tools, reflow long-press highlight, comic reader.
  - Sign-in and sync against a local server were also checked.
  - Annotations were confirmed on the server via its records API.
- **Native Windows build:** launched once on ARM64 before the switch to CI. The empty feed rendered and PDFium and SQLite loaded.

---

## Log

### 2026-12-20
- Built app, server and extension from an empty folder: design system with 4 themes, all readers, PDF reflow, sync engine, OCR, search and stats.
- Annotations: PDF marker with text snapping, pen, text box, eraser, undo/redo; reflow long-press highlighting; highlights shown across views.
- Fixes: PDF covers for server-synced PDFs, mid-word title breaks, settings layout and back buttons, the haptics setting, and reader toasts that lingered after closing.
- App icons generated from the extension's SVG (`app/tool/generate_icons.mjs`); `docs/DESIGN.md` written.
- Public repo `johnnyjack123/readr` with CI for app, server and extension. Local build caches deleted.

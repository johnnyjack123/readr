# Progress

_Last updated: 2027-01-01 · Security audit fixed in all three parts (server 1.0.44, image/CI, app/extension)_

## Where we are

**App:**
- Tabs: Feed, Library, Stats, Profile. They share one `PageHeader` (title size, position and actions are the same on every tab).
- The UI is in English and German. The language follows the system and can be changed in Settings.
- Themes: Blush, Nocturne, Paper, **Paper Night**, Lagoon, **Liquid Glass** and **Liquid Glass Dark**. The glass bends and splits the light of what is behind it.
- Page transitions: Settings slide in while the page below drifts back; a reader grows out of the tapped card or cover and shrinks back into it.
- **Gestures (touch):** on phones (< 900 px) a horizontal swipe moves between the bottom-bar tabs (`BranchPager`, a `PageView` around the branch navigators); the feed's category swipe is off. Every pushed page (Settings, readers) follows a rightward swipe and goes back (`_BackSwipe` in `transitions.dart`); `SwipeBackGuard` holds it back while a reader tool, a selection or a PDF zoom is active.
- **Press animation:** `Pressable` scales controls up (eased, a quick tap plays it whole); with `bulge: true` on a glass bar the bar thickens around the pressed control (`GlassSurface`, `_Bulge`).
- Readers: EPUB, articles, HTML, TXT and MD in paged or scroll mode; PDF as original or reflowed; comics.
  - Every reader opens with a top bar: back, title, page and tools.
  - On desktop (window ≥ 600 px) the bar stays pinned.
  - On phones it hides on the first page turn.
- Annotations sync and show in both PDF views.
  - PDF: the pen in the bar turns annotating on and off; the toolbar can be dragged anywhere.
  - Reflow (PDF, EPUB, articles): select by mouse drag or long press, in paged and scroll mode; a touch selection gets the platform's handles (Material/Cupertino) to widen it; a bar offers copy, colours and a note. The original PDF view uses the same platform handles instead of pdfrx's. The pen gives a marker (every drag highlights) and an eraser. Pen strokes and text boxes stay in the original PDF view.
- PDF reflow keeps italics (font flags and names from PDFium via `pdf_char_styles_ffi.dart`; not on the web) and shows pictures and charts (cut out of the rendered page) in reading order, and joins paragraphs that a box or column break cut apart. Tinted boxes (info boxes, the c't letters box) come out as a tinted panel with all their text, after the paragraph they interrupt. In paged mode the pages of a PDF run on, so a page's last lines no longer get a screen to themselves.
- Scroll mode has a book-wide scrollbar on the right (drag or tap to jump, percentage while dragging). The book's start and, in paged mode, every chapter start sit below the floating bar.
- The library shows each title's format and file size, and the collections a title is in (up to two badges, then "+N"; on the cover in the grid, under the author in the list). In the browser and the desktop apps grid tiles have a ⋯ button; a right click on any tile opens the book menu too. Phones keep the long press.
- **Scanned PDFs:** the page view searches and selects the server's OCR text (`OcrTextPage` in `ocr_pages.dart` answers pdfrx's `loadText`); the layer is fetched when the book opens. OCR lines are cut at column gutters and put in reading order (`ocr_layout.dart`), so margin notes no longer join the body text.
- **Copying from the PDF view** (copy button, Ctrl/Cmd+C) gives running text: `flowingText` in `pdf_copy_text.dart` joins the lines a paragraph wraps into, undoes hyphenation and keeps a line break only at a paragraph end (extra space, indented first line, short line ending a sentence, list marker, other type size, another column or block). Native and OCR text alike.
- **Accounts:** the web app opens with a sign-in page (`LoginScreen`, router redirect) and wipes its local copy on sign-out. Admins open and close registration in *Manage users*. The sign-in form only offers "Create account" where the server says registration is open.
- **Add** offers "Import files" and "Paste a link" (the server fetches the page). On Android readr is a share target for text/links.
- **Covers:** optional Open Library lookup for EPUB/MOBI/AZW3 without a cover (setting, off by default) and "Find cover" in the book sheet.
- *Settings → About* shows the app's release (`READR_VERSION` dart-define) and the server's (`/api/health` `release`); the extension's options page shows its version.
- Find in book: Ctrl+F (Cmd+F) or the search button, in every reader except comics. Enter / Shift+Enter step through the matches, Escape closes.
- Contents & bookmarks shows a small preview of each bookmarked page.
- Scrolling bounces everywhere except in the feed.
- **File guard:** the native app touches files only through [fsguard](https://github.com/johnnyjack123/fsguard) 1.0.0 (`app/lib/data/files/app_guard.dart`): the data folder may gain and change files (SQLite), `files/` may gain, rename and delete blobs but never change one. A picked file is read once for its copy (`putPath`, in an isolate with a one-off grant). `test/app_guard_test.dart` runs fsguard's `assertConfined` and the store's own cases. The analyzer uses fsguard's strict settings.

**Server:** every file access goes through fsguard 1.0.0 (`src/util/guard.ts`, roots and permissions in `docs/SERVER.md`); fsguard's ESLint rules run in `npm run lint`. Articles split over pages arrive whole (`pages[]`, see SYNC.md). Creates the first admin at start (random password logged once, or `ADMIN_PASSWORD`); registration is a runtime setting (`/api/admin/settings`, `readr-admin registration`). Accounts, offline-first sync, files, articles, conversion, OCR (Tesseract runs here, not in the app) and full-text search. Ships as `ghcr.io/johnnyjack123/readr-server` and bundles the web app. The container starts as root, gives the data folder to `READR_UID:READR_GID` and then drops to that user (`docker-entrypoint.sh`).

**Releases:** every push to `main` builds `v1.0.<run>`:
- Windows **installers** (`-setup.exe` for x64 and ARM64; per user, with a Start menu shortcut);
- a macOS `.dmg`;
- Linux tar.gz, one Android APK (arm64-v8a), the web zip, the extension zip and `docker-compose.yml`.

## Next step

1. **Update the server on the Pi** once the build of the audit fixes is out (the user does this themselves): `docker compose pull && docker compose up -d` in its compose folder. Before that: if the Pi's `.env` sets `JWT_SECRET`, it needs at least 32 characters or the server will not start (empty is fine). Worth copying into the Pi's own compose file: `security_opt`, `cap_drop`/`cap_add`, `mem_limit`, `pids_limit` from the repo's `docker-compose.yml`. The existing `readr.db` keeps mode 0644 (new files are 0600); `chmod 600 data/readr.db*` on the Pi fixes that. Behaviour that changes there: `TRUST_PROXY=true` now believes only the address Traefik adds (right for the Pi, whose compose publishes no port); 10 wrong passwords for one username lock it for 15 minutes; pushed clocks more than a day ahead are refused; archives, OCR jobs and fetched pages have hard limits (`docs/SERVER.md`); only the web app it serves and browser extensions may call it from a browser (`CORS_ORIGINS` for others).
2. **Audit fixes on the phone:** share a page from Chrome to readr: a dialog "Diese Seite in readr speichern?" shows the link, "Abbrechen" saves nothing. `image-refresh.yml` ran once by hand (2027-01-01, green, re-tagged `1.0.46` and `latest`); its first scheduled run is Monday 03:23 UTC.
3. **Copy from the PDF view (1.0.39 or later):** select a few paragraphs in the scanned Mathematik book and in a c't PDF, copy, paste into a note: one line per paragraph, hyphenated words whole. If a paragraph break goes missing or appears mid-sentence, note the page; the rules are in `_paragraphStarts` (`app/lib/reader/document/pdf_copy_text.dart`).
4. **Try the new touch features on the Android APK** (none were run on a device): tab swipe vs. horizontal lists in Library/Stats, swipe back from Settings and both readers (not while selecting or zoomed), the reflow selection handles (drag both ends, cross them, then copy), the PDF view's handles in light and dark, the glass bulge on the bottom bar and the reader toolbars, and whether reflow scrolling is smooth on the c't PDF.
5. **Clip a multi-page heise/c't article with the extension** (signed in): it should fetch `?seite=all` and arrive whole. `collectPage` in `extension/lib/capture.js` was only run against jsdom fakes.
6. **Check the new account flow on the CI build** (web app from the image): fresh `./data` → password in `docker compose logs`, sign in in the browser, change the password, toggle registration, sign out (library gone, back at sign-in). On Android: share a page from Chrome to readr; *Settings → About* shows the version.
7. **Reflow on real magazines** (the user's c't PDFs): pictures, captions, column order and stitched paragraphs. Tune `app/lib/reader/document/pdf_figures.dart` and `stitchParagraphs` against what goes wrong. Rebuild each case in `test/fixtures/make_magazine.mjs` (page 2 is the c't contact box) and assert it in `test/pdf_reflow_test.dart`.
8. **Android on the user's phone** (signed with the user's key since 1.0.35, installs and runs; "everything works on mobile", 2026-12-29). Still worth a look: Liquid Glass under Impeller (`app/shaders/liquid_glass.frag`), touch annotations, long-press selection in reflow.
9. **Measure RAM** of the installed v1.0.6 against v1.0.2:
   - the same window size and an empty `READR_DATA_DIR`;
   - then a library with ~50 covers.
   The baseline is in "Verification state".
10. Load `extension/` in real Chrome and save an article to a running server. The user has a c't subscription: clip a heise+ article while signed in to heise and check that the whole text and its pictures arrive (not "Das war die Leseprobe").
11. The image runs on the user's Raspberry Pi behind Traefik (HTTPS works; OCR works there: a 616-page scan was recognised). Still to check there: Calibre conversion on arm64.

## In flight / half-finished

Nothing. The security audit of 2026-12-31 (report kept outside the public repo) is fixed in three parts, each fix with a test that fails on the code before: server `801b5d0` … `b699972` (1.0.44), image/CI `feb96e1` … `a275ede`, app/extension `0eb4dfb` … `6770c3d`. Left out on purpose: tools under a separate user, a CSP that limits script sources (see Decisions).

## Decisions made this session

- **fsguard instead of the home-grown guards** — the user wants one guard in all their apps. Pinned by release commit with a `# v1.0.0` comment; the server installs the verified release tarball. `renovate.json` and `fsguard-update.yml` report new releases; CI runs the bypass scanner.
- **Blobs are never modified in place** — no `modify` on `users/` (server) and `files/` (app); a blob is written once under its hash. User deletion is capped by what the `files` table records (+100 files / +256 MiB).
- **The server's convert step copies instead of hard-linking** — fsguard refuses files with hard links.
- **Android signing:** the debug-keystore cache never saved anything, so every APK had a new key and Android refused updates. Now the key comes from the `ANDROID_KEYSTORE_*` secrets (CI checks them with `keytool -list` before Gradle); the cached CI key is only the fallback. The user keeps the key file and its password as a backup outside the repo; the script uses Git's `openssl` because the user's machine has no JDK.
- **OCR text goes into pdfrx as page text.** `useTextLayer` swaps scanned pages for `OcrTextPage` proxies; pdfrx's documents only take pages that unwrap to their own type through `PdfPageProxy`, which `pdfrx_engine` does not export, so `ocr_pages.dart` imports it from `src/` (direct `pdfrx_engine` dependency). Characters share their word's box evenly: the server stores word boxes only. Reflow reads `nativePage`, because the italics count the PDF's own characters.
- **OCR reading order in the app, not on the server** — so the layers already on the Pi profit without a new OCR run. Lines split where words are more than 3 character widths apart (word spaces measure 0.5–1.5 across the 616-page scan, the margin gutter 8–11); pieces ordered after Breuel 2003 (same column top to bottom; left before right unless a line in between spans both), with running extremes so it stays quadratic (90 ms for the whole book).
- **Collections stay "Sammlungen"** (the user decided against renaming them to tags). The ⋯ on grid tiles only where a mouse is the pointer (`libraryMenuButtons`), as the user asked; grid rows are sized to cover + measured text (`BookTileInfo.extent`) instead of a fixed aspect ratio.
- **Copied PDF text is reflowed per selection, not taken from the reflow view** — the reflow works per page region and would not map back to pdfrx's selection. `_paragraphStarts` uses the reflow's signals on pdfrx's lines (glyph boxes as tall as the line's letters; type size estimated from ascender/descender letters, because OCR line boxes vary). A size change needs height *and* glyph width to differ by 30 %, since either alone gave false breaks (tesseract boxes, "Zeitkristall vs."). Paragraph breaks are `\n`. The user asked for indent-only breaks; extra space and short last lines count too, or block-paragraph documents would copy as one line.
- **A tap on the bottom bar wins over a running swipe** (`BranchPager.didUpdateWidget` reacts to every index change that did not come from the swipe itself; moving the pages ends the drag).

- **Liquid Glass without Impeller.**
  - How it works: `GlassStage` takes a snapshot of the `GlassBackdrop` subtree (`OffsetLayer.toImageSync`) at 0.35 × DPR. The fragment shader `liquid_glass.frag` draws it with refraction, dispersion, frost and a rim light.
  - Why: `BackdropFilter` shaders need Impeller, which Windows and the web do not have, so this approach works on every renderer.
  - Costs: one snapshot per frame while a glass surface is visible.
  - Frost and tint were raised after the glass over PDF text was hard to read.
- **Concentric corners.** Nested radii come from `ReadrShape.concentric(outer, inset)` / `enclosing(inner, padding)`, so the side nav, its items and the Add button look like one family.
- **Stats bento grid.** `BentoGrid` places square, tall and wide tiles on 4 columns (2 below 560 px) with dense first-fit packing, so there are no holes.
- **Chips scroll as little as possible.** `ChipBar` scrolls the selected chip just into view instead of centring it, so the first chips stay visible.
- **RAM trimming:**

  | Change | Detail |
  |---|---|
  | pdfium | loaded lazily (`ensurePdfium`) |
  | Image cache | 150 entries / 40 MB |
  | Cover decoding | width buckets |
  | Feed tabs | not kept alive; a `PageStorageKey` keeps the scroll position |
  | pdfrx cache | 24 MB |
  | Skia resource cache | 4 screenfuls, set through `Skia.setResourceCacheMaxBytes` (engine default 12×) |

- **Installers:** Inno Setup, per user, no admin. AppId `{B7A60C3B-80D2-4CD1-A3E6-78D61DE4D99B}`. Unsigned, so SmartScreen asks once.
- **`READR_DATA_DIR`** overrides the library location. Native tests use it so they never touch the user's real `%APPDATA%\app.readr`.
- **No local builds.** Builds run on GitHub Actions only; local format, analyze, test and gen-l10n are fine.
- **PDF under the pinned bar.** On desktop the PDF viewer fills the window and `boundaryMargin.top` (the bar's height converted to PDF points at the fit-to-width zoom) keeps page 1 and page jumps below the bar, so the pages scroll underneath it and the glass has something to refract.
- **Glass refresh order.** Deeper render objects paint first, so a backdrop that repaints in a glass refresh frame does so after the panes' snapshot. `RenderGlassBackdrop._paintedAt` and `RenderLiquidGlass._snappedAt` detect that and refresh once more. A diagnostic build (console log of frames, backdrop paints and snapshots) found this; a settle timer had not helped.
- **Adaptive glass tint.** The flat middle of a pane takes more tint where the background contrasts with it, so labels stay legible over PDF text; the rim keeps a quarter-circle refraction profile.
- **Figures in reflow come from the rendered page.** `pdf_figures.dart` renders the page at ~300 px, masks the text, and groups the remaining ink into regions; column rules (thin runs) are dropped, text on a coloured fill stays text, and short labels inside a chart join the chart. Each figure is a pseudo-line in the XY-cut, so it lands in reading order even across columns. Region bitmaps are served as BMP (no encoder needed) and kept in a 3-entry LRU. Why: PDF image objects miss vector charts and split photos into tiles; the rendered page shows what the reader sees. A layout model on the server (Docling, Surya, DocLayout-YOLO) would be the next step if the heuristics fall short.
- **Paragraph stitching** (`stitchParagraphs` in `pdf_reflow.dart`): a paragraph that ends mid-sentence takes the next paragraph that starts in lower case (skipping at most one box, never across a level 1–2 heading or a page), or the next one right after a comma. Uppercase continuations after a plain word stay apart, because decks and bylines often end without a full stop.
- **Transitions use `delegatedTransition`.** One `PageRoute` type (`ReadrPage`) for every route, so the page below moves with the page above and both use the theme's motion tokens.
- **Readers keep their `ReadingRepo`.** Riverpod 3 forbids `ref` in `dispose`; the readers saved progress there and threw instead. They now read the repo in `initState`/`didChangeDependencies`.
- **The mouse selects text in reflow.** `_ReadrScrollBehavior` lets a mouse drag pagers app-wide; the reflow view removes the mouse from its drag devices.
- **Pictures never take text that stays text.** `findFigureRegions` ignores icon-font glyphs (`symbols`) and small inline marks as picture seeds, grows labels in only where that cuts no prose line, shrinks the crop past any line it would cut (`_clearOf`), then draws it back to its own ink so the column gutter survives for XY-cut. Rules are recognised by ink thickness (≤ 3 px), even across two grid cells. Why: a signature end mark next to the c't contact box made one picture spanning both columns.
- **Run-on pages instead of one screen per PDF page.** `ReflowSource.continuous` (true for PDFs) makes `Paginator.paginate(startY:)` start a section below the end of the previous one; screens (`_flat`) are lists of `(section, page)` parts. The chain restarts at the layout anchor (relayout position or jump target), so a jump never lays out the whole document. Pictures shrink into the room left (down to 60 %) instead of leaving a gap.
- **Short labels in a row are a list.** Two or more small headings among short lines (`_labelLists` in `pdf_reflow.dart`, page-wide because XY-cut puts each label in its own region) become list items, so stitching never glues them into one line. Headings reserve room for the headings right after them (`Paginator._headingsAfter`), so a title never ends a page without its deck.
- **PDF search scrolls itself first.** `_goToMatch` in `pdf_reader.dart` brings the match clear of the bars, then lets pdfrx mark it (pdfrx's own 50 px margin lies under the bars); `_matchTarget` keeps the count and quick steps right meanwhile.
- **Search in reflowed PDFs skips picture detection** (`ReflowSource.searchSection`), which makes searching fast; a page's matches are corrected from the real text when it is shown (`_checkHits`).
- **Search fields re-enable the text editing shortcuts** (`DefaultTextEditingShortcuts`), because the readers' `CallbackShortcuts` took Space and the arrows for page turns.
- **Tinted boxes are their own unit in reflow.** `findTintedBoxes` (`pdf_figures.dart`) finds large evenly filled rectangles with at least two text lines; `withFigures` groups every line inside into one `ReflowLine.box` placeholder, so XY-cut moves the box as a whole and `_boxBlocks` reflows its inside separately (`DocBlock.boxed`). The placeholder takes the bounds of its lines, not the fill, so fill in the gutter does not merge columns. Inside a box, rules may be half the box wide and ink is measured against the box tint, so icons and labels no longer turn into a cropped picture. Why: the c't letters box was cut up into body text and a picture without its icons.
- **Open paragraphs.** A region's last paragraph that reaches the right margin is "open" (`stitchParagraphs(open:)`): it takes the next text paragraph whatever its case, passing boxes and up to four other blocks, but never a heading. The line gap is the region's lower quartile, so a few airy gaps (labels) cannot make every gap look normal.
- **Book-wide scrollbar.** `_BookScrollbar` in `reflow_reader.dart` is drawn by hand (the Material one only knows the loaded slivers): position from `percentAt`, thumb size from the loaded sections' pixels per character × the book's characters. A jump keys the `CustomScrollView` by its new controller, or the old view would keep its offset.
- **Chapter drop.** `Paginator.paginate(drop:)` starts a chapter (and a PDF's first page) as much lower as the floating bar reaches into the page. It is fixed, not tied to whether the bar is shown, so the layout never changes when the bar hides.
- **Leaving a book is quicker than opening it.** The zoom route's reverse duration is `quickExitOf` (0.45 × slow, ~200 ms).
- **The container fixes its data folder.** A bind mount that Docker or Portainer creates is owned by root; with `user: 1000:1000` SQLite then failed with "unable to open database file". The entrypoint chowns `DATA_DIR` and drops privileges with `setpriv`; `assertWritable` in `config.ts` turns the SQLite error into a message with the chown command. CI starts the image on a root-owned folder to prove it.
- **The server makes its own first admin.** Before, the first person to register became admin, so a fresh server on the network could be claimed by anyone. `ensureAdmin` (`server/src/auth/bootstrap.ts`) runs before `listen`; the password goes to the log at `warn` once and is never stored in plain text.
- **Registration is a runtime setting.** `ServerSettings` keeps the admin's choice in `meta.registration_open`; `ALLOW_REGISTRATION` is only the value until then, so admins need no restart or `.env` edit.
- **The web app is account-only.** Its library is a copy of the server's, so it signs in first and `SyncEngine._forgetLibrary` clears records, doc cache and blobs on sign-out or an expired session. Native apps keep working offline and keep their library on sign-out.
- **Links are saved by the server**, from *Add*, the Android share sheet or the extension, so the app needs no HTML fetching and CORS does not matter on the web. Signed out, the app offers to sign in instead.
- **Android share target:** `MainActivity` is `singleTask`, so a share while readr runs arrives in `onNewIntent` instead of starting a second engine on the same database. The release manifest now asks for `INTERNET` (Flutter's template grants it to debug builds only).
- **Open Library covers** only for EPUB/MOBI/AZW3 (PDFs and comics use a page), by ISBN (`dc:identifier`) first, else title + author with a title check; each book is tried once automatically (`covers.tried` in `kv`). Off by default because it sends titles to a third party.
- **Releases no longer wait for macOS.** The macOS job got no runner for hours and blocked v1.0.23–27; `release-macos` attaches the dmg when it is done. Pushes to `main` no longer cancel a running build. Why the runner is missing (GitHub's annotation on the job, 2026-12-30): "Due to capacity constraints, jobs targeting macOS arm64 runners may experience longer queue times"; a job not picked up within 15 minutes fails with "not acquired by Runner of type hosted". About half the recent runs got one within 5–10 minutes. The user does not mind a missing dmg; "Re-run failed jobs" adds it later.
- **Flutter 3.50.4 everywhere** (user's choice, 2026-12-30): Material and Cupertino come from the `material_ui` / `cupertino_ui` packages, localization delegates from `GlobalMaterialLocalizations.delegates` (`lib/l10n/l10n.dart`). `flutter analyze` fails on infos, so deprecated SDK imports break CI. Android follows the 3.50 template: Gradle 9.5.0, AGP 9.3.1, Kotlin 2.4.20 (Flutter refuses Gradle < 9.3.1, AGP < 9.1.1, Kotlin < 2.4.10; the first 3.50 build failed on Gradle 9.1.0).
- **Selection ticks on touch** (user's request): the PDF view ticks on a long press on text and, per character, while a handle moves (`_handleMoved` in `pdf_reader.dart` compares the selection's ends, because pdfrx calls `onSelectionHandlePanUpdate` on every pointer move and its `onTextSelectionChange` is debounced by 300 ms); reflow ticks per word on a long-press drag (`_selectMove`) and per letter on a handle drag. All through `Haptics.selection`, so the haptics setting turns them off.
- **The PDF view builds its own selection menu** (`pdfContextMenu` in `app/lib/reader/widgets/pdf_context_menu.dart`, passed as `buildContextMenu`). pdfrx 2.4.8 still imports Flutter's deprecated Material copy, whose `MaterialLocalizations` is a different type from material_ui's; its default menu threw "No MaterialLocalizations found" and grayed out the page view in 1.0.41 (Android on long press, desktop on right click). A scan of every dependency found no other use of Flutter's Material copy that needs a theme or localizations (pdfrx's `Theme.of` falls back, and the selection colour comes through `DefaultSelectionStyle`).
- **Reflow sizes lines by cap and ascender height** (lower median of `_capHeight` glyphs), so a 12.5 pt heading over 9.5 pt text measures ~1.3 instead of 1.2; short blocks count as headings from 1.18. Rules partly under a text line's mask count their hidden part (`hidden()` in `findFigureRegions`), so the c't contact rows stay text. A heading above a run of labels is their title, not a label.
- **Android ships arm64-v8a only.** 32-bit ARM and x86_64 rows can be re-added to the matrix in `build.yml`.
- **Italics in reflow come from PDFium through pdfrx's worker.** pdfrx has no font API; `loadCharStyles` reads the document handle from pdfrx's private document class (a public field, via `dynamic`) and runs `FPDFText_GetFontInfo` in `PdfrxEntryFunctions.instance.compute`, so PDFium is still used from one thread. If a pdfrx update renames that field, italics silently disappear (the function returns null); `test/pdf_lines_test.dart` only covers the pure parts.
- **Paywalled articles:** the clipper sends the live DOM, so a page the user can read (heise+ with their subscription) is saved whole.
- **Reflow scrolling no longer rebuilds per frame.** `_moved` only calls `setState` when `_shownPosition()` (page, total, title, percent, bookmark) changes; figure/box detection runs in an isolate (`compute(_scanFigures)`, it took 8 ms median and up to 90 ms per page on the UI isolate); `Paginator.measureSliced` yields every 4 ms; sections prefetch three screens ahead. `pageTurned()` counts page changes only (it counted scroll frames before, inflating stats).
- **Word gaps per page.** `_pageSpaceRatio` (median gap across the PDF's own spaces / glyph height) sets a floor for a word gap, because c't fonts report boxes as wide as the advance and "ur"/"hr"/"tr" gaps crossed the old rule ("Jou rnalismus"). 14 lines changed in the whole c't issue, all fixes.
- **Back swipe is our own recognizer, not Cupertino's.** `_RightSwipeRecognizer` claims only rightward touch/stylus drags (`dx > 2|dy|`), so it works on every page kind of `ReadrPage` (slide, zoom) and leaves scrolling, pagers and the reflow selection alone; the mouse never swipes.
- **Selection handles are drawn by the platform's `TextSelectionControls`.** Reflow positions them from `TextPainter.getBoxesForSelection` of the block's painter; pdfrx gets `buildSelectionHandle`/`calcSelectionHandleOffset`. In the dark PDF view the page goes through `_smartInvert`, an involution, so the handle colour is pre-inverted (`_throughSmartInvert`).
- **File guards resolve links before checking.** Both guards canonicalise the deepest existing ancestor (realpath) and require the target strictly inside a registered root. Reads stay free (imports read user-picked files). SQLite opens its file itself; only its path is checked. The user asked for this so buggy code cannot delete or overwrite anything outside readr's data.
- **Split articles are gathered in the tab.** `collectPage` (injected by `chrome.scripting`) prefers the single-page version from the canonical link or a same-path `?seite=all`/`page=all` link, else follows `rel=next` (same origin, same article path, ≤ 20 pages) with the user's session; the server appends each page's Readability text (`pages[]`, ≤ 30). On a 413 it retries without the further pages, then with the URL only.
- **No cookie forwarding.** The user decided against handing site cookies to the server; paywalled links from the phone or the app's *Paste a link* stay teasers, the extension covers paid articles.
- **`TRUST_PROXY=true` means one hop, not "trust everyone".** Fastify's own `true` took the leftmost `X-Forwarded-For` entry, which any client writes; a bare number would make Fastify trust nobody, so `app.ts` passes a hop function. A hop count is only safe when nothing but the proxy reaches the port; an address list (`172.18.0.0/16`, `loopback`, …) also holds when it is open. Both are in `parseTrustProxy` (`config.ts`).
- **Per-account login lock in memory** (`auth/loginThrottle.ts`): 10 wrong passwords within 15 minutes of the first, unknown names counted alike, 10,000 names at most. A stranger who knows a username can keep it from signing in new devices for a while; signed-in devices are not affected. Accepted over a persistent lock because of the home-network setup.
- **Clocks may not run more than a day ahead** (`MAX_AHEAD_MS`, SYNC.md §2): the server refuses such pushes and both sides clamp a remote clock they receive. Healing a too-far clock at start was rejected: a Pi booting with an old clock would then break last-writer-wins.
- **Markup is scanned, not matched with regexes** (`scanMarkup` in `util/html.ts`): lazy patterns like `<script[\s\S]*?</script>` took quadratic time on crafted pages and books. A book that fails or stops the server while being indexed is marked (`failed:`/`attempt:` in `search_state`) and not tried again until its file changes.
- **A full article queue answers 429 `rate_limited`**, not 503, because the app and the extension already explain that code as "wait a moment".
- **CORS lets browser extensions in by their origin instead of a host permission** (planned first: the extension asks once for access). A page cannot send a `chrome-extension://` Origin, so websites stay out either way; this needs no change to the extension and nothing from the user, and it keeps Chrome's Private Network Access preflight answered for the extension. The web app is same-origin; anything else goes into `CORS_ORIGINS`.
- **The baseline CSP does not limit script sources**: Flutter's web engine loads code and fonts as it sees fit, and a wrong list breaks the web app with no test to catch it. It forbids framing, plugins, foreign `<base>` and form targets; stored files get a full sandbox.
- **Android keeps nothing in backups** (`allowBackup="false"`, extraction rules exclude every domain): the library database holds the token; the library itself comes back by syncing.
- **Without a scheme, only home-network hosts get http** (app and extension share the rule); saved accounts keep theirs.
- **The container keeps five capabilities, not zero.** The entrypoint must give `./data` to the server user (CHOWN, DAC_READ_SEARCH for folders that are now 0700) and switch to it (SETUID, SETGID); tini runs as root and needs KILL to pass `docker stop` to a process of another user, or Docker kills the server after the timeout. The CI start test checks each of these.
- **The weekly image rebuild re-tags the latest release** instead of making a release: the code is the release's, only the packages are new. It writes into the release builds' cache, so the next release does not bring old layers back.
- **The admin's first password stays in the log** (once, at `warn`): whoever reads the container log already controls the host.
- **Tools under a separate user were not done**: every tool already runs with a timeout on guard-checked paths inside the container, and part 2 takes privileges from the container itself.
- Earlier decisions (annotation inks, highlight geometry per view, formatter width 120) still stand. See git history and `docs/DESIGN.md`.

## Open questions for the user

- Licence for the public repo (none yet means "all rights reserved").

## Known issues / debt

- **[medium]** Liquid Glass is untested on Android/Impeller and on macOS/Linux.
- **[medium]** Packages that still use Flutter's deprecated `material.dart`/`cupertino.dart` see none of the app's theme or localizations (material_ui/cupertino_ui are separate types). Today that is only pdfrx; rerun the dependency scan (`package:flutter/material.dart` plus `MaterialLocalizations.of`, `AdaptiveTextSelectionToolbar`, `BackButton`, `TextField`, …) after a pdfrx update or a new UI dependency.
- **[medium]** No offline full-text search across the library in the app (title/author/subjects only); find in the open book works offline.
- **[low]** Find in book: a word split by a hyphen at a line end in an EPUB is found only if the book uses a soft hyphen; matches in a PDF reflow page can move slightly once the page is shown (picture labels leave the text).
- **[medium]** Figure detection is heuristic: a picture on a tinted background with text beside it, or a table drawn with lines, can be missed or cut. Figures are not inverted for dark reading themes. Boxes without a fill (only a frame) are not recognised as boxes.
- **[low]** XY-cut splits columns first, so a box at the top of a column comes after the whole column to its left (fixture page 2); the reading order is still sensible.
- **[low]** No widget test mounts a reader; the dispose crash and the scroll-mode crash were found in the browser.
- **[low]** OCR selection inside a word can be off by a letter or two (letters share the word box evenly). Tables in scans read column by column.
- **[low]** Copied PDF text: a stray OCR speck between two lines can still split a hyphenated word; text in a picture (chart labels) is copied in the PDF's order.
- **[low]** Escape does not close Settings (only the back button does).
- **[low]** The reflow selection handles hide during a page turn and only follow scroll offsets; the selection bar is placed again after a handle drag, not during it.
- **[low]** No `server/.env.example` (writing `.env*` is blocked locally). The README lists every variable.
- **[low]** No hyphenation, so justified text is off on narrow screens.
- **[low]** Installers are unsigned.

## Verification state

- **CI, 2027-01-01:** runs 44, 45, 46 every job green, macOS included (v1.0.44 server fixes, v1.0.45 image/CI, v1.0.46 app/extension). The hardened start test passed on amd64 and arm64 (no extra rights, readr.db 0600, nosniff, clean stop under 20 s, second start). Android was signed with the secrets. `image-refresh.yml` run by hand: green.
- **App/extension part, 2027-01-01:** server `npm test` 131 passed, 2 skipped (a website's preflight gets no CORS/PNA headers; extension and listed origins do). App: `flutter analyze` no issues, format clean, `flutter test` 79 passed, 9 skipped, including `share_receiver_test.dart` (fails on the old receiver: no dialog) and `api_server_address_test.dart`; fsguard scan clean. Not run: the share dialog and the backup rules on a device.
- **Image and CI, 2027-01-01:** `npm run lint` clean, `npm test` 128 passed, 2 skipped; the new header and file tests fail on the code before. Workflows and the compose file parse as YAML; the start test script passes `bash -n`. Not run locally (no Docker): the hardened container and both workflows; the next CI run is their test.
- **Server security fixes, 2027-01-01:** every fix has a test that fails on the code before it (checked by running it against the old file, e.g. a page of unclosed scripts took 28.5 s, the 11th queued save waited instead of being refused, the old search code could not load the crafted-book test). `npm run lint` clean, `npm test` 124 passed, 2 skipped (poppler/tesseract integration, which CI runs; it now also checks the pdftotext output limit). App: `flutter analyze` no issues, `test/hlc_test.dart` 3 passed. Not run: unar/lsar (not installed locally; the listing parsers are tested with recorded-style output).
- **Selection ticks, 2026-12-31:** local `flutter analyze` no issues, format clean, `flutter test` 74 passed, 9 skipped, fsguard scan clean; CI run 43 (`2c069a1`, v1.0.43) every job green, macOS included. No test drives a reader, so the ticks were not run; not felt on a device.
- **PDF selection menu, 2026-12-31:** a scratch test first showed Flutter's old `AdaptiveTextSelectionToolbar` throwing "No MaterialLocalizations found" under the app's `L10n.delegates` on Android and Windows. `test/pdf_context_menu_test.dart` (menu builds, "Kopieren" copies, "Alle auswählen" selects all, both platforms) fails the same way with the old toolbar. Local: `flutter analyze` no issues, format clean, `flutter test` 74 passed, 9 skipped (copy tests with `READR_PDFIUM=1`: 9 passed), fsguard scan clean. CI run 42 (`8f2ad7f`, v1.0.42): every job green except macOS (no runner, cancelled by GitHub). Not run on a device.
- **Flutter 3.50.4 switch, 2026-12-30:** local `flutter analyze` no issues; `dart format --set-exit-if-changed` clean; `flutter test` 77 passed, 1 skipped with `READR_PDFIUM=1`, 69 passed, 9 skipped without; fsguard scan clean. CI run 41 (`81caa3a`, v1.0.41): every job green, macOS included (run 40 failed on Android's Gradle 9.1.0 and was cancelled).
- **Local, 2026-12-30 (Flutter 3.50.4):** `flutter test` with `READR_PDFIUM=1`: 77 passed, 1 skipped, including `pdf_copy_text_test.dart` (9 cases: wrapped lines, indent, space, short line, columns, hanging list indent, partial selection, the magazine fixture on real PDFium, OCR on a rotated page); each of 7 rules removed in turn fails a test. The real 616-page OCR layer (local copy, deleted after): 56,152 lines copy as 35,228 paragraphs; page 14's margin note is one paragraph; 201 breaks look mid-sentence, nearly all in OCR noise. `flutter analyze`: only the 58 deprecation infos. fsguard scan clean. Without `READR_PDFIUM` (as in CI): 69 passed, 9 skipped — the first push (run 38) failed because the copy test's group `setUpAll` ran although its tests were skipped; fixed in `ce914ff`.
- **Local, 2026-12-29 (Flutter 3.50.4):** `flutter analyze` only the SDK's `material.dart` deprecation infos; `flutter test` with `READR_PDFIUM=1`: 68 passed, 1 skipped, including `ocr_pages_test.dart` (search, selection and rotated pages on real PDFium), `ocr_layout_test.dart` (margin note, columns, spanning line) and `library_tile_parts_test.dart` (badges, tile info fits its row at 96–168 px and text scale 1.4 — fails by 16 px without the menu row). OCR order checked on the real 616-page layer (local copy, not committed): page 14's body lines follow each other, margin apart; the quadratic version gives the same order on every page.
- **Local, 2026-12-27:** `flutter analyze` no issues with fsguard's strict settings; `flutter test` with `READR_PDFIUM=1`: 55 passed, 1 skipped, including `app_guard_test.dart` and `branch_pager_test.dart` (three of its four cases fail on the old pager: bar on the tapped tab, page elsewhere). Not run on a device. Server: `npm run lint` clean (tsc + fsguard ESLint rules), `npm test` 104: 102 passed, 2 skipped, including `guard.test.ts`. fsguard's `bypass_scan.py` finds nothing in `server/src` and `app/lib`; `check_update.py --strict` sees all four pins at 1.0.0. Not run: the app on Android with fsguard (FFI). Extension: `node --check lib/capture.js`; `collectPage` run in jsdom with a faked `fetch` (heise `?seite=all` from the canonical link, already-whole page, a `rel=next` chain with a loop, a "next post" link and another origin are not followed).
- **Word gaps, c't 26/15** (local dump): reflow text of all 180 pages old vs. new, 14 lines differ, all fixed splits. Figure scan timing on the UI isolate before the move: median 8 ms, p90 18 ms, max 88 ms per page (desktop).
- **Italics, the user's c't 26/15** (local dump, not committed): page 10 has the "Quarz" answer, the PIN answer, "Antworten sind kursiv gesetzt." and the four article references as italic runs, whole across line breaks and the hyphenated "gleichmäßige". Reflow text of all 180 pages is identical to the code before (italic markers removed). No page is more than 23 % italic. Reading the fonts costs 0–5 ms a page (36 ms for the first), 1.5 s for the whole issue.
- **heise article page** (public teaser of a heise+ article, fetched with curl): extraction gives title, author, date, the lead picture and the teaser text; the `<a-img>` pictures no longer turn into the grey placeholder SVG (new `test/extract.test.ts`).
- **The user's c't 26/15, page 10** (local dump, not committed): headings whole ("Hardware gut, Software schwach", "Zeitkristall vs. Schwingungsquarz", "DSGVO einhegen"), the letters box with its title and all six contacts as list items and no picture, the letter joined across the box. Pages 2, 3, 11–13, 16, 17, 20, 21, 24, 30, 40–42, 58, 77 compared with the previous code: no regressions.
- **Not run:** the web sign-in page, the admin switch in the app, the Android share target and the cover lookup against the real Open Library (only unit tests with a mock client). They need the CI build.
- **CI:** run 22 (`57edb83`, v1.0.22) all jobs green, including the new Docker start test on amd64 and arm64 (root-owned data folder → server healthy, `readr.db` owned by 1000:1000, `readr-admin user list` works). Later runs were superseded by newer pushes; see "Log" for the last one.
- **Headless Chrome, CI web build of `ccac2b0` against the scratch server** (3-page fixture added as "Leserbriefe mit Kasten"):
  - library: "PDF · 19 KB", "EPUB · 18 KB", "Artikel · 2 KB", "Comic · 465 KB" under the titles;
  - reflow, paged: the page 1 info box and the page 3 letters box are tinted panels with every label as a list item; "Zeitkristall vs. Schwingungsquarz" is one heading; the letter reads on across the box ("(beziehungsweise die Kombination …");
  - EPUB in scroll mode: the scrollbar on the right matches the bottom scrubber (27 %); after a jump to 0 % the view stayed put;
- **CI web build of `055bd44`:** the reflow notice shows on opening and is gone after 8 s without a tap; the first PDF page starts below the bar.
- **CI web build of `18c6f01`:** scroll-mode jumps land (0 % shows "Low Tide" below the bar, 50 % opens "The Ladder in the Fog"); in paged mode on a 360 px phone the chapter title sits below the bar;
  - README screenshots retaken (annotation toolbar, reader, reflow).
- **Earlier browser checks** (v1.0.3–v1.0.17 and 2026-12-22 builds): find in book in every reader, bookmark previews, run-on PDF pages, transitions, PDF annotation toolbar, reflow selection and marker, Liquid Glass legibility, Paper Night. Details are in git history of this file.
- **Installer v1.0.3 (ARM64):** silent install exit 0, Start menu shortcut, HKCU uninstall entry.
- **RAM baseline (v1.0.2, empty library, 1266×683):** working set 192 MB, commit 169 MB, GPU shared 127 MB. Not yet measured after the trimming.
- **Not verified:**
  - the zoom transition's way in; long-press selection on touch; the scrollbar with touch;
  - Android on a device; the image on a Pi; the extension against the server;
  - Windows x64 installer (only ARM64 was run).

---

## Log

### 2027-01-01
- App/extension: CORS only for the web app, extensions and `CORS_ORIGINS`; Android share asks first; no Android backup; https by default outside the home network.
- Image and CI: security headers and sandboxed user files, origin-only Referer, minimum `JWT_SECRET`, container without extra rights (umask 077, no-new-privs, five capabilities, memory limit), weekly image rebuild, releases signed only with the project key, actions pinned to SHAs, CanvasKit bundled.
- Server security fixes from the audit (1.0.44): linear markup scanning, clocks capped at a day ahead, zip/archive/OCR/pdftotext/fetch limits, `TRUST_PROXY` hop semantics, per-account login lock, registration checked before hashing.

### 2026-12-31
- Haptic ticks while selecting text on touch (PDF view and reflow), 1.0.43.
- PDF view: own selection menu, as pdfrx's grayed out the page under material_ui (Android, 1.0.41); released as 1.0.42.
- Server on the Pi checked read-only: image of 2026-12-23, ready for `docker compose pull` (the user updates it).

### 2026-12-30
- Copy in the PDF view gives paragraphs instead of page lines (hyphenation undone).
- App moved to Flutter 3.50.4 (material_ui/cupertino_ui imports, new localization delegates, Gradle 9.5.0/AGP 9.3.1/Kotlin 2.4.20; the user's analysis `exclude` list and lock bumps committed with it), released as 1.0.41.

### 2026-12-29
- Scanned PDFs: search and selection in the page view read the OCR text (1.0.36); margin notes no longer join the body lines (reading order).
- Library: ⋯ button on grid tiles (desktop, browser), right click, collection badges.

### 2026-12-27
- Tab tap during a swipe or its settling now wins (the bar and the page disagreed).
- `tools/android-signing-key.ps1` creates the signing key, sets the secrets and starts a build; the user ran it.

### 2026-12-24
- Server and app switched to fsguard 1.0.0 (roots with the smallest permissions, markers for work folders, grants for picked files); strict Dart analysis; CI bypass scan, update check and Renovate.
- Android APKs signed with one key from 1.0.32 on (the old ones each had their own, so updates failed).

### 2026-12-23 (night)
- Swipe between tabs on phones, swipe right to go back, growing press animation with a glass bulge.
- Reflow: no more split words in c't, smooth scrolling (no per-frame rebuild, figure scan in an isolate), platform selection handles; PDF view uses them too.
- File guards in server and app; split articles (heise `?seite=all`, `rel=next`) saved whole by the extension.

### 2026-12-23 (evening)
- Reflow: italics from the PDF fonts (`loadCharStyles`, styled lines through `joinLine`/`stitchParagraphs`).
- Articles: image components (`<a-img src>`, `<amp-img src>`) hand their URL to the placeholder `<img>` inside; heise pictures were grey boxes.

### 2026-12-20 – 2026-12-23 (afternoon)
- Accounts (first admin, registration switch, web sign-in), add by link, share target, covers, versions; Docker data-folder fix; reflow pictures, boxes, run-on pages, paragraph stitching; find in book; bookmark previews; transitions; Liquid Glass; installers; first builds. Details in git history.

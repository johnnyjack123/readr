# Progress

_Last updated: 2026-12-22 · find in book (Ctrl+F), bookmark previews, reflowed PDF pages run on, pictures no longer cut into the text beside them_

## Where we are

**App:**
- Tabs: Feed, Library, Stats, Profile. They share one `PageHeader` (title size, position and actions are the same on every tab).
- The UI is in English and German. The language follows the system and can be changed in Settings.
- Themes: Blush, Nocturne, Paper, **Paper Night**, Lagoon, **Liquid Glass** and **Liquid Glass Dark**. The glass bends and splits the light of what is behind it.
- Page transitions: Settings slide in while the page below drifts back; a reader grows out of the tapped card or cover and shrinks back into it.
- Readers: EPUB, articles, HTML, TXT and MD in paged or scroll mode; PDF as original or reflowed; comics.
  - Every reader opens with a top bar: back, title, page and tools.
  - On desktop (window ≥ 600 px) the bar stays pinned.
  - On phones it hides on the first page turn.
- Annotations sync and show in both PDF views.
  - PDF: the pen in the bar turns annotating on and off; the toolbar can be dragged anywhere.
  - Reflow (PDF, EPUB, articles): select by mouse drag or long press, in paged and scroll mode; a bar offers copy, colours and a note. The pen gives a marker (every drag highlights) and an eraser. Pen strokes and text boxes stay in the original PDF view.
- PDF reflow shows pictures and charts (cut out of the rendered page) in reading order, and joins paragraphs that a box or column break cut apart. In paged mode the pages of a PDF run on, so a page's last lines no longer get a screen to themselves.
- Find in book: Ctrl+F (Cmd+F) or the search button, in every reader except comics. Enter / Shift+Enter step through the matches, Escape closes.
- Contents & bookmarks shows a small preview of each bookmarked page.
- Scrolling bounces everywhere except in the feed.

**Server:** accounts, offline-first sync, files, articles, conversion, OCR (Tesseract runs here, not in the app) and full-text search. Ships as `ghcr.io/johnnyjack123/readr-server` and bundles the web app.

**Releases:** every push to `main` builds `v1.0.<run>`:
- Windows **installers** (`-setup.exe` for x64 and ARM64; per user, with a Start menu shortcut);
- a macOS `.dmg`;
- Linux tar.gz, one Android APK (arm64-v8a), the web zip, the extension zip and `docker-compose.yml`.

## Next step

1. **Reflow on real magazines** (the user's c't PDFs): pictures, captions, column order and stitched paragraphs. Tune `app/lib/reader/document/pdf_figures.dart` and `stitchParagraphs` against what goes wrong. Rebuild each case in `test/fixtures/make_magazine.mjs` (page 2 is the c't contact box) and assert it in `test/pdf_reflow_test.dart`.
2. **Install the Android APK on a real device** (`readr-<version>-android-arm64-v8a.apk`). Check:
   - Liquid Glass under Impeller (`app/shaders/liquid_glass.frag`, never run on Android);
   - import, sync, PDF reflow, touch annotations, swipe gestures, long-press selection in reflow, the zoom transition.
3. **Measure RAM** of the installed v1.0.6 against v1.0.2:
   - the same window size and an empty `READR_DATA_DIR`;
   - then a library with ~50 covers.
   The baseline is in "Verification state".
4. Load `extension/` in real Chrome and save an article to a running server.
5. Deploy the image on the Raspberry Pi and check OCR and Calibre on arm64.

## In flight / half-finished

Nothing.

## Decisions made this session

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
- **Android ships arm64-v8a only.** 32-bit ARM and x86_64 rows can be re-added to the matrix in `build.yml`.
- Earlier decisions (annotation inks, highlight geometry per view, formatter width 120) still stand. See git history and `docs/DESIGN.md`.

## Open questions for the user

- Licence for the public repo (none yet means "all rights reserved").
- Android upload key: not wanted for now (no Play Store). APKs use a cached debug key.

## Known issues / debt

- **[medium]** Liquid Glass is untested on Android/Impeller and on macOS/Linux.
- **[medium]** No offline full-text search across the library in the app (title/author/subjects only); find in the open book works offline.
- **[low]** Find in book: a word split by a hyphen at a line end in an EPUB is found only if the book uses a soft hyphen; matches in a PDF reflow page can move slightly once the page is shown (picture labels leave the text).
- **[medium]** Figure detection is heuristic: a picture on a tinted background with text beside it, or a table drawn with lines, can be missed or cut. Figures are not inverted for dark reading themes.
- **[low]** No widget test mounts a reader; the dispose crash and the scroll-mode crash were found in the browser.
- **[low]** Escape does not close Settings (only the back button does).
- **[low]** No `server/.env.example` (writing `.env*` is blocked locally). The README lists every variable.
- **[low]** No hyphenation, so justified text is off on narrow screens.
- **[low]** Installers are unsigned.

## Verification state

- **Local, last run:** `dart format` 0 changed; `flutter analyze` no issues; `flutter test` with `READR_PDFIUM=1`: 26 passed, 1 skipped (`READR_TEST_PDF` unset).
- **CI:** runs 51144317149 (`6965718`) and 51147337318 (`4dad7c6`) all jobs green. Run 51149452410 (`4a93325`): web and analyze & test green; the platform builds were still running when this note was written.
- **Headless Chrome, CI web builds of `6965718` / `4dad7c6` against the scratch server** (two-page magazine fixture added as "Leserforum Testseiten"):
  - Ctrl+F in the PDF view (3 matches over both pages, Enter / Shift+Enter, Escape closes), in reflow scroll mode (matches on both pages, Space types into the field without moving the page) and in an EPUB on a 360 px phone ("18 von 76" from the reading position);
  - the "⋯" menu on the phone holds search and the pen;
  - fixture page 2 reflows in order (left column, then the box); the contact labels are a bulleted list; "2,5" stays together;
  - paged reflow at 1280×1000 and 1100×900: page 2 starts on the screen where page 1 ends; no text lost or doubled at the seam; the chart shrinks into the room left;
  - bookmark previews: a miniature text page for the EPUB, the original page for the PDF.
- **Headless Chrome, CI web build of `4a93325`:** PDF search counts each step at once (two quick Enters go 3 → 1 → 2) and every match stops clear of the top bar, the search bar and the scrubber.
- **Headless Chrome, v1.0.17 web build against the scratch server** (magazine fixture added to the library):
  - transitions: the reader shrinks back into its feed card; Settings slide in while Profile drifts left and dims;
  - PDF: the pen shows as active and turns annotating off again; the toolbar can be dragged by its grip and sits above the progress bar; a tap clears a PDF text selection;
  - reflow, paged and scroll mode: mouse-drag selection with the bar above it, marker highlights, the wheel scrolls with the marker on; chart and caption in reading order; "Unterschied" joined across the info box;
  - a highlight made in reflow shows on the original PDF page;
  - closing a reader logs no exception and keeps its position (feed shows 34 %);
  - Paper Night on feed and settings.
- **Headless Chrome against a scratch server with the CI web builds (v1.0.3–v1.0.6):**
  - English UI.
  - Desktop 1280×800: side nav, Feed/Library/Stats/Profile headers, bento stats, the settings theme picker, and the PDF reader with the pinned bar and all annotation tools.
  - Liquid Glass: refraction is visible on the nav bars; text stays legible over the PDF.
  - Mobile 360×770: the chip bar starts at "Continue reading"; the bottom bar fits at 310 px.
  - The README screenshots come from these runs.
- **Installer v1.0.3 (ARM64):** silent install exit 0, 68 files in `%LOCALAPPDATA%\Programs\readr`, Start menu `readr.lnk`, and an HKCU uninstall entry with version 1.0.3.
- **RAM baseline (v1.0.2, empty library, 1266×683):** working set 192 MB, commit 169 MB, GPU shared 127 MB. For comparison, another Flutter app on the same machine: 72 / 182 / 110 MB. Not yet measured after the trimming.
- **Not verified:**
  - the zoom transition's way in (the screenshots came after it ended; the way back was captured);
  - long-press selection on touch, and copying to the clipboard;
  - Android on a device;
  - the image on a Pi;
  - the extension against the server;
  - Windows x64 installer (only ARM64 was run).

---

## Log

### 2026-12-22
- Find in book (Ctrl+F) in the PDF, reflow and EPUB/article readers; "⋯" menu for tools that do not fit the bar.
- Bookmark previews in Contents & bookmarks.
- Reflow: pictures no longer take text from the next column (c't contact box); icon glyphs, end marks and thin rules ignored; decimals kept together; label lists instead of headings; PDF pages run on in paged mode; pictures shrink into gaps; headings keep their deck.

### 2026-12-21
- PDF reflow: pictures and charts, punctuation and symbol-font fixes, paragraphs joined across boxes and column breaks; magazine fixture test (`READR_PDFIUM=1`).
- Reflow: text selection (mouse and long press, paged and scroll), selection bar, marker and eraser with undo.
- PDF reader: draggable annotation toolbar with tighter corners, pen toggles annotating, a tap clears a text selection.
- Page transitions (push, zoom from card, fade); Paper Night theme.
- Fixed: readers threw on close instead of saving the position; reflow scroll mode never rendered (a disposed `TextPainter` was measured).

### 2026-12-20
- (4) PDF pages scroll under the pinned bar; slim scrubber; liquid glass rim, adaptive tint and refresh-order fix; Android arm64-v8a only.
- (3) Design overhaul (one `PageHeader`, concentric corners, bento stats, bouncy scrolling, reader top bar); Liquid Glass themes; English UI with German; Windows installers and macOS DMG; RAM trimming. A crash corrupted `reflow_reader.dart`; restored from git.
- (2) Server: session expiry, admin API and CLI, SSRF protection, web app in the image; one parallel CI workflow, Windows ARM64, GHCR image.
- (1) Built app, server and extension from scratch; public repo with CI.

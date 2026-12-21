# Progress

_Last updated: 2026-12-21 · reflow shows pictures and keeps paragraphs whole, selection and highlighter in reflow, page transitions, Paper Night_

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
- PDF reflow shows pictures and charts (cut out of the rendered page) in reading order, and joins paragraphs that a box or column break cut apart.
- Scrolling bounces everywhere except in the feed.

**Server:** accounts, offline-first sync, files, articles, conversion, OCR (Tesseract runs here, not in the app) and full-text search. Ships as `ghcr.io/johnnyjack123/readr-server` and bundles the web app.

**Releases:** every push to `main` builds `v1.0.<run>`:
- Windows **installers** (`-setup.exe` for x64 and ARM64; per user, with a Start menu shortcut);
- a macOS `.dmg`;
- Linux tar.gz, one Android APK (arm64-v8a), the web zip, the extension zip and `docker-compose.yml`.

## Next step

1. **Reflow on real magazines** (the user's c't PDFs): pictures, captions, column order and stitched paragraphs. Tune the thresholds in `app/lib/reader/document/pdf_figures.dart` and `stitchParagraphs` against what goes wrong, and add each case to `test/pdf_lines_test.dart`.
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
- **Android ships arm64-v8a only.** 32-bit ARM and x86_64 rows can be re-added to the matrix in `build.yml`.
- Earlier decisions (annotation inks, highlight geometry per view, formatter width 120) still stand. See git history and `docs/DESIGN.md`.

## Open questions for the user

- Licence for the public repo (none yet means "all rights reserved").
- Android upload key: not wanted for now (no Play Store). APKs use a cached debug key.

## Known issues / debt

- **[medium]** Liquid Glass is untested on Android/Impeller and on macOS/Linux.
- **[medium]** No offline full-text search in the app (title/author/subjects only).
- **[medium]** Figure detection is heuristic: a picture on a tinted background with text beside it, or a table drawn with lines, can be missed or cut. Figures are not inverted for dark reading themes.
- **[low]** No widget test mounts a reader; the dispose crash and the scroll-mode crash were found in the browser.
- **[low]** Escape does not close Settings (only the back button does).
- **[low]** No `server/.env.example` (writing `.env*` is blocked locally). The README lists every variable.
- **[low]** No hyphenation, so justified text is off on narrow screens.
- **[low]** Installers are unsigned.

## Verification state

- **Local, last run:** `dart format` 0 changed; `flutter analyze` no issues; `flutter test` with `READR_PDFIUM=1`: 21 passed, 1 skipped (`READR_TEST_PDF` unset).
- **CI:** run 50887106682 (`d0be9ea`) all 13 jobs green; release `v1.0.17`. Runs for the commits in between were cancelled by newer pushes.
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

### 2026-12-21
- PDF reflow: pictures and charts, punctuation and symbol-font fixes, paragraphs joined across boxes and column breaks; magazine fixture test (`READR_PDFIUM=1`).
- Reflow: text selection (mouse and long press, paged and scroll), selection bar, marker and eraser with undo.
- PDF reader: draggable annotation toolbar with tighter corners, pen toggles annotating, a tap clears a text selection.
- Page transitions (push, zoom from card, fade); Paper Night theme.
- Fixed: readers threw on close instead of saving the position; reflow scroll mode never rendered (a disposed `TextPainter` was measured).

### 2026-12-20 (4)
- PDF pages scroll under the pinned reader bar; the scrubber is one slim row.
- Liquid glass: stronger rim refraction, adaptive tint, refresh-order fix.
- Android release builds only arm64-v8a.

### 2026-12-20 (3)
- Design overhaul:
  - one `PageHeader` on all tabs; the Feed has a title and smaller chips, and its settings and search buttons are gone;
  - concentric corners; bento statistics;
  - bouncy scrolling;
  - reader top bar with back, title, page and tools.
- Liquid Glass and Liquid Glass Dark themes with a refraction shader.
- English UI with German kept (gen-l10n); the extension has `_locales/en` and `de`.
- Windows installers (x64, ARM64) and a macOS DMG instead of zips.
- RAM: lazy pdfium, smaller image caches, cover decode buckets, a window-scaled Skia cache, and no keep-alive for feed tabs.
- A machine crash corrupted `reflow_reader.dart` (NUL bytes). It was restored from git, with nothing lost.

### 2026-12-20 (2)
- Server: session expiry, admin API and CLI, SSRF protection, web app in the image. CI: one parallel build-and-release workflow, Windows ARM64, GHCR image.

### 2026-12-20
- Built app, server and extension from scratch: themes, readers, PDF reflow, sync, OCR, search, stats, annotations; public repo with CI.

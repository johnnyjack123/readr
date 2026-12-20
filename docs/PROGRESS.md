# Progress

_Last updated: 2026-12-20 · v1.0.11: PDF scrolls under the glass reader bar, slimmer scrubber, stronger glass rim, arm64-only APK_

## Where we are

**App:**
- Tabs: Feed, Library, Stats, Profile. They share one `PageHeader` (title size, position and actions are the same on every tab).
- The UI is in English and German. The language follows the system and can be changed in Settings.
- Themes: Blush, Nocturne, Paper, Lagoon, **Liquid Glass** and **Liquid Glass Dark**. The glass bends and splits the light of what is behind it.
- Readers: EPUB, articles, HTML, TXT and MD in paged or scroll mode; PDF as original or reflowed; comics.
  - Every reader opens with a top bar: back, title, page and tools.
  - On desktop (window ≥ 600 px) the bar stays pinned.
  - On phones it hides on the first page turn.
- Annotations sync and show in both PDF views.
- Scrolling bounces everywhere except in the feed.

**Server:** accounts, offline-first sync, files, articles, conversion, OCR (Tesseract runs here, not in the app) and full-text search. Ships as `ghcr.io/johnnyjack123/readr-server` and bundles the web app.

**Releases:** every push to `main` builds `v1.0.<run>`:
- Windows **installers** (`-setup.exe` for x64 and ARM64; per user, with a Start menu shortcut);
- a macOS `.dmg`;
- Linux tar.gz, one Android APK (arm64-v8a), the web zip, the extension zip and `docker-compose.yml`.

## Next step

1. **Install the Android APK on a real device** (`readr-<version>-android-arm64-v8a.apk`). Check:
   - Liquid Glass under Impeller (`app/shaders/liquid_glass.frag`, never run on Android);
   - import, sync, PDF reflow, touch annotations, swipe gestures.
2. **Measure RAM** of the installed v1.0.6 against v1.0.2:
   - the same window size and an empty `READR_DATA_DIR`;
   - then a library with ~50 covers.
   The baseline is in "Verification state".
3. Load `extension/` in real Chrome and save an article to a running server.
4. Deploy the image on the Raspberry Pi and check OCR and Calibre on arm64.

## In flight / half-finished

- `app/lib/reader/screens/reflow_reader.dart`:
  - Long-press highlighting works only in `_pagedView`.
  - `_scrollView` needs a hit test against the sliver item offsets.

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
- **Android ships arm64-v8a only.** 32-bit ARM and x86_64 rows can be re-added to the matrix in `build.yml`.
- Earlier decisions (annotation inks, highlight geometry per view, formatter width 120) still stand. See git history and `docs/DESIGN.md`.

## Open questions for the user

- Licence for the public repo (none yet means "all rights reserved").
- Android upload key: not wanted for now (no Play Store). APKs use a cached debug key.

## Known issues / debt

- **[medium]** Liquid Glass is untested on Android/Impeller and on macOS/Linux.
- **[medium]** No offline full-text search in the app (title/author/subjects only).
- **[medium]** No highlighting in reflow scroll mode (see "In flight").
- **[low]** No `server/.env.example` (writing `.env*` is blocked locally). The README lists every variable.
- **[low]** No hyphenation, so justified text is off on narrow screens.
- **[low]** Installers are unsigned.

## Verification state

- **Local, last run:** `dart format` 0 changed; `flutter analyze` no issues; `flutter test` 6 passed, 1 skipped.
- **CI:** run 50691028261 (`7f004f7`) all 14 jobs green; release `v1.0.11`.
- **Headless Chrome, v1.0.11 web build:** the PDF scrolls under the pinned top bar and the bar refracts it; the bottom bar shows the PDF right after opening (it showed a blank page before the refresh-order fix); the slim scrubber on mobile.
- **Headless Chrome against a scratch server with the CI web builds (v1.0.3–v1.0.6):**
  - English UI.
  - Desktop 1280×800: side nav, Feed/Library/Stats/Profile headers, bento stats, the settings theme picker, and the PDF reader with the pinned bar and all annotation tools.
  - Liquid Glass: refraction is visible on the nav bars; text stays legible over the PDF.
  - Mobile 360×770: the chip bar starts at "Continue reading"; the bottom bar fits at 310 px.
  - The README screenshots come from these runs.
- **Installer v1.0.3 (ARM64):** silent install exit 0, 68 files in `%LOCALAPPDATA%\Programs\readr`, Start menu `readr.lnk`, and an HKCU uninstall entry with version 1.0.3.
- **RAM baseline (v1.0.2, empty library, 1266×683):** working set 192 MB, commit 169 MB, GPU shared 127 MB. For comparison, another Flutter app on the same machine: 72 / 182 / 110 MB. Not yet measured after the trimming.
- **Not verified:**
  - Android on a device;
  - the image on a Pi;
  - the extension against the server;
  - Windows x64 installer (only ARM64 was run).

---

## Log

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

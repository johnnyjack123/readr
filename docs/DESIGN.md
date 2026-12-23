# readr – Design system

The single source of truth for how readr looks and moves. Every screen is
built from the tokens and components below. A new theme is one file in
`app/lib/core/design/themes/` plus one line in the registry; it needs no
other code changes.

## 1. Character

The original mockup sets the tone:

- **Canvas:** a soft rosé gradient.
- **Cards:** dark forest-green book cards.
- **Typography:**
  - Titles use an expressive, heavy italic display face (Shrikhand).
  - UI uses a condensed, matter-of-fact face (Archivo Narrow).
- **Pills:** category pills float on the canvas. The active pill is large and filled; the others are plain text.

The rules that follow from it:

1. **Books are the hero.** Chrome recedes:
   - glass bars that hide while reading;
   - one strong accent;
   - quiet dividers.
2. **Every interaction moves:**
   - Animations are short, physical and asymmetric: enter softly, leave quickly.
   - Nothing loops except real progress indicators.
3. **Themes are complete.** A theme changes everything at once, settings and the design gallery included:
   - colour
   - type
   - shape
   - density
   - separation (shadow, hairline or fill)
   - motion
4. **English and German.** English is the default; layouts are tested with the longer German strings and compound words.

## 2. Token architecture

`ReadrTokens` is a `ThemeExtension`, read via `context.tokens`. Components use
**semantic** roles only. Raw colour or size literals in a component are a bug.

| Group | Type | Contents |
|---|---|---|
| `colors` | `ReadrColors` | Semantic roles, always as a pair `x` / `onX`; see table below |
| `text` | `ReadrType` | `hero`, `display`, `headline`, `title`, `body`, `bodyStrong`, `label`, `caption`, `overline`, `tab`, `tabActive`, `numeric` |
| `shape` | `ReadrShape` | Radii: `control`, `chip`, `cover`, `card`, `sheet` (+ `…Radius` helpers); `concentric(outer, inset)` and `enclosing(inner, padding)` for nested corners |
| `space` | `ReadrSpace` | 4-pt scale `xxs…xxxl` × theme density, `gutter`, `hitTarget` (44, never scaled down) |
| `motion` | `ReadrMotion` | `fast`, `medium`, `slow`, `page` durations; `enter`, `exit`, `standard`, `emphasized` curves; `reduced` |
| `depth` | `ReadrDepth` | `separation` strategy, `shadows(level)`, `decoration(level)`, `hairline`, `glassBlur`, optional `liquid` glass material |
| `canvasGlows` | `List<CanvasGlow>` | Soft radial colour lights painted on the canvas (liquid glass themes refract them) |

### Colour roles

| Role | Used for |
|---|---|
| `canvasTop` / `canvasBottom` / `onCanvas(Muted)` | Screen background gradient and text on it |
| `surface` / `surfaceRaised` / `onSurface(Muted)` | Sheets, dialogs, settings groups |
| `sunken` | Inputs, slider tracks, skeletons |
| `card` / `onCard(Muted)` | Book cards (feed, generated covers) |
| `accent` / `onAccent` | Primary actions, active states |
| `chip` / `chipSelected` (+ `on…`) | Category pills |
| `chrome` / `onChrome(Muted)` | Floating glass bars (nav, reader chrome, annotation toolbar) |
| `divider`, `outline` | Lines and edges |
| `focus` / `focusHalo` | Keyboard focus ring (visible on every theme) |
| `scrim`, `shadow` | Modal dimming, shadow colour |
| `danger`, `success` (+ `on…`) | Status; always with icon or text, never colour alone |
| `paper` / `ink` / `inkMuted` / `selection` | The theme's own reading paper ("Theme" paper mode) |

### Deliberately *not* theme tokens

- **`DocumentInks`** (`tokens.dart`): highlighter and pen colours for annotations.
  - They are stored with each annotation and synced, so they must look the same on every device, theme and paper.
  - A light "night theme" ink would vanish on a white PDF page.
- **`ReaderPalettes`** (`reader_style.dart`): the reader's paper modes.
  - Modes: theme, white, sepia, grey, night.
  - Reading comfort is a per-reader choice, independent of the UI theme.

### Separation strategies

`depth.decoration(color:, radius:, level:)` is the only way a component draws
an edge:

| Strategy | What it draws |
|---|---|
| `shadow` | Two-layer soft shadows, growing with level (0 flat … 3 modal) |
| `hairline` | 1 px `hairline` border, no shadows |
| `fill` | Separation by surface colour alone; floating levels (≥ 2) get a hairline |

A component that only looks right with shadows is broken, so check it in the
Paper theme (hairline).

## 3. Themes

| Theme | Display / UI font | Separation | Motion | Density | Character |
|---|---|---|---|---|---|
| **Blush** (default) | Shrikhand / Archivo Narrow | shadow | lively | 1.0 | Rosé & forest green; the original mockup |
| **Nocturne** (dark) | Fraunces 800 / Manrope | fill | lively | 1.0 | Ink blue & apricot, for the night |
| **Paper** | Instrument Serif / Inter | hairline | calm | 1.05 | Cream & terracotta, like a newspaper arts section |
| **Paper Night** (dark) | Instrument Serif / Inter | hairline | calm | 1.05 | Paper after dark: warm umber, the terracotta lifted for contrast |
| **Lagoon** | Syne / Space Grotesk | shadow | bouncy | 1.0 | Deep petrol, sand & coral |
| **Liquid Glass** (light and dark) | Inter | hairline | lively | 1.0 | Refracting glass chrome over soft colour lights |

**Font sizes and hierarchy are identical in every theme.**
- `buildType()` fixes the scale.
- A theme only picks families, weight, tracking and an optical `scale`, so layouts never break when the theme changes.
- Reading fonts are chosen separately in the reader: Literata, Lora, Atkinson Hyperlegible, or the theme's fonts.
- All fonts are bundled under the SIL OFL (`app/assets/fonts/OFL.txt`) and registered with the license page.

**Auto dark.** Under *Settings › Theme* the user picks a light theme and,
with "Automatisch dunkel", a dark theme. The app follows the system setting.

### Adding a theme

1. Copy a file in `app/lib/core/design/themes/`, for example `paper.dart`.
2. Change id, name, tagline and the tokens:
   - Every background role needs a matching `on…` role with ≥ 4.5:1 contrast (≥ 3:1 for large text).
   - Check `onSurfaceMuted` and `onCanvasMuted` specifically; muted text is where contrast usually fails.
3. Add it to `readrThemes` in `themes/registry.dart`.
4. Open *Settings › Design gallery*. Switch to the new theme with the pill tabs at the top and check every section:
   - colour pairs
   - type
   - buttons and states
   - tabs
   - settings tiles
   - progress
   - glass/depth
   - empty state
   - toast and sheet

Theme changes animate: `AnimatedTheme` plus `ReadrTokens.lerp`.

### Liquid glass

A theme with `depth.liquid` renders `Glass` as refracting glass:
- `GlassStage` wraps a screen; `GlassBackdrop` marks what the glass shows (pages plus canvas). Glass outside a stage, or before the shader has loaded, falls back to the frosted blur.
- Each pane snapshots its part of the backdrop (at about a third of the screen resolution) and draws it through `shaders/liquid_glass.frag`: rim refraction from the rounded-box distance field, chromatic aberration at the rim, frost, saturation, tint and a specular edge.
- The rim has a quarter-circle profile, so the bend gathers at the very edge and the middle of a pane, where its labels sit, stays nearly flat.
- The tint adapts: where the background contrasts with the glass (dark text under light glass), the flat middle takes more tint so the pane's labels stay legible.
- This avoids Impeller-only backdrop filters, so it runs on the Windows and Linux release engines (Skia) and on the web.
- Panes repaint once after any frame that changed something and on scroll, then the app is idle again. A pane whose backdrop repainted after its snapshot in the same frame (deeper render objects paint first) repaints once more.
- Use glass for floating chrome only (nav, reader bars). Content cards stay `surface`.

## 4. Layout rules

**Concentric corners.** A rounded shape inside another, inset by `p` on every
side, uses `ReadrShape.concentric(outer, p)` so both corners share one centre.
Going the other way, a container around a control uses
`ReadrShape.enclosing(inner, p)`. Examples:
- the side bar: panel radius = control radius + inset, items = panel − inset;
- the feed card's cover stage: card radius − card padding.

**Tab headers.** Every main tab starts with `PageHeader`: the same `display`
title at the same position, optional icon actions whose *icons* align with the
gutter, and an optional `bottom` (search field, `ChipBar`). Never hand-build a
title row.

**Stats grid.** `BentoGrid` packs tiles of three footprints (square 1×1,
wide 2×1, tall 1×2) densely onto square cells: four columns from 560 px,
two below. Tile content must fit cells from about 130 px to 260 px.

**Scrolling.** Bouncing physics app-wide; the feed's pagers clamp.

**Reader chrome.** The reader bar shows on open and hides on the first page
turn. On desktop it is pinned (`ReaderChrome.pinnedFor`) and the reader keeps
`ReaderChrome.reserve` free above the page. Where the content scrolls (PDF,
reflow in scroll mode), it starts below the bar and scrolls underneath it, so
glass has something to refract. The bottom bar is one row (scrubber and
position) with the same height and shape as the top bar.
Where the bar is too narrow for all tools, the first ones move into a "⋯"
menu; a tool that is switched on stays in the bar. Find in book (Ctrl+F)
floats under the bar, right-aligned and at most 520 px wide.
On phones the bar floats over the page, so a book's start (scroll mode) and
every chapter's first page (paged mode) begin below it; later pages use the
full height. Scroll mode has its own scrollbar for the whole book on the
right edge: hidden at rest, it shows while moving or on hover, widens while
dragged and shows the percentage in a badge.

## 5. Motion

- Use only `context.motion` durations and curves.
- Exits use `motion.exitOf(duration)` (faster) and the `exit` curve. Leaving a book (the zoom route's way back) uses `motion.quickExitOf`, faster still, because the reader wants out.
- Animate transform and opacity; don't animate layout on lists.
- **Reduced motion:** when the platform asks for it, `motion.reduced` is true. Then:
  - Route transitions become cross-fades.
  - Page turns become a plain slide.
  - Staggered entrances are skipped.
- Page turns in the reader are a reader setting: slide, depth or fade.
- **Page transitions** (`app/lib/app/transitions.dart`). Every route is a `ReadrPage` with a `PageMotion`, and both halves of a transition use the theme's `slow` duration and `enter`/`exit` curves.
  - `push` (Settings, design gallery): the new page slides in with an edge shadow. The page below drifts a third to the left and dims, through `ModalRoute.delegatedTransition`, so the two move as one.
  - `zoom` (readers): the reader grows out of the tapped feed card or library cover, clipped to its corner radius, and shrinks back into it on the way out. The tap records the card's rect with `ReaderLaunch.from(context, radius:)`. Without one, the reader grows from the middle. The widget tree stays the same at every value, so the reader is not rebuilt when the animation ends.
  - `fade` (search) and reduced motion: a cross-fade.
- The feed card "breathes": it expands from a compact title card to the full card as it reaches the centre. The height follows the scroll position directly, with no implicit animation fighting the finger.

## 6. Components (`app/lib/core/widgets/`)

| Component | Purpose |
|---|---|
| `Pressable` | Base for everything tappable: scale-on-press, hover, focus ring, haptics, semantics |
| `IconBtn` | Icon-only button; mandatory `label` (tooltip + screen reader), 44 px hit target, `active` state |
| `PillTabs` | Large scrollable pill tabs (design gallery) |
| `ChoicePills<T>` | Segmented choice (settings, reader settings) |
| `SettingsGroup`, `SettingsTile`, `SwitchTile`, `SliderTile` | Settings; `wideTrailing` lets wide controls drop below the title on narrow screens; `leading` puts a picture in place of the icon |
| `Glass` | Floating chrome container: frosted blur, or liquid glass in themes with `depth.liquid` |
| `ChromePanel` | Static chrome surface without blur (desktop side bar); glass in liquid themes |
| `GlassStage`, `GlassBackdrop`, `LiquidGlass` | Liquid glass plumbing (see 3) |
| `PageHeader` | Title row of every main tab, with actions and an optional bottom |
| `ChipBar` | Horizontally scrolling single-choice chips (feed categories, library filters) |
| `BentoGrid`, `BentoTile`, `TileSpan` | Dense grid of square, wide and tall tiles |
| `ProgressRing`, `ProgressLine`, `Skeleton` | Progress and loading; layout never jumps when data arrives |
| `EmptyState` | Icon, headline, text and optional action |
| `toast()`, `showReadrSheet()` | Snack bar and bottom sheet (sheets open on the root navigator, above the nav bar) |
| `FitWordsText` / `fitWordsStyle` | Shrinks a title until its longest word fits, because Flutter cannot hyphenate German compounds |
| `CanvasBackground` | The theme's canvas gradient and glows |
| `FocusRing` | Keyboard focus indicator from `focus` / `focusHalo` |
| `FloatingPanel` | A panel the user drags anywhere by its grip, kept inside a margin (reader annotation toolbars) |

Feature components are built from these:
- `BookCover` / `GeneratedCover`
- `BarChart`
- `ReaderChrome`, `ReaderScrubber`, `ReaderSettingsSheet`
- `BoxFill`: the tint behind a tinted box from a PDF (`DocBlock.boxed`) in reflow. One fill per run of boxed blocks, rounded only at the run's ends, with `ReaderStyle.boxPad` around the text and `ReaderStyle.boxFill` (ink at 7 %) as the colour, so it follows every reading theme.
- `ReaderSearchBar`: glass bar with the query, "x of y", previous/next and close. Enter and Shift+Enter step, Escape closes.
- `BookmarkThumb` (48×64 frame, divider border) around the page preview of a bookmark: `PagePreview` for reflowed books (the text from the bookmark on, scaled down, pictures as a tint), `pdfPagePreview` for PDFs.
- `AnnotationToolbar`: corners concentric with its round buttons (`ReadrShape.enclosing`), not a pill; floats in a `FloatingPanel`. The pen in the reader bar shows it is on and turns it off again.
- feed cards

## 7. Checklist for every visual change

- [ ] No literal colour, spacing, radius, duration or curve; a missing value becomes a new token in **every** theme.
- [ ] Works with shadow, hairline and fill separation, so check Blush, Paper and Nocturne.
- [ ] Every state handled where it applies:
  - [ ] hover
  - [ ] pressed
  - [ ] focus-visible
  - [ ] disabled
  - [ ] loading
  - [ ] error
  - [ ] selected
  - [ ] empty
- [ ] Icon-only controls have a label; hit targets are ≥ 44 px.
- [ ] Long German strings don't overflow or break inside words; test at 360 px width.
- [ ] Reduced motion respected.
- [ ] Shown in the design gallery if it is a primitive.
- [ ] Nested rounded shapes are concentric: inner radius = outer radius − inset.

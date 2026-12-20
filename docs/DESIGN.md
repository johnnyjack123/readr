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
4. **German first.** Layouts are tested with long German strings and compound words.

## 2. Token architecture

`ReadrTokens` is a `ThemeExtension`, read via `context.tokens`. Components use
**semantic** roles only. Raw colour or size literals in a component are a bug.

| Group | Type | Contents |
|---|---|---|
| `colors` | `ReadrColors` | Semantic roles, always as a pair `x` / `onX`; see table below |
| `text` | `ReadrType` | `hero`, `display`, `headline`, `title`, `body`, `bodyStrong`, `label`, `caption`, `overline`, `tab`, `tabActive`, `numeric` |
| `shape` | `ReadrShape` | Radii: `control`, `chip`, `cover`, `card`, `sheet` (+ `…Radius` helpers) |
| `space` | `ReadrSpace` | 4-pt scale `xxs…xxxl` × theme density, `gutter`, `hitTarget` (44, never scaled down) |
| `motion` | `ReadrMotion` | `fast`, `medium`, `slow`, `page` durations; `enter`, `exit`, `standard`, `emphasized` curves; `reduced` |
| `depth` | `ReadrDepth` | `separation` strategy, `shadows(level)`, `decoration(level)`, `hairline`, `glassBlur` |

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
Papier theme (hairline).

## 3. Themes

| Theme | Display / UI font | Separation | Motion | Density | Character |
|---|---|---|---|---|---|
| **Blush** (default) | Shrikhand / Archivo Narrow | shadow | lively | 1.0 | Rosé & forest green; the original mockup |
| **Nocturne** (dark) | Fraunces 800 / Manrope | fill | lively | 1.0 | Ink blue & apricot, for the night |
| **Papier** | Instrument Serif / Inter | hairline | calm | 1.05 | Cream & terracotta, like a newspaper arts section |
| **Lagune** | Syne / Space Grotesk | shadow | bouncy | 1.0 | Deep petrol, sand & coral |

**Font sizes and hierarchy are identical in every theme.**
- `buildType()` fixes the scale.
- A theme only picks families, weight, tracking and an optical `scale`, so layouts never break when the theme changes.
- Reading fonts are chosen separately in the reader: Literata, Lora, Atkinson Hyperlegible, or the theme's fonts.
- All fonts are bundled under the SIL OFL (`app/assets/fonts/OFL.txt`) and registered with the license page.

**Auto dark.** Under *Einstellungen › Theme* the user picks a light theme and,
with "Automatisch dunkel", a dark theme. The app follows the system setting.

### Adding a theme

1. Copy a file in `app/lib/core/design/themes/`, for example `paper.dart`.
2. Change id, name, tagline and the tokens:
   - Every background role needs a matching `on…` role with ≥ 4.5:1 contrast (≥ 3:1 for large text).
   - Check `onSurfaceMuted` and `onCanvasMuted` specifically; muted text is where contrast usually fails.
3. Add it to `readrThemes` in `themes/registry.dart`.
4. Open *Einstellungen › Design-Galerie*. Switch to the new theme with the pill tabs at the top and check every section:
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

## 4. Motion

- Use only `context.motion` durations and curves.
- Exits use `motion.exitOf(duration)` (faster) and the `exit` curve.
- Animate transform and opacity; don't animate layout on lists.
- **Reduced motion:** when the platform asks for it, `motion.reduced` is true. Then:
  - Route transitions become cross-fades.
  - Page turns become a plain slide.
  - Staggered entrances are skipped.
- Page turns in the reader are a reader setting: slide, depth or fade.
- The feed card "breathes": it expands from a compact title card to the full card as it reaches the centre. The height follows the scroll position directly, with no implicit animation fighting the finger.

## 5. Components (`app/lib/core/widgets/`)

| Component | Purpose |
|---|---|
| `Pressable` | Base for everything tappable: scale-on-press, hover, focus ring, haptics, semantics |
| `IconBtn` | Icon-only button; mandatory `label` (tooltip + screen reader), 44 px hit target, `active` state |
| `PillTabs` | Category tabs of the feed (large active pill, scrollable) |
| `ChoicePills<T>` | Segmented choice (settings, reader settings) |
| `SettingsGroup`, `SettingsTile`, `SwitchTile`, `SliderTile` | Settings; `wideTrailing` lets wide controls drop below the title on narrow screens |
| `Glass` | Floating frosted container (`chrome` + backdrop blur) |
| `ProgressRing`, `ProgressLine`, `Skeleton` | Progress and loading; layout never jumps when data arrives |
| `EmptyState` | Icon, headline, text and optional action |
| `toast()`, `showReadrSheet()` | Snack bar and bottom sheet (sheets open on the root navigator, above the nav bar) |
| `FitWordsText` / `fitWordsStyle` | Shrinks a title until its longest word fits, because Flutter cannot hyphenate German compounds |
| `CanvasBackground` | The theme's canvas gradient |
| `FocusRing` | Keyboard focus indicator from `focus` / `focusHalo` |

Feature components are built from these:
- `BookCover` / `GeneratedCover`
- `BarChart`
- `ReaderChrome`, `ReaderScrubber`, `ReaderSettingsSheet`
- `AnnotationToolbar`
- feed cards

## 6. Checklist for every visual change

- [ ] No literal colour, spacing, radius, duration or curve; a missing value becomes a new token in **every** theme.
- [ ] Works with shadow, hairline and fill separation, so check Blush, Papier and Nocturne.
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
- [ ] Shown in the Design-Galerie if it is a primitive.

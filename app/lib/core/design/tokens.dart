import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

/// Annotation colours. Deliberately not part of a theme: they are stored
/// with each annotation and must look the same on every device, theme and
/// paper (a light "theme ink" would vanish on a white PDF page).
abstract final class DocumentInks {
  static const highlighters = [Color(0xFFFFE066), Color(0xFFFF8FB1), Color(0xFF8FD694), Color(0xFF8EC5FF)];
  static const pens = [Color(0xFF1F1B1D), Color(0xFFD0342C), Color(0xFF1F6FEB), Color(0xFF2E7D4F)];
}

/// How a theme separates surfaces from what lies behind them.
///
/// Components never draw their own shadows or borders; they ask
/// [ReadrDepth.decoration] so a hairline theme and a shadow theme both look
/// intentional.
enum Separation { shadow, hairline, fill }

/// Semantic colour roles. Every background role has a matching `on…` role.
@immutable
class ReadrColors {
  const ReadrColors({
    required this.canvasTop,
    required this.canvasBottom,
    required this.onCanvas,
    required this.onCanvasMuted,
    required this.surface,
    required this.surfaceRaised,
    required this.onSurface,
    required this.onSurfaceMuted,
    required this.sunken,
    required this.card,
    required this.onCard,
    required this.onCardMuted,
    required this.accent,
    required this.onAccent,
    required this.chip,
    required this.onChip,
    required this.chipSelected,
    required this.onChipSelected,
    required this.chrome,
    required this.onChrome,
    required this.onChromeMuted,
    required this.divider,
    required this.outline,
    required this.focus,
    required this.focusHalo,
    required this.scrim,
    required this.shadow,
    required this.danger,
    required this.onDanger,
    required this.success,
    required this.onSuccess,
    required this.paper,
    required this.ink,
    required this.inkMuted,
    required this.selection,
  });

  /// Background gradient of every screen (top → bottom).
  final Color canvasTop;
  final Color canvasBottom;
  final Color onCanvas;
  final Color onCanvasMuted;

  /// Sheets, dialogs, grouped settings.
  final Color surface;
  final Color surfaceRaised;
  final Color onSurface;
  final Color onSurfaceMuted;

  /// Inputs, slider tracks, skeletons.
  final Color sunken;

  /// Book cards in feed and library.
  final Color card;
  final Color onCard;
  final Color onCardMuted;

  final Color accent;
  final Color onAccent;

  final Color chip;
  final Color onChip;
  final Color chipSelected;
  final Color onChipSelected;

  /// Floating navigation and reader bars.
  final Color chrome;
  final Color onChrome;
  final Color onChromeMuted;

  final Color divider;
  final Color outline;

  /// Two-tone focus ring so it stays visible on canvas and on cards.
  final Color focus;
  final Color focusHalo;

  final Color scrim;
  final Color shadow;

  final Color danger;
  final Color onDanger;
  final Color success;
  final Color onSuccess;

  /// Default reading surface of this theme.
  final Color paper;
  final Color ink;
  final Color inkMuted;
  final Color selection;

  /// Interpolates two palettes; used by animated theme switches.
  static ReadrColors lerp(ReadrColors a, ReadrColors b, double t) {
    Color c(Color x, Color y) => Color.lerp(x, y, t)!;
    return ReadrColors(
      canvasTop: c(a.canvasTop, b.canvasTop),
      canvasBottom: c(a.canvasBottom, b.canvasBottom),
      onCanvas: c(a.onCanvas, b.onCanvas),
      onCanvasMuted: c(a.onCanvasMuted, b.onCanvasMuted),
      surface: c(a.surface, b.surface),
      surfaceRaised: c(a.surfaceRaised, b.surfaceRaised),
      onSurface: c(a.onSurface, b.onSurface),
      onSurfaceMuted: c(a.onSurfaceMuted, b.onSurfaceMuted),
      sunken: c(a.sunken, b.sunken),
      card: c(a.card, b.card),
      onCard: c(a.onCard, b.onCard),
      onCardMuted: c(a.onCardMuted, b.onCardMuted),
      accent: c(a.accent, b.accent),
      onAccent: c(a.onAccent, b.onAccent),
      chip: c(a.chip, b.chip),
      onChip: c(a.onChip, b.onChip),
      chipSelected: c(a.chipSelected, b.chipSelected),
      onChipSelected: c(a.onChipSelected, b.onChipSelected),
      chrome: c(a.chrome, b.chrome),
      onChrome: c(a.onChrome, b.onChrome),
      onChromeMuted: c(a.onChromeMuted, b.onChromeMuted),
      divider: c(a.divider, b.divider),
      outline: c(a.outline, b.outline),
      focus: c(a.focus, b.focus),
      focusHalo: c(a.focusHalo, b.focusHalo),
      scrim: c(a.scrim, b.scrim),
      shadow: c(a.shadow, b.shadow),
      danger: c(a.danger, b.danger),
      onDanger: c(a.onDanger, b.onDanger),
      success: c(a.success, b.success),
      onSuccess: c(a.onSuccess, b.onSuccess),
      paper: c(a.paper, b.paper),
      ink: c(a.ink, b.ink),
      inkMuted: c(a.inkMuted, b.inkMuted),
      selection: c(a.selection, b.selection),
    );
  }
}

/// Semantic text styles. Styles carry no colour: the caller picks the `on…`
/// colour that belongs to the surface it draws on.
@immutable
class ReadrType {
  const ReadrType({
    required this.displayFamily,
    required this.uiFamily,
    required this.hero,
    required this.display,
    required this.headline,
    required this.title,
    required this.body,
    required this.bodyStrong,
    required this.label,
    required this.caption,
    required this.overline,
    required this.tab,
    required this.tabActive,
    required this.numeric,
  });

  final String displayFamily;
  final String uiFamily;

  /// Feed card titles – the loudest text in the app.
  final TextStyle hero;

  /// Screen titles.
  final TextStyle display;

  /// Section titles.
  final TextStyle headline;
  final TextStyle title;
  final TextStyle body;
  final TextStyle bodyStrong;

  /// Buttons, chips, list labels.
  final TextStyle label;

  /// Metadata lines.
  final TextStyle caption;

  /// Small uppercase group labels.
  final TextStyle overline;
  final TextStyle tab;
  final TextStyle tabActive;

  /// Big numbers in statistics.
  final TextStyle numeric;

  static ReadrType lerp(ReadrType a, ReadrType b, double t) {
    TextStyle s(TextStyle x, TextStyle y) => TextStyle.lerp(x, y, t)!;
    return ReadrType(
      displayFamily: t < 0.5 ? a.displayFamily : b.displayFamily,
      uiFamily: t < 0.5 ? a.uiFamily : b.uiFamily,
      hero: s(a.hero, b.hero),
      display: s(a.display, b.display),
      headline: s(a.headline, b.headline),
      title: s(a.title, b.title),
      body: s(a.body, b.body),
      bodyStrong: s(a.bodyStrong, b.bodyStrong),
      label: s(a.label, b.label),
      caption: s(a.caption, b.caption),
      overline: s(a.overline, b.overline),
      tab: s(a.tab, b.tab),
      tabActive: s(a.tabActive, b.tabActive),
      numeric: s(a.numeric, b.numeric),
    );
  }
}

/// Corner radii by role, not by size, so a theme can make covers square
/// while keeping cards round.
@immutable
class ReadrShape {
  const ReadrShape({
    required this.control,
    required this.chip,
    required this.cover,
    required this.card,
    required this.sheet,
  });

  final double control;
  final double chip;
  final double cover;
  final double card;
  final double sheet;

  BorderRadius get controlRadius => BorderRadius.circular(control);
  BorderRadius get chipRadius => BorderRadius.circular(chip);
  BorderRadius get coverRadius => BorderRadius.circular(cover);
  BorderRadius get cardRadius => BorderRadius.circular(card);
  BorderRadius get sheetRadius => BorderRadius.vertical(top: Radius.circular(sheet));

  /// Radius for a shape inset by [inset] inside a shape with radius [outer].
  ///
  /// Both corners then share one centre, so the gap between them stays even
  /// all the way round (concentric corners). Equal radii on a nested shape
  /// look wrong: the inner corner appears too round.
  static double concentric(double outer, double inset) => outer - inset < 2 ? 2 : outer - inset;

  /// Radius for a container that wraps a shape of radius [inner] with
  /// [padding] on each side; the inverse of [concentric].
  static double enclosing(double inner, double padding) => inner + padding;

  static ReadrShape lerp(ReadrShape a, ReadrShape b, double t) {
    double d(double x, double y) => lerpDouble(x, y, t)!;
    return ReadrShape(
      control: d(a.control, b.control),
      chip: d(a.chip, b.chip),
      cover: d(a.cover, b.cover),
      card: d(a.card, b.card),
      sheet: d(a.sheet, b.sheet),
    );
  }
}

/// Spacing scale. Themes change density by scaling the whole scale.
@immutable
class ReadrSpace {
  const ReadrSpace({
    required this.xxs,
    required this.xs,
    required this.sm,
    required this.md,
    required this.lg,
    required this.xl,
    required this.xxl,
    required this.xxxl,
    required this.gutter,
    required this.hitTarget,
  });

  /// Builds the standard 4-pt based scale multiplied by [density].
  factory ReadrSpace.scaled(double density) => ReadrSpace(
    xxs: 2 * density,
    xs: 4 * density,
    sm: 8 * density,
    md: 12 * density,
    lg: 16 * density,
    xl: 24 * density,
    xxl: 32 * density,
    xxxl: 48 * density,
    gutter: 20 * density,
    hitTarget: 44,
  );

  final double xxs;
  final double xs;
  final double sm;
  final double md;
  final double lg;
  final double xl;
  final double xxl;
  final double xxxl;

  /// Horizontal screen padding.
  final double gutter;

  /// Minimum touch target edge; never scaled below 44.
  final double hitTarget;

  static ReadrSpace lerp(ReadrSpace a, ReadrSpace b, double t) {
    double d(double x, double y) => lerpDouble(x, y, t)!;
    return ReadrSpace(
      xxs: d(a.xxs, b.xxs),
      xs: d(a.xs, b.xs),
      sm: d(a.sm, b.sm),
      md: d(a.md, b.md),
      lg: d(a.lg, b.lg),
      xl: d(a.xl, b.xl),
      xxl: d(a.xxl, b.xxl),
      xxxl: d(a.xxxl, b.xxxl),
      gutter: d(a.gutter, b.gutter),
      hitTarget: d(a.hitTarget, b.hitTarget),
    );
  }
}

/// Durations and curves. Exits are always faster than entrances.
@immutable
class ReadrMotion {
  const ReadrMotion({
    required this.fast,
    required this.medium,
    required this.slow,
    required this.page,
    required this.enter,
    required this.exit,
    required this.standard,
    required this.emphasized,
    this.reduced = false,
  });

  final Duration fast;
  final Duration medium;
  final Duration slow;

  /// Route and reader page transitions.
  final Duration page;
  final Curve enter;
  final Curve exit;
  final Curve standard;

  /// Playful curve for snaps and selections (may overshoot).
  final Curve emphasized;

  /// True when the platform asks for reduced motion; durations collapse and
  /// overshooting curves are replaced, so callers need no special casing.
  final bool reduced;

  /// Exit duration derived from an entrance duration.
  Duration exitOf(Duration d) => Duration(microseconds: (d.inMicroseconds * 0.7).round());

  /// Exit for leaving something the user is done with (closing a book):
  /// quicker than [exitOf], so the way out never holds them up.
  Duration quickExitOf(Duration d) => Duration(microseconds: (d.inMicroseconds * 0.45).round());

  ReadrMotion asReduced() => ReadrMotion(
    fast: Duration.zero,
    medium: const Duration(milliseconds: 1),
    slow: const Duration(milliseconds: 1),
    page: const Duration(milliseconds: 1),
    enter: Curves.linear,
    exit: Curves.linear,
    standard: Curves.linear,
    emphasized: Curves.linear,
    reduced: true,
  );
}

/// Optical parameters of liquid glass chrome (see `liquid_glass.frag`).
///
/// Lengths are logical pixels. A theme with a [GlassMaterial] draws its
/// floating chrome as refracting glass instead of a blurred fill.
@immutable
class GlassMaterial {
  const GlassMaterial({
    this.refraction = 14,
    this.bevel = 18,
    this.dispersion = 0.35,
    this.frost = 2.5,
    required this.tint,
    this.saturation = 1.35,
    this.highlight = 0.55,
  });

  /// Displacement of the background at the very rim.
  final double refraction;

  /// Width of the rounded rim that bends light; the centre stays flat.
  final double bevel;

  /// Chromatic spread as a fraction of the displacement (0 = none).
  final double dispersion;

  /// Blur radius of the frosting.
  final double frost;

  /// Colour mixed over the refracted background; its alpha is the amount.
  final Color tint;

  /// Vibrancy of the background seen through the glass (1 = unchanged).
  final double saturation;

  /// Strength of the specular rim light.
  final double highlight;

  static GlassMaterial? lerp(GlassMaterial? a, GlassMaterial? b, double t) {
    if (a == null || b == null) return t < 0.5 ? a : b;
    double d(double x, double y) => lerpDouble(x, y, t)!;
    return GlassMaterial(
      refraction: d(a.refraction, b.refraction),
      bevel: d(a.bevel, b.bevel),
      dispersion: d(a.dispersion, b.dispersion),
      frost: d(a.frost, b.frost),
      tint: Color.lerp(a.tint, b.tint, t)!,
      saturation: d(a.saturation, b.saturation),
      highlight: d(a.highlight, b.highlight),
    );
  }
}

/// A soft colour light in the screen background: a radial gradient centred
/// at [center] (alignment coordinates) reaching [radius] × the shorter side.
@immutable
class CanvasGlow {
  const CanvasGlow(this.color, this.center, this.radius);

  final Color color;
  final Alignment center;
  final double radius;

  static List<CanvasGlow> lerpAll(List<CanvasGlow> a, List<CanvasGlow> b, double t) {
    if (a.length != b.length) {
      // Fade the outgoing set out and the incoming one in.
      return [
        for (final g in a) CanvasGlow(g.color.withValues(alpha: g.color.a * (1 - t)), g.center, g.radius),
        for (final g in b) CanvasGlow(g.color.withValues(alpha: g.color.a * t), g.center, g.radius),
      ];
    }
    return [
      for (var i = 0; i < a.length; i++)
        CanvasGlow(
          Color.lerp(a[i].color, b[i].color, t)!,
          Alignment.lerp(a[i].center, b[i].center, t)!,
          lerpDouble(a[i].radius, b[i].radius, t)!,
        ),
    ];
  }
}

/// Elevation expressed through the theme's [Separation] strategy.
@immutable
class ReadrDepth {
  const ReadrDepth({
    required this.separation,
    required this.shadowColor,
    required this.hairline,
    required this.glassBlur,
    this.liquid,
  });

  final Separation separation;
  final Color shadowColor;

  /// Border colour used by hairline themes (and as a subtle edge by others).
  final Color hairline;

  /// Backdrop blur sigma for floating chrome; 0 disables blur.
  final double glassBlur;

  /// When set, floating chrome is liquid glass instead of a blurred fill.
  final GlassMaterial? liquid;

  /// Shadows for a given level (0 = flat, 1 = card, 2 = floating, 3 = modal).
  List<BoxShadow> shadows(int level) {
    if (separation != Separation.shadow || level == 0) return const [];
    final alpha = shadowColor.a;
    return [
      BoxShadow(
        color: shadowColor.withValues(alpha: alpha * 0.55),
        blurRadius: 6.0 * level,
        offset: Offset(0, 2.0 * level),
      ),
      BoxShadow(
        color: shadowColor.withValues(alpha: alpha * 0.35),
        blurRadius: 24.0 * level,
        offset: Offset(0, 10.0 * level),
        spreadRadius: -4.0 * level,
      ),
    ];
  }

  /// Decoration for a surface at [level], honouring the separation strategy.
  BoxDecoration decoration({required Color color, required BorderRadius radius, int level = 1, Gradient? gradient}) {
    final needsLine = separation == Separation.hairline || (separation == Separation.fill && level >= 2);
    return BoxDecoration(
      color: gradient == null ? color : null,
      gradient: gradient,
      borderRadius: radius,
      border: needsLine ? Border.all(color: hairline, width: 1) : null,
      boxShadow: shadows(level),
    );
  }

  static ReadrDepth lerp(ReadrDepth a, ReadrDepth b, double t) => ReadrDepth(
    separation: t < 0.5 ? a.separation : b.separation,
    shadowColor: Color.lerp(a.shadowColor, b.shadowColor, t)!,
    hairline: Color.lerp(a.hairline, b.hairline, t)!,
    glassBlur: lerpDouble(a.glassBlur, b.glassBlur, t)!,
    liquid: GlassMaterial.lerp(a.liquid, b.liquid, t),
  );
}

/// All design tokens of one theme, reachable through `context.tokens`.
@immutable
class ReadrTokens extends ThemeExtension<ReadrTokens> {
  const ReadrTokens({
    required this.id,
    required this.brightness,
    required this.colors,
    required this.text,
    required this.shape,
    required this.space,
    required this.motion,
    required this.depth,
    this.canvasGlows = const [],
  });

  final String id;
  final Brightness brightness;
  final ReadrColors colors;
  final ReadrType text;
  final ReadrShape shape;
  final ReadrSpace space;
  final ReadrMotion motion;
  final ReadrDepth depth;

  /// Colour lights painted over the canvas gradient (a wallpaper for glass
  /// themes); empty for a plain gradient.
  final List<CanvasGlow> canvasGlows;

  /// Canvas gradient shared by all screens.
  LinearGradient get canvasGradient => LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [colors.canvasTop, colors.canvasBottom],
  );

  @override
  ReadrTokens copyWith({
    ReadrColors? colors,
    ReadrType? text,
    ReadrShape? shape,
    ReadrSpace? space,
    ReadrMotion? motion,
    ReadrDepth? depth,
  }) => ReadrTokens(
    id: id,
    brightness: brightness,
    colors: colors ?? this.colors,
    text: text ?? this.text,
    shape: shape ?? this.shape,
    space: space ?? this.space,
    motion: motion ?? this.motion,
    depth: depth ?? this.depth,
    canvasGlows: canvasGlows,
  );

  @override
  ReadrTokens lerp(ReadrTokens? other, double t) {
    if (other == null) return this;
    return ReadrTokens(
      id: t < 0.5 ? id : other.id,
      brightness: t < 0.5 ? brightness : other.brightness,
      colors: ReadrColors.lerp(colors, other.colors, t),
      text: ReadrType.lerp(text, other.text, t),
      shape: ReadrShape.lerp(shape, other.shape, t),
      space: ReadrSpace.lerp(space, other.space, t),
      // Motion is not interpolated: half a curve is not a curve.
      motion: t < 0.5 ? motion : other.motion,
      depth: ReadrDepth.lerp(depth, other.depth, t),
      canvasGlows: CanvasGlow.lerpAll(canvasGlows, other.canvasGlows, t),
    );
  }
}

/// Token access for widgets.
extension ReadrTokensContext on BuildContext {
  ReadrTokens get tokens => Theme.of(this).extension<ReadrTokens>()!;

  /// Motion tokens that already respect the platform's reduce-motion flag.
  ReadrMotion get motion {
    final m = tokens.motion;
    return MediaQuery.maybeDisableAnimationsOf(this) ?? false ? m.asReduced() : m;
  }
}

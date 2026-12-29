import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageTransitionsBuilder;
import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

/// Font families bundled in `assets/fonts` (see pubspec.yaml).
abstract final class Fonts {
  static const shrikhand = 'Shrikhand';
  static const archivoNarrow = 'ArchivoNarrow';
  static const fraunces = 'Fraunces';
  static const manrope = 'Manrope';
  static const instrumentSerif = 'InstrumentSerif';
  static const inter = 'Inter';
  static const syne = 'Syne';
  static const spaceGrotesk = 'SpaceGrotesk';
  static const literata = 'Literata';
  static const lora = 'Lora';
  static const atkinson = 'AtkinsonHyperlegible';
}

/// Everything a theme file declares. A new theme is one file that returns a
/// [ReadrThemeSpec]; register it in `themes/registry.dart`.
@immutable
class ReadrThemeSpec {
  const ReadrThemeSpec({required this.id, required this.name, required this.tagline, required this.tokens});

  final String id;
  final String name;

  /// One-line English description, shown in the design gallery.
  final String tagline;
  final ReadrTokens tokens;

  Brightness get brightness => tokens.brightness;
}

/// Builds the typographic scale from a display and a UI family.
///
/// Themes only choose families, weights and an optical [scale]; sizes and
/// hierarchy stay identical across themes so layouts never break.
ReadrType buildType({
  required String display,
  required String ui,
  FontWeight displayWeight = FontWeight.w400,
  FontStyle displayStyle = FontStyle.normal,
  double displayTracking = 0,
  double displayHeight = 1.04,
  double scale = 1,
  double uiTracking = 0,
}) {
  // Line heights below a font's natural height cut space from ascent and
  // descent in proportion, which leaves glyphs sitting high in chips and
  // buttons. Even distribution keeps them optically centred.
  TextStyle d(double size, {double? height}) => TextStyle(
    fontFamily: display,
    fontWeight: displayWeight,
    fontStyle: displayStyle,
    fontSize: size * scale,
    height: height ?? displayHeight,
    letterSpacing: displayTracking,
    leadingDistribution: TextLeadingDistribution.even,
  );
  TextStyle u(double size, FontWeight w, {double height = 1.3, double tracking = 0}) => TextStyle(
    fontFamily: ui,
    fontWeight: w,
    fontSize: size,
    height: height,
    letterSpacing: uiTracking + tracking,
    leadingDistribution: TextLeadingDistribution.even,
  );
  return ReadrType(
    displayFamily: display,
    uiFamily: ui,
    hero: d(40),
    display: d(32),
    headline: d(22, height: 1.15),
    title: u(18, FontWeight.w600, height: 1.25),
    body: u(15.5, FontWeight.w400, height: 1.45),
    bodyStrong: u(15.5, FontWeight.w600, height: 1.45),
    label: u(15, FontWeight.w500, height: 1.2),
    caption: u(13.5, FontWeight.w400, height: 1.35),
    overline: u(12, FontWeight.w600, height: 1.2, tracking: 1.1),
    tab: u(19, FontWeight.w400, height: 1.1),
    tabActive: u(30, FontWeight.w500, height: 1.1),
    numeric: d(44, height: 1.0),
  );
}

/// Material [ThemeData] derived purely from tokens, so stock Material widgets
/// (switches, sliders, dialogs, text fields, snack bars…) follow the theme too.
ThemeData buildThemeData(ReadrThemeSpec spec) {
  final t = spec.tokens;
  final c = t.colors;
  final type = t.text;
  final scheme = ColorScheme(
    brightness: t.brightness,
    primary: c.accent,
    onPrimary: c.onAccent,
    secondary: c.card,
    onSecondary: c.onCard,
    tertiary: c.chipSelected,
    onTertiary: c.onChipSelected,
    error: c.danger,
    onError: c.onDanger,
    surface: c.surface,
    onSurface: c.onSurface,
    onSurfaceVariant: c.onSurfaceMuted,
    surfaceContainerLowest: c.surfaceRaised,
    surfaceContainerLow: c.surfaceRaised,
    surfaceContainer: c.surface,
    surfaceContainerHigh: c.surface,
    surfaceContainerHighest: c.sunken,
    outline: c.outline,
    outlineVariant: c.divider,
    shadow: c.shadow,
    scrim: c.scrim,
    inverseSurface: c.onSurface,
    onInverseSurface: c.surface,
    inversePrimary: c.onAccent,
  );
  final textTheme = TextTheme(
    displayLarge: type.hero,
    displayMedium: type.display,
    displaySmall: type.headline,
    headlineLarge: type.display,
    headlineMedium: type.headline,
    headlineSmall: type.title,
    titleLarge: type.title,
    titleMedium: type.bodyStrong,
    titleSmall: type.label,
    bodyLarge: type.body,
    bodyMedium: type.body,
    bodySmall: type.caption,
    labelLarge: type.label,
    labelMedium: type.caption,
    labelSmall: type.overline,
  ).apply(bodyColor: c.onSurface, displayColor: c.onSurface);

  final controlShape = RoundedRectangleBorder(borderRadius: t.shape.controlRadius);
  return ThemeData(
    useMaterial3: true,
    brightness: t.brightness,
    colorScheme: scheme,
    fontFamily: type.uiFamily,
    textTheme: textTheme,
    scaffoldBackgroundColor: c.canvasBottom,
    canvasColor: c.surface,
    dividerColor: c.divider,
    splashFactory: InkSparkle.splashFactory,
    extensions: [t],
    visualDensity: VisualDensity.standard,
    materialTapTargetSize: MaterialTapTargetSize.padded,
    focusColor: c.focus.withValues(alpha: 0.18),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: c.accent,
      selectionColor: c.selection,
      selectionHandleColor: c.accent,
    ),
    iconTheme: IconThemeData(color: c.onSurface, size: 24),
    dividerTheme: DividerThemeData(color: c.divider, thickness: 1, space: 1),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? c.onAccent : c.onSurfaceMuted,
      ),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.accent : c.sunken),
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? c.accent : c.outline,
      ),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: c.accent,
      inactiveTrackColor: c.sunken,
      thumbColor: c.accent,
      overlayColor: c.accent.withValues(alpha: 0.14),
      valueIndicatorColor: c.accent,
      valueIndicatorTextStyle: type.label.copyWith(color: c.onAccent),
      trackHeight: 6,
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: c.accent,
      linearTrackColor: c.sunken,
      circularTrackColor: c.sunken,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.sunken,
      hintStyle: type.body.copyWith(color: c.onSurfaceMuted),
      labelStyle: type.label.copyWith(color: c.onSurfaceMuted),
      contentPadding: EdgeInsets.symmetric(horizontal: t.space.lg, vertical: t.space.md),
      border: OutlineInputBorder(borderRadius: t.shape.controlRadius, borderSide: BorderSide.none),
      focusedBorder: OutlineInputBorder(
        borderRadius: t.shape.controlRadius,
        borderSide: BorderSide(color: c.focus, width: 2),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: t.shape.controlRadius,
        borderSide: BorderSide(color: c.danger, width: 1.5),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: c.accent,
        foregroundColor: c.onAccent,
        textStyle: type.label,
        shape: controlShape,
        minimumSize: Size(t.space.hitTarget, t.space.hitTarget),
        padding: EdgeInsets.symmetric(horizontal: t.space.xl, vertical: t.space.md),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: c.onSurface,
        textStyle: type.label,
        shape: controlShape,
        minimumSize: Size(t.space.hitTarget, t.space.hitTarget),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: c.onSurface,
        textStyle: type.label,
        shape: controlShape,
        side: BorderSide(color: c.outline),
        minimumSize: Size(t.space.hitTarget, t.space.hitTarget),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(minimumSize: Size(t.space.hitTarget, t.space.hitTarget)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.surface,
      modalBackgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: t.shape.sheetRadius),
      showDragHandle: true,
      dragHandleColor: c.onSurfaceMuted.withValues(alpha: 0.5),
      modalBarrierColor: c.scrim,
      clipBehavior: Clip.antiAlias,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(t.shape.sheet)),
      titleTextStyle: type.headline.copyWith(color: c.onSurface),
      contentTextStyle: type.body.copyWith(color: c.onSurfaceMuted),
      barrierColor: c.scrim,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: c.onSurface,
      contentTextStyle: type.label.copyWith(color: c.surface),
      // The accent is tuned for surfaces, not for this inverted bar.
      actionTextColor: c.surface,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: t.shape.controlRadius),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: c.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      textStyle: type.label.copyWith(color: c.onSurface),
      shape: RoundedRectangleBorder(borderRadius: t.shape.controlRadius),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(color: c.onSurface, borderRadius: t.shape.controlRadius),
      textStyle: type.caption.copyWith(color: c.surface),
    ),
    scrollbarTheme: ScrollbarThemeData(
      thumbColor: WidgetStatePropertyAll(c.onSurfaceMuted.withValues(alpha: 0.4)),
      radius: Radius.circular(t.shape.chip),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      },
    ),
  );
}

import 'package:material_ui/material_ui.dart';

import '../theme_spec.dart';
import '../tokens.dart';
import 'motion_presets.dart';

/// Ink-blue night theme with apricot accents, separated by fills not shadows.
final nocturneTheme = ReadrThemeSpec(
  id: 'nocturne',
  name: 'Nocturne',
  tagline: 'Ink blue & apricot – for the night',
  tokens: ReadrTokens(
    id: 'nocturne',
    brightness: Brightness.dark,
    colors: const ReadrColors(
      canvasTop: Color(0xFF0E1016),
      canvasBottom: Color(0xFF171B26),
      onCanvas: Color(0xFFEDE9E3),
      onCanvasMuted: Color(0xFF9AA0AE),
      surface: Color(0xFF191D28),
      surfaceRaised: Color(0xFF222736),
      onSurface: Color(0xFFEDE9E3),
      onSurfaceMuted: Color(0xFFA3A9B6),
      sunken: Color(0xFF12151D),
      card: Color(0xFF1E2433),
      onCard: Color(0xFFEDE9E3),
      onCardMuted: Color(0xFFA9AFBD),
      accent: Color(0xFFF2B880),
      onAccent: Color(0xFF1A1206),
      chip: Color(0x00000000),
      onChip: Color(0xFFEDE9E3),
      chipSelected: Color(0xFF2A3142),
      onChipSelected: Color(0xFFF2B880),
      chrome: Color(0xE61E2433),
      onChrome: Color(0xFFEDE9E3),
      onChromeMuted: Color(0xFF8E95A3),
      divider: Color(0x24EDE9E3),
      outline: Color(0x1AEDE9E3),
      focus: Color(0xFFF2B880),
      focusHalo: Color(0xFF0E1016),
      scrim: Color(0x99000000),
      shadow: Color(0x80000000),
      danger: Color(0xFFFF8A80),
      onDanger: Color(0xFF2B0000),
      success: Color(0xFF7BD88F),
      onSuccess: Color(0xFF0B2A14),
      paper: Color(0xFF14171F),
      ink: Color(0xFFD8D4CC),
      inkMuted: Color(0xFF8E95A3),
      selection: Color(0x4DF2B880),
    ),
    text: buildType(
      display: Fonts.fraunces,
      ui: Fonts.manrope,
      displayWeight: FontWeight.w800,
      displayTracking: -0.4,
      scale: 0.96,
    ),
    shape: const ReadrShape(control: 14, chip: 999, cover: 12, card: 24, sheet: 28),
    space: ReadrSpace.scaled(1),
    motion: MotionPresets.lively,
    depth: const ReadrDepth(
      separation: Separation.fill,
      shadowColor: Color(0x80000000),
      hairline: Color(0x1FEDE9E3),
      glassBlur: 24,
    ),
  ),
);

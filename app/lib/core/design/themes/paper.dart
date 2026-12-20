import 'package:flutter/material.dart';

import '../theme_spec.dart';
import '../tokens.dart';
import 'motion_presets.dart';

/// Calm editorial theme: cream paper, hairlines, Instrument Serif, terracotta.
final paperTheme = ReadrThemeSpec(
  id: 'paper',
  name: 'Papier',
  tagline: 'Creme & Terrakotta – ruhig wie ein Feuilleton',
  tokens: ReadrTokens(
    id: 'paper',
    brightness: Brightness.light,
    colors: const ReadrColors(
      canvasTop: Color(0xFFF5F0E6),
      canvasBottom: Color(0xFFEDE5D6),
      onCanvas: Color(0xFF1C1B19),
      onCanvasMuted: Color(0xFF5D574D),
      surface: Color(0xFFFBF8F2),
      surfaceRaised: Color(0xFFFFFFFF),
      onSurface: Color(0xFF1C1B19),
      onSurfaceMuted: Color(0xFF625B50),
      sunken: Color(0xFFEFE9DD),
      card: Color(0xFFFFFDF8),
      onCard: Color(0xFF1C1B19),
      onCardMuted: Color(0xFF625B50),
      accent: Color(0xFFB8482A),
      onAccent: Color(0xFFFFF8F2),
      chip: Color(0x00FFFFFF),
      onChip: Color(0xFF1C1B19),
      chipSelected: Color(0xFF1C1B19),
      onChipSelected: Color(0xFFF5F0E6),
      chrome: Color(0xF2FFFDF8),
      onChrome: Color(0xFF1C1B19),
      onChromeMuted: Color(0xFF7A7367),
      divider: Color(0x241C1B19),
      outline: Color(0x1F1C1B19),
      focus: Color(0xFFB8482A),
      focusHalo: Color(0xFFFFFFFF),
      scrim: Color(0x591C1B19),
      shadow: Color(0x1F3B2F1E),
      danger: Color(0xFFA4262C),
      onDanger: Color(0xFFFFFFFF),
      success: Color(0xFF3F7D4E),
      onSuccess: Color(0xFFFFFFFF),
      paper: Color(0xFFF8F3E8),
      ink: Color(0xFF2B2722),
      inkMuted: Color(0xFF6A6358),
      selection: Color(0x40B8482A),
    ),
    text: buildType(
      display: Fonts.instrumentSerif,
      ui: Fonts.inter,
      displayTracking: -0.2,
      displayHeight: 1.0,
      scale: 1.12,
    ),
    shape: const ReadrShape(control: 8, chip: 999, cover: 4, card: 12, sheet: 18),
    space: ReadrSpace.scaled(1.05),
    motion: MotionPresets.calm,
    depth: const ReadrDepth(
      separation: Separation.hairline,
      shadowColor: Color(0x1F3B2F1E),
      hairline: Color(0x291C1B19),
      glassBlur: 12,
    ),
  ),
);

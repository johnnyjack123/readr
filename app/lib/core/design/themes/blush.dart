import 'package:material_ui/material_ui.dart';

import '../theme_spec.dart';
import '../tokens.dart';
import 'motion_presets.dart';

/// The original design: rosé canvas, forest-green cards, Shrikhand titles.
final blushTheme = ReadrThemeSpec(
  id: 'blush',
  name: 'Blush',
  tagline: 'Rosé & forest green – the original design',
  tokens: ReadrTokens(
    id: 'blush',
    brightness: Brightness.light,
    colors: const ReadrColors(
      canvasTop: Color(0xFFEDC9D3),
      canvasBottom: Color(0xFFC7909E),
      onCanvas: Color(0xFF1E1A1C),
      onCanvasMuted: Color(0xFF3D3237),
      surface: Color(0xFFF7E6EB),
      surfaceRaised: Color(0xFFFFF5F8),
      onSurface: Color(0xFF1E1A1C),
      onSurfaceMuted: Color(0xFF5E4E55),
      sunken: Color(0xFFEBD3DA),
      card: Color(0xFF213F2C),
      onCard: Color(0xFFF6E1E6),
      onCardMuted: Color(0xFFD9C2C8),
      accent: Color(0xFF213F2C),
      onAccent: Color(0xFFF6E1E6),
      chip: Color(0x00FFFFFF),
      onChip: Color(0xFF1E1A1C),
      chipSelected: Color(0xA6FFFFFF),
      onChipSelected: Color(0xFF111010),
      chrome: Color(0xF0213F2C),
      onChrome: Color(0xFFF6E1E6),
      onChromeMuted: Color(0xB3F6E1E6),
      divider: Color(0x591E1A1C),
      outline: Color(0x2E1E1A1C),
      focus: Color(0xFF1E1A1C),
      focusHalo: Color(0xFFFFFFFF),
      scrim: Color(0x731E1A1C),
      shadow: Color(0x665B2A3A),
      danger: Color(0xFFB3261E),
      onDanger: Color(0xFFFFFFFF),
      success: Color(0xFF2E6B45),
      onSuccess: Color(0xFFFFFFFF),
      paper: Color(0xFFFBF4F1),
      ink: Color(0xFF221C1E),
      inkMuted: Color(0xFF6B5D62),
      selection: Color(0x40213F2C),
    ),
    text: buildType(display: Fonts.shrikhand, ui: Fonts.archivoNarrow, displayTracking: 0.6),
    shape: const ReadrShape(control: 14, chip: 999, cover: 14, card: 24, sheet: 28),
    space: ReadrSpace.scaled(1),
    motion: MotionPresets.lively,
    depth: const ReadrDepth(
      separation: Separation.shadow,
      shadowColor: Color(0x665B2A3A),
      hairline: Color(0x2E1E1A1C),
      glassBlur: 18,
    ),
  ),
);

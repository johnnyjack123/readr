import 'package:material_ui/material_ui.dart';

import '../theme_spec.dart';
import '../tokens.dart';
import 'motion_presets.dart';

/// Bold deep-teal theme with sand cards and coral accents.
final lagoonTheme = ReadrThemeSpec(
  id: 'lagoon',
  name: 'Lagoon',
  tagline: 'Deep teal, sand & coral',
  tokens: ReadrTokens(
    id: 'lagoon',
    brightness: Brightness.dark,
    colors: const ReadrColors(
      canvasTop: Color(0xFF0D4F4F),
      canvasBottom: Color(0xFF062F31),
      onCanvas: Color(0xFFF4ECDA),
      onCanvasMuted: Color(0xFFA9C8C2),
      surface: Color(0xFF0A3D3E),
      surfaceRaised: Color(0xFF0F4A4B),
      onSurface: Color(0xFFF4ECDA),
      onSurfaceMuted: Color(0xFFA9C8C2),
      sunken: Color(0xFF072E2F),
      card: Color(0xFFF4ECDA),
      onCard: Color(0xFF0A2F30),
      onCardMuted: Color(0xFF3F5F5C),
      accent: Color(0xFFFF7A59),
      onAccent: Color(0xFF2A0E05),
      chip: Color(0x00000000),
      onChip: Color(0xFFF4ECDA),
      chipSelected: Color(0xFFFF7A59),
      onChipSelected: Color(0xFF2A0E05),
      chrome: Color(0xF0F4ECDA),
      onChrome: Color(0xFF0A2F30),
      onChromeMuted: Color(0xFF4F6E6A),
      divider: Color(0x33F4ECDA),
      outline: Color(0x24F4ECDA),
      focus: Color(0xFFFFD166),
      focusHalo: Color(0xFF062F31),
      scrim: Color(0x99021617),
      shadow: Color(0x80011112),
      danger: Color(0xFFFF6B6B),
      onDanger: Color(0xFF2A0000),
      success: Color(0xFF6BE3B0),
      onSuccess: Color(0xFF032016),
      paper: Color(0xFFF6F0E2),
      ink: Color(0xFF12302F),
      inkMuted: Color(0xFF4F6E6A),
      selection: Color(0x4DFF7A59),
    ),
    text: buildType(
      display: Fonts.syne,
      ui: Fonts.spaceGrotesk,
      displayWeight: FontWeight.w800,
      displayTracking: -0.8,
      scale: 0.94,
    ),
    shape: const ReadrShape(control: 16, chip: 999, cover: 18, card: 30, sheet: 30),
    space: ReadrSpace.scaled(1),
    motion: MotionPresets.bouncy,
    depth: const ReadrDepth(
      separation: Separation.shadow,
      shadowColor: Color(0x80011112),
      hairline: Color(0x24F4ECDA),
      glassBlur: 20,
    ),
  ),
);

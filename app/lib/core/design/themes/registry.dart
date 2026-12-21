import '../theme_spec.dart';
import 'blush.dart';
import 'lagoon.dart';
import 'liquid.dart';
import 'nocturne.dart';
import 'paper.dart';

/// All available themes, in picker order.
///
/// To add a theme: copy one of the theme files, change its tokens and add it
/// here. Nothing else in the app needs to change.
final List<ReadrThemeSpec> readrThemes = [
  blushTheme,
  nocturneTheme,
  paperTheme,
  paperNightTheme,
  lagoonTheme,
  liquidTheme,
  liquidDarkTheme,
];

/// Theme used on first start and as fallback for unknown ids.
ReadrThemeSpec get defaultTheme => blushTheme;

ReadrThemeSpec themeById(String? id) => readrThemes.firstWhere((t) => t.id == id, orElse: () => defaultTheme);

import 'package:flutter/animation.dart';

import '../tokens.dart';

/// Shared motion personalities. Themes pick one instead of inventing timings.
abstract final class MotionPresets {
  /// Springy and quick – playful themes.
  static const lively = ReadrMotion(
    fast: Duration(milliseconds: 140),
    medium: Duration(milliseconds: 280),
    slow: Duration(milliseconds: 460),
    page: Duration(milliseconds: 380),
    enter: Curves.easeOutCubic,
    exit: Curves.easeInCubic,
    standard: Curves.easeInOutCubic,
    emphasized: Curves.easeOutBack,
  );

  /// Unhurried, no overshoot – editorial themes.
  static const calm = ReadrMotion(
    fast: Duration(milliseconds: 160),
    medium: Duration(milliseconds: 320),
    slow: Duration(milliseconds: 520),
    page: Duration(milliseconds: 420),
    enter: Curves.easeOutQuart,
    exit: Curves.easeInQuad,
    standard: Curves.easeInOutQuart,
    emphasized: Curves.easeOutQuart,
  );

  /// Snappy with a little bounce – bold themes.
  static const bouncy = ReadrMotion(
    fast: Duration(milliseconds: 130),
    medium: Duration(milliseconds: 260),
    slow: Duration(milliseconds: 440),
    page: Duration(milliseconds: 360),
    enter: Curves.easeOutQuint,
    exit: Curves.easeInCubic,
    standard: Curves.easeInOutCubicEmphasized,
    emphasized: Cubic(0.34, 1.56, 0.64, 1),
  );
}

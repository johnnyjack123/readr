import 'dart:async';

import 'package:flutter/services.dart';

/// Haptic feedback that honours the user's "Haptisches Feedback" setting.
/// `ReadrApp` keeps [enabled] in sync with the settings.
abstract final class Haptics {
  static bool enabled = true;

  static void selection() {
    if (enabled) unawaited(HapticFeedback.selectionClick());
  }

  static void light() {
    if (enabled) unawaited(HapticFeedback.lightImpact());
  }

  static void medium() {
    if (enabled) unawaited(HapticFeedback.mediumImpact());
  }
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../design/tokens.dart';

/// Screen background: the theme's canvas gradient plus matching system bar
/// icon brightness.
class CanvasBackground extends StatelessWidget {
  const CanvasBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = t.colors.canvasTop.computeLuminance() < 0.4;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarContrastEnforced: false,
      ),
      child: AnimatedContainer(
        duration: context.motion.slow,
        curve: context.motion.standard,
        decoration: BoxDecoration(gradient: t.canvasGradient),
        child: child,
      ),
    );
  }
}

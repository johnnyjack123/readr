import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../design/tokens.dart';

/// Screen background: the theme's canvas gradient (plus its colour lights,
/// if any) and matching system bar icon brightness.
class CanvasBackground extends StatelessWidget {
  const CanvasBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = t.colors.canvasTop.computeLuminance() < 0.4;
    final glows = t.canvasGlows;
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
        child: glows.isEmpty
            ? child
            : Stack(
                fit: StackFit.expand,
                children: [
                  // Its own layer: pages repainting above never repaint it.
                  RepaintBoundary(child: CustomPaint(painter: _GlowPainter(glows))),
                  child,
                ],
              ),
      ),
    );
  }
}

class _GlowPainter extends CustomPainter {
  const _GlowPainter(this.glows);

  final List<CanvasGlow> glows;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final side = size.shortestSide;
    for (final g in glows) {
      final center = g.center.withinRect(rect);
      final radius = side * g.radius;
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: [g.color, g.color.withValues(alpha: 0)],
            stops: const [0, 1],
          ).createShader(Rect.fromCircle(center: center, radius: radius)),
      );
    }
  }

  @override
  bool shouldRepaint(_GlowPainter old) => old.glows != glows;
}

import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../design/tokens.dart';

/// Circular progress used for goals and book progress.
class ProgressRing extends StatelessWidget {
  const ProgressRing({
    super.key,
    required this.value,
    this.size = 56,
    this.stroke = 6,
    this.color,
    this.track,
    this.child,
  });

  final double value;
  final double size;
  final double stroke;
  final Color? color;
  final Color? track;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final c = context.tokens.colors;
    final m = context.motion;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: value.clamp(0, 1)),
      duration: m.slow,
      curve: m.enter,
      builder: (context, v, _) => SizedBox.square(
        dimension: size,
        child: CustomPaint(
          painter: _RingPainter(v, stroke, color ?? c.accent, track ?? c.sunken),
          child: Center(child: child),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.value, this.stroke, this.color, this.track);

  final double value;
  final double stroke;
  final Color color;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final r = rect.deflate(stroke / 2);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(r, 0, math.pi * 2, false, p..color = track);
    if (value > 0) canvas.drawArc(r, -math.pi / 2, math.pi * 2 * value, false, p..color = color);
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.value != value || old.color != color || old.track != track || old.stroke != stroke;
}

/// Thin linear progress bar.
class ProgressLine extends StatelessWidget {
  const ProgressLine({super.key, required this.value, this.color, this.track, this.height = 4});

  final double value;
  final Color? color;
  final Color? track;
  final double height;

  @override
  Widget build(BuildContext context) {
    final c = context.tokens.colors;
    final m = context.motion;
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: SizedBox(
        height: height,
        child: Stack(
          children: [
            Positioned.fill(child: ColoredBox(color: track ?? c.sunken)),
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: value.clamp(0, 1)),
              duration: m.slow,
              curve: m.enter,
              builder: (context, v, _) => FractionallySizedBox(
                widthFactor: v,
                child: ColoredBox(color: color ?? c.accent),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Placeholder block shown while content loads; keeps layout stable.
class Skeleton extends StatefulWidget {
  const Skeleton({super.key, this.width, this.height, this.radius});

  final double? width;
  final double? height;
  final BorderRadius? radius;

  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (context.motion.reduced) {
      _c.stop();
    } else if (!_c.isAnimating) {
      // A loading shimmer is a genuine progress indicator, so it may loop.
      unawaited(_c.repeat());
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final base = t.colors.sunken;
    final hi = Color.lerp(base, t.colors.surfaceRaised, 0.6)!;
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) => Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          borderRadius: widget.radius ?? t.shape.controlRadius,
          gradient: LinearGradient(
            begin: Alignment(-1.5 + 3 * _c.value, 0),
            end: Alignment(-0.5 + 3 * _c.value, 0),
            colors: [base, hi, base],
          ),
        ),
      ),
    );
  }
}

/// Friendly empty state with an optional action.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
    this.onCanvas = true,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;
  final bool onCanvas;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = t.colors;
    final fg = onCanvas ? c.onCanvas : c.onSurface;
    final muted = onCanvas ? c.onCanvasMuted : c.onSurfaceMuted;
    return Center(
      child: Padding(
        padding: EdgeInsets.all(t.space.xxl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 88,
                height: 88,
                decoration: BoxDecoration(color: c.card, shape: BoxShape.circle),
                child: Icon(icon, size: 38, color: c.onCard),
              ),
              SizedBox(height: t.space.xl),
              Text(
                title,
                textAlign: TextAlign.center,
                style: t.text.headline.copyWith(color: fg),
              ),
              SizedBox(height: t.space.sm),
              Text(
                message,
                textAlign: TextAlign.center,
                style: t.text.body.copyWith(color: muted),
              ),
              if (action != null) ...[SizedBox(height: t.space.xl), action!],
            ],
          ),
        ),
      ),
    );
  }
}

/// Opens a themed modal sheet.
Future<T?> showReadrSheet<T>(BuildContext context, WidgetBuilder builder, {bool scrollable = true}) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: scrollable,
      // Above the shell's nav bar, which lives outside the branch navigators.
      useRootNavigator: true,
      useSafeArea: true,
      builder: builder,
    );

/// Shows a short message using the themed snack bar.
///
/// It goes away on its own even with an [action]: Flutter keeps such snack
/// bars until they are dismissed, which left notices over the reader's
/// scrubber. Only with a screen reader do they stay, so the action can be
/// reached.
void toast(BuildContext context, String message, {String? action, VoidCallback? onAction}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        persist: MediaQuery.accessibleNavigationOf(context),
        // An offer (jump, back to the original) gets time to be read and taken.
        duration: Duration(seconds: action == null ? 4 : 8),
        action: action == null ? null : SnackBarAction(label: action, onPressed: onAction ?? () {}),
      ),
    );
}

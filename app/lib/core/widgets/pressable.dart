import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../design/tokens.dart';
import 'focus_ring.dart';
import 'glass.dart';
import '../util/haptics.dart';

/// Tap target that answers a press by scaling: buttons grow a little (a
/// [pressedScale] above 1), cards and tiles sink (below 1). So every
/// pressable thing in the app feels the same.
///
/// With [bulge], a button on a glass bar ([GlassSurface]) also swells the bar
/// around itself while pressed: a drop of the bar's glass, slightly thicker
/// than the bar, grows behind it and melts back on release.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.onSecondaryTap,
    this.radius,
    this.semanticLabel,
    this.pressedScale = 0.97,
    this.bulge = false,
    this.haptic = false,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Right click, where a mouse opens what a long press opens by touch.
  final VoidCallback? onSecondaryTap;
  final BorderRadius? radius;
  final String? semanticLabel;
  final double pressedScale;
  final bool bulge;
  final bool haptic;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> with SingleTickerProviderStateMixin {
  late final _press = AnimationController(vsync: this);
  CurvedAnimation? _curved;
  bool _down = false;
  bool _hover = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final m = context.motion;
    _press
      ..duration = m.fast
      ..reverseDuration = m.medium;
    // Growing may overshoot a touch; on release it settles back the same way.
    final grow = m.emphasized;
    if (_curved?.curve != grow) {
      _curved?.dispose();
      _curved = CurvedAnimation(parent: _press, curve: grow, reverseCurve: grow.flipped);
    }
  }

  @override
  void dispose() {
    _curved?.dispose();
    _press.dispose();
    super.dispose();
  }

  void _pressDown() {
    _down = true;
    unawaited(_press.forward());
  }

  /// A quick tap still shows the whole press before letting go.
  void _release() {
    _down = false;
    if (_press.status == AnimationStatus.forward) {
      _press.forward().whenCompleteOrCancel(() {
        if (!_down && mounted) unawaited(_press.reverse());
      });
    } else {
      unawaited(_press.reverse());
    }
  }

  void _tap() {
    if (widget.haptic) Haptics.selection();
    widget.onTap?.call();
  }

  @override
  Widget build(BuildContext context) {
    final m = context.motion;
    final enabled = widget.onTap != null || widget.onLongPress != null;
    final surface = widget.bulge && !m.reduced ? GlassSurface.maybeOf(context) : null;
    final press = _curved!;
    Widget content = AnimatedScale(
      // Hovering lifts a little; pressing is driven below.
      scale: _hover && !_down ? 1.01 : 1.0,
      duration: m.medium,
      curve: m.standard,
      child: widget.child,
    );
    if (!m.reduced) {
      content = AnimatedBuilder(
        animation: press,
        child: content,
        builder: (context, child) => Transform.scale(scale: 1 + (widget.pressedScale - 1) * press.value, child: child),
      );
    }
    if (surface != null) {
      content = Stack(
        clipBehavior: Clip.none,
        children: [
          _Bulge(press: press, reach: surface.inset + context.tokens.space.xs),
          content,
        ],
      );
    }
    return Semantics(
      button: enabled,
      enabled: enabled,
      label: widget.semanticLabel,
      child: FocusRing(
        radius: widget.radius ?? context.tokens.shape.controlRadius,
        onActivate: widget.onTap == null ? null : _tap,
        child: MouseRegion(
          cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: enabled ? (_) => _pressDown() : null,
            onTapUp: enabled ? (_) => _release() : null,
            onTapCancel: enabled ? _release : null,
            onTap: widget.onTap == null ? null : _tap,
            onSecondaryTap: widget.onSecondaryTap,
            onLongPress: widget.onLongPress == null
                ? null
                : () {
                    Haptics.medium();
                    widget.onLongPress!();
                  },
            child: content,
          ),
        ),
      ),
    );
  }
}

/// The drop of glass behind a pressed button on a bar. It reaches [reach]
/// past the button on every side, which is a little past the bar's edges,
/// so the bar looks thicker where the finger is. Must sit directly in a
/// [Stack] around the button.
class _Bulge extends StatelessWidget {
  const _Bulge({required this.press, required this.reach});

  final Animation<double> press;
  final double reach;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: press,
      builder: (context, _) {
        final v = press.value;
        // Nothing to draw (and no glass pane to keep) at rest.
        if (v <= 0.001) return const Positioned(left: 0, top: 0, width: 0, height: 0, child: SizedBox.shrink());
        final grown = reach * v;
        return Positioned(
          left: -grown,
          right: -grown,
          top: -grown,
          bottom: -grown,
          child: IgnorePointer(
            child: Opacity(
              opacity: (v * 2.5).clamp(0.0, 1.0),
              child: LayoutBuilder(
                builder: (context, box) {
                  final r = math.max(0.0, math.min(box.maxWidth, box.maxHeight) / 2);
                  return Glass(radius: BorderRadius.circular(r), level: 1, child: const SizedBox.expand());
                },
              ),
            ),
          ),
        );
      },
    );
  }
}

import 'package:flutter/material.dart';

import '../design/tokens.dart';
import 'focus_ring.dart';
import '../util/haptics.dart';

/// Tap target that sinks slightly while pressed. Used for cards, tiles and
/// custom buttons so every pressable thing in the app feels the same.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.radius,
    this.semanticLabel,
    this.pressedScale = 0.97,
    this.haptic = false,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final BorderRadius? radius;
  final String? semanticLabel;
  final double pressedScale;
  final bool haptic;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;
  bool _hover = false;

  void _tap() {
    if (widget.haptic) Haptics.selection();
    widget.onTap?.call();
  }

  @override
  Widget build(BuildContext context) {
    final m = context.motion;
    final enabled = widget.onTap != null || widget.onLongPress != null;
    final scale = _down ? widget.pressedScale : (_hover ? 1.01 : 1.0);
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
            onTapDown: enabled ? (_) => setState(() => _down = true) : null,
            onTapUp: enabled ? (_) => setState(() => _down = false) : null,
            onTapCancel: enabled ? () => setState(() => _down = false) : null,
            onTap: widget.onTap == null ? null : _tap,
            onLongPress: widget.onLongPress == null
                ? null
                : () {
                    Haptics.medium();
                    widget.onLongPress!();
                  },
            child: AnimatedScale(
              scale: scale,
              duration: _down ? m.fast : m.medium,
              curve: _down ? m.exit : m.emphasized,
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

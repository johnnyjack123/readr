import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../design/tokens.dart';

/// A tool panel the reader can drag anywhere inside its parent.
///
/// It starts centred at the bottom and stays fully on screen. [builder]
/// receives a grip that shows the panel can be moved; dragging anywhere on
/// the panel moves it too, taps still reach its buttons.
class FloatingPanel extends StatefulWidget {
  const FloatingPanel({super.key, required this.visible, required this.builder, this.margin = EdgeInsets.zero});

  final bool visible;
  final Widget Function(BuildContext context, Widget grip) builder;

  /// Space the panel keeps from the parent's edges (system insets, bars).
  final EdgeInsets margin;

  @override
  State<FloatingPanel> createState() => _FloatingPanelState();
}

class _FloatingPanelState extends State<FloatingPanel> {
  final _panel = GlobalKey();

  /// Top-left corner chosen by dragging; null until the first drag.
  Offset? _pos;

  Offset? _current() {
    final panel = _panel.currentContext?.findRenderObject() as RenderBox?;
    final parent = context.findRenderObject() as RenderBox?;
    if (panel == null || parent == null || !panel.hasSize) return null;
    return panel.localToGlobal(Offset.zero, ancestor: parent);
  }

  void _start(DragStartDetails _) => _pos = _current() ?? _pos;

  void _move(DragUpdateDetails d) {
    final p = _pos;
    if (p != null) setState(() => _pos = p + d.delta);
  }

  // Snap the stored position back to where the layout clamped it, so a drag
  // past the edge does not have to be undone before the panel moves again.
  void _end(DragEndDetails _) => _pos = _current() ?? _pos;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final m = context.motion;
    final grip = MouseRegion(
      cursor: SystemMouseCursors.grab,
      child: SizedBox(
        width: t.space.lg + t.space.xs,
        height: t.space.hitTarget,
        child: Icon(LucideIcons.gripVertical, size: 18, color: t.colors.onChromeMuted),
      ),
    );
    return CustomSingleChildLayout(
      delegate: _PanelLayout(_pos, widget.margin),
      child: IgnorePointer(
        ignoring: !widget.visible,
        child: AnimatedOpacity(
          opacity: widget.visible ? 1 : 0,
          duration: widget.visible ? m.medium : m.exitOf(m.medium),
          curve: widget.visible ? m.enter : m.exit,
          child: AnimatedScale(
            scale: widget.visible ? 1 : 0.92,
            duration: widget.visible ? m.medium : m.exitOf(m.medium),
            curve: widget.visible ? m.emphasized : m.exit,
            child: GestureDetector(
              key: _panel,
              onPanStart: _start,
              onPanUpdate: _move,
              onPanEnd: _end,
              child: widget.builder(context, grip),
            ),
          ),
        ),
      ),
    );
  }
}

class _PanelLayout extends SingleChildLayoutDelegate {
  _PanelLayout(this.pos, this.margin);

  final Offset? pos;
  final EdgeInsets margin;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) => constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size child) {
    final maxX = math.max(margin.left, size.width - child.width - margin.right);
    final maxY = math.max(margin.top, size.height - child.height - margin.bottom);
    final p = pos ?? Offset((size.width - child.width) / 2, maxY);
    return Offset(p.dx.clamp(margin.left, maxX), p.dy.clamp(margin.top, maxY));
  }

  @override
  bool shouldRelayout(_PanelLayout old) => old.pos != pos || old.margin != margin;
}

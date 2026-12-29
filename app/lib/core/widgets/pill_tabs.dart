import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../design/tokens.dart';
import 'pressable.dart';
import '../util/haptics.dart';

/// Category tabs from the feed mockup: the active tab grows into a pill while
/// the others stay small; the strip scrolls to keep the active tab centred.
class PillTabs extends StatefulWidget {
  const PillTabs({
    super.key,
    required this.labels,
    required this.selected,
    required this.onSelect,
    this.onCanvas = true,
  });

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelect;

  /// Colours for the canvas (true) or for a surface (false).
  final bool onCanvas;

  @override
  State<PillTabs> createState() => _PillTabsState();
}

class _PillTabsState extends State<PillTabs> {
  final _keys = <int, GlobalKey>{};
  final _scroll = ScrollController();

  @override
  void didUpdateWidget(PillTabs old) {
    super.didUpdateWidget(old);
    if (old.selected != widget.selected) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _reveal());
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(animate: false));
  }

  void _reveal({bool animate = true}) {
    final ctx = _keys[widget.selected]?.currentContext;
    if (ctx == null || !mounted) return;
    final m = context.motion;
    unawaited(
      Scrollable.ensureVisible(ctx, alignment: 0.5, duration: animate ? m.slow : Duration.zero, curve: m.standard),
    );
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = t.colors;
    final m = context.motion;
    final fg = widget.onCanvas ? c.onCanvas : c.onSurface;
    return SingleChildScrollView(
      controller: _scroll,
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.symmetric(horizontal: t.space.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          for (var i = 0; i < widget.labels.length; i++)
            Pressable(
              key: _keys.putIfAbsent(i, GlobalKey.new),
              radius: t.shape.chipRadius,
              semanticLabel: widget.labels[i],
              pressedScale: 1.06,
              onTap: () {
                Haptics.selection();
                widget.onSelect(i);
              },
              child: AnimatedContainer(
                duration: m.medium,
                curve: m.emphasized,
                margin: EdgeInsets.symmetric(horizontal: t.space.xxs),
                padding: EdgeInsets.symmetric(
                  horizontal: i == widget.selected ? t.space.lg + t.space.xs : t.space.md,
                  vertical: i == widget.selected ? t.space.sm : t.space.md,
                ),
                decoration: BoxDecoration(
                  color: i == widget.selected ? c.chipSelected : c.chip,
                  borderRadius: t.shape.chipRadius,
                ),
                child: AnimatedDefaultTextStyle(
                  duration: m.medium,
                  curve: m.standard,
                  style: (i == widget.selected ? t.text.tabActive : t.text.tab).copyWith(
                    color: i == widget.selected ? c.onChipSelected : fg,
                  ),
                  child: Text(widget.labels[i], maxLines: 1),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../design/tokens.dart';
import '../util/haptics.dart';
import 'pressable.dart';

/// Single-choice row of chips (feed categories, library filters).
///
/// Scrolls horizontally and runs edge to edge, with the first chip aligned
/// to the screen gutter; the selected chip is scrolled into view. Chips are
/// 36 pt tall inside a 44 pt hit area.
class ChipBar extends StatefulWidget {
  const ChipBar({super.key, required this.labels, required this.selected, required this.onSelect});

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  State<ChipBar> createState() => _ChipBarState();
}

class _ChipBarState extends State<ChipBar> {
  final _keys = <int, GlobalKey>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(animate: false));
  }

  @override
  void didUpdateWidget(ChipBar old) {
    super.didUpdateWidget(old);
    if (old.selected != widget.selected) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _reveal());
    }
  }

  void _reveal({bool animate = true}) {
    final ctx = _keys[widget.selected]?.currentContext;
    if (ctx == null || !mounted) return;
    final m = context.motion;
    Scrollable.ensureVisible(
      ctx,
      alignment: 0.5,
      alignmentPolicy: ScrollPositionAlignmentPolicy.explicit,
      duration: animate ? m.medium : Duration.zero,
      curve: m.standard,
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = t.colors;
    final m = context.motion;
    const chipHeight = 36.0;
    return SizedBox(
      height: t.space.hitTarget,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: t.space.gutter),
        itemCount: widget.labels.length,
        separatorBuilder: (_, _) => SizedBox(width: t.space.sm),
        itemBuilder: (context, i) {
          final sel = i == widget.selected;
          return Center(
            key: _keys.putIfAbsent(i, GlobalKey.new),
            child: Pressable(
              onTap: () {
                if (sel) return;
                Haptics.selection();
                widget.onSelect(i);
              },
              radius: t.shape.chipRadius,
              semanticLabel: widget.labels[i],
              child: AnimatedContainer(
                duration: m.medium,
                curve: m.standard,
                height: chipHeight,
                padding: EdgeInsets.symmetric(horizontal: t.space.md + t.space.xxs),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: sel ? c.chipSelected : c.chip,
                  borderRadius: t.shape.chipRadius,
                  border: Border.all(color: sel ? c.chipSelected : c.outline),
                ),
                child: Text(
                  widget.labels[i],
                  maxLines: 1,
                  style: t.text.label.copyWith(
                    color: sel ? c.onChipSelected : c.onCanvas,
                    fontWeight: sel ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

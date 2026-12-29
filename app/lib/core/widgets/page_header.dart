import 'package:material_ui/material_ui.dart';

import '../design/tokens.dart';

/// Large title at the top of every main tab (Feed, Library, Stats, Profile).
///
/// One widget, so the title has the same size, weight and position on every
/// tab. Trailing [actions] are icon buttons; the row is shifted so their
/// icons, not their larger hit areas, line up with the screen gutter.
/// [bottom] holds controls that belong to the title (tabs, search, filters).
class PageHeader extends StatelessWidget {
  const PageHeader({super.key, required this.title, this.actions = const [], this.bottom, this.bottomBleeds = false});

  final String title;
  final List<Widget> actions;
  final Widget? bottom;

  /// Whether [bottom] runs edge to edge (horizontally scrolling chips) and
  /// handles the gutter itself.
  final bool bottomBleeds;

  /// Distance from the safe area to the title row, shared with screens that
  /// position content relative to the header.
  static double topInset(ReadrTokens t) => t.space.lg;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = t.colors;
    // IconBtn centres a 24 pt icon in a 44 pt target.
    final iconInset = (t.space.hitTarget - 24) / 2;
    final titleRow = ConstrainedBox(
      constraints: BoxConstraints(minHeight: t.space.hitTarget),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.text.display.copyWith(color: c.onCanvas),
              ),
            ),
          ),
          ...actions,
        ],
      ),
    );
    return Padding(
      padding: EdgeInsets.only(top: topInset(t)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: EdgeInsets.only(left: t.space.gutter, right: t.space.gutter - (actions.isEmpty ? 0 : iconInset)),
            child: titleRow,
          ),
          if (bottom != null) ...[
            SizedBox(height: t.space.md),
            if (bottomBleeds)
              bottom!
            else
              Padding(
                padding: EdgeInsets.symmetric(horizontal: t.space.gutter),
                child: bottom,
              ),
          ],
        ],
      ),
    );
  }
}

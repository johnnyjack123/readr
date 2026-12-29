import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/providers.dart' show LibraryItem;
import '../../core/design/tokens.dart';
import '../../core/util/format.dart';
import '../../core/widgets/widgets.dart';
import '../../data/models/models.dart';
import '../../l10n/l10n.dart';

/// Whether library tiles show a menu button. A mouse has no long press, so
/// the browser and the desktop apps get one; phones and tablets keep the
/// long press and stay uncluttered.
bool get libraryMenuButtons =>
    kIsWeb || !(defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

/// "PDF · 12.4 MB"; the size is left out while it is unknown.
String formatAndSize(Book b) => [b.format.label, if (b.fileSize > 0) Fmt.bytes(b.fileSize)].join(' · ');

/// The collections a book is in, as small labels: the first [max], then
/// "+N" for the rest, so a tile stays calm.
class CollectionBadges extends StatelessWidget {
  const CollectionBadges({super.key, required this.collections, this.onCover = false, this.max = 2});

  /// The book's collections in the order of the feed's tabs.
  final List<Collection> collections;

  /// Floats over a cover (raised chrome) instead of sitting on a card.
  final bool onCover;
  final int max;

  @override
  Widget build(BuildContext context) {
    if (collections.isEmpty) return const SizedBox.shrink();
    final t = context.tokens;
    final shown = collections.take(max).toList();
    final rest = collections.length - shown.length;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, col) in shown.indexed) ...[
          if (i > 0) SizedBox(width: t.space.xs),
          Flexible(child: _Badge(col.label, onCover: onCover)),
        ],
        if (rest > 0) ...[SizedBox(width: t.space.xs), _Badge('+$rest', onCover: onCover)],
      ],
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.text, {required this.onCover});

  final String text;
  final bool onCover;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = t.colors;
    return DecoratedBox(
      decoration: onCover
          ? t.depth.decoration(color: c.chrome, radius: t.shape.chipRadius)
          : BoxDecoration(color: c.sunken, borderRadius: t.shape.chipRadius),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: t.space.sm, vertical: t.space.xxs),
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: t.text.caption.copyWith(color: onCover ? c.onChrome : c.onSurface),
        ),
      ),
    );
  }
}

/// Progress, title, author and format under a cover in the library grid,
/// with the book's menu button when [onMenu] is set.
class BookTileInfo extends StatelessWidget {
  const BookTileInfo({super.key, required this.item, this.onMenu});

  final LibraryItem item;
  final VoidCallback? onMenu;

  static const double _progress = 3;

  /// Height of the info, so the grid sizes its rows to the text: long titles
  /// and large text sizes never overflow a tile.
  static double extent(BuildContext context, {required bool menu}) {
    final t = context.tokens;
    final base = DefaultTextStyle.of(context).style;
    final scaler = MediaQuery.textScalerOf(context);
    double height(TextStyle style, int lines) {
      final painter = TextPainter(
        text: TextSpan(text: List.filled(lines, 'Ag').join('\n'), style: base.merge(style)),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
      )..layout();
      final h = painter.height;
      painter.dispose();
      return h;
    }

    final caption = height(t.text.caption, 1);
    return t.space.sm * 2 +
        _progress +
        height(t.text.label, 2) +
        caption +
        math.max(caption, menu ? t.space.hitTarget : 0) +
        t.space.xxs;
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = t.colors;
    final b = item.book;
    final format = Text(
      formatAndSize(b),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: t.text.caption.copyWith(color: c.onCanvasMuted),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(height: t.space.sm),
        ProgressLine(
          value: item.percent,
          height: _progress,
          track: c.onCanvas.withValues(alpha: 0.12),
          color: c.onCanvas,
        ),
        SizedBox(height: t.space.sm),
        FitWordsText(b.title, maxLines: 2, style: t.text.label.copyWith(color: c.onCanvas)),
        if (b.author != null || b.siteName != null)
          Text(
            b.author ?? b.siteName!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: t.text.caption.copyWith(color: c.onCanvasMuted),
          ),
        if (onMenu == null)
          format
        else
          Row(
            children: [
              Expanded(child: format),
              IconBtn(
                icon: LucideIcons.ellipsis,
                label: context.l10n.commonDetails,
                color: c.onCanvasMuted,
                size: 20,
                onTap: onMenu,
              ),
            ],
          ),
      ],
    );
  }
}

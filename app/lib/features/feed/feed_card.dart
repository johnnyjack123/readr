import 'dart:ui' show ImageFilter, lerpDouble;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/providers.dart';
import '../../app/transitions.dart';
import '../../app/settings.dart';
import '../../app/sync.dart';
import '../../core/design/tokens.dart';
import '../../core/util/format.dart';
import '../../core/widgets/widgets.dart';
import '../../data/models/models.dart';
import '../../l10n/l10n.dart';
import '../common/cover.dart';

/// Feed card from the mockup. [expansion] morphs it between the compact
/// "title only" pill that peeks in from below (0) and the full card (1).
class FeedCard extends ConsumerWidget {
  const FeedCard({
    super.key,
    required this.item,
    required this.expansion,
    required this.parallax,
    required this.slotHeight,
    required this.onOpen,
    required this.onDetails,
  });

  final LibraryItem item;
  final double expansion;

  /// -1..1 offset of the card from the centre, used to drift the cover.
  final double parallax;
  final double slotHeight;
  final VoidCallback onOpen;
  final VoidCallback onDetails;

  List<String> _meta(AppLocalizations l, LibraryItem i) {
    final b = i.book;
    final lines = <String>[];
    if (b.format == BookFormat.article) {
      if (b.siteName != null) lines.add(l.feedCardSource(b.siteName!));
      if (b.author != null) lines.add(l.feedCardAuthor(b.author!));
      lines.add(l.feedCardSavedOn(Fmt.dateMs(b.addedAt)));
    } else {
      lines.add(b.author == null ? l.feedCardAuthorUnknown : l.feedCardAuthor(b.author!));
      final pub = Fmt.published(b.publishedDate);
      if (pub != null) lines.add(l.feedCardPublished(pub));
      if (b.pageCount != null) {
        lines.add(b.format.isFixedLayout ? l.feedCardPages(b.pageCount!) : l.feedCardPagesApprox(b.pageCount!));
      }
    }
    lines.add(i.isFinished ? l.feedCardFinished : l.feedCardProgress(Fmt.percent(i.percent)));
    if (i.readingSeconds > 0) {
      lines.add(l.feedCardReadingTime(Fmt.duration(i.readingSeconds)));
    } else if (b.estimatedMinutes != null) {
      lines.add(l.feedCardEstimate(Fmt.minutes(b.estimatedMinutes!)));
    }
    return lines;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final c = t.colors;
    final book = item.book;
    final mode = ref.watch(settingsProvider.select((s) => s.cardColor));
    final coverColor = mode == CardColorMode.cover && book.coverHash != null
        ? ref.watch(coverColorProvider((book.coverHash!, c.onCard))).value
        : null;
    final cardColor = coverColor ?? c.card;
    final e = expansion;
    final pad = t.space.lg;

    // Title height is measured so the compact state hugs the text exactly.
    final width = MediaQuery.sizeOf(context).width;
    final outer = width.clamp(0, 560) - 2 * t.space.gutter;
    final inner = outer - 2 * pad;
    // The compact card is 80 % wide (see FractionallySizedBox below).
    final compactInner = outer * 0.8 - 2 * pad;
    final titleStyle = fitWordsStyle(
      book.title,
      t.text.hero.copyWith(color: c.onCard),
      compactInner,
      MediaQuery.textScalerOf(context),
    );
    final tp = TextPainter(
      text: TextSpan(text: book.title, style: titleStyle),
      maxLines: 2,
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: lerpDouble(compactInner, inner, e)!);
    final titleH = tp.height;
    tp.dispose();
    final compactH = titleH + 2 * pad;
    final height = lerpDouble(compactH, slotHeight, e)!;
    final l = context.l10n;
    final metaLines = _meta(l, item);

    // Height follows the scroll position directly, so no implicit animation.
    final card = Container(
      height: height,
      decoration: t.depth.decoration(color: cardColor, radius: t.shape.cardRadius, level: 1),
      padding: EdgeInsets.all(pad),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: e < 0.02 || book.coverHash == null
                ? const SizedBox()
                : Opacity(
                    opacity: Curves.easeIn.transform(e),
                    child: _CoverStage(book: book, parallax: parallax, fade: cardColor),
                  ),
          ),
          SizedBox(height: t.space.md * e),
          Text(book.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: titleStyle),
          ClipRect(
            child: Align(
              alignment: Alignment.topCenter,
              heightFactor: e,
              child: Opacity(
                opacity: Curves.easeIn.transform(e),
                child: Padding(
                  padding: EdgeInsets.only(top: t.space.sm),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (final l in metaLines)
                              Text(
                                l,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: t.text.caption.copyWith(color: c.onCardMuted),
                              ),
                            SizedBox(height: t.space.sm),
                            ProgressLine(
                              value: item.percent,
                              color: c.onCard,
                              track: c.onCard.withValues(alpha: 0.18),
                              height: 3,
                            ),
                          ],
                        ),
                      ),
                      SizedBox(width: t.space.sm),
                      Column(
                        children: [
                          IconBtn(
                            icon: book.favorite ? LucideIcons.bookmarkCheck : LucideIcons.bookmark,
                            label: book.favorite ? l.bookUnsave : l.bookSave,
                            color: c.onCard,
                            active: book.favorite,
                            activeColor: c.onCard,
                            size: 28,
                            onTap: () => ref.read(libraryRepoProvider).toggleFavorite(book),
                          ),
                          IconBtn(
                            icon: item.isLocal ? LucideIcons.circleCheck : LucideIcons.circleArrowDown,
                            label: item.isLocal ? l.feedCardOffline : l.feedCardDownload,
                            color: c.onCard,
                            size: 28,
                            onTap: item.isLocal || !ref.read(syncProvider).signedIn
                                ? onDetails
                                : () {
                                    ref.read(syncProvider.notifier).setPinned(book.id, true);
                                    toast(context, l.feedCardDownloading(book.title));
                                  },
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );

    // The reader grows out of this card and shrinks back into it.
    late BuildContext cardContext;
    return Pressable(
      onTap: () {
        ReaderLaunch.from(cardContext, radius: t.shape.card);
        onOpen();
      },
      onLongPress: onDetails,
      radius: t.shape.cardRadius,
      semanticLabel: book.author == null
          ? l.feedCardOpen(book.title)
          : l.feedCardOpenByAuthor(book.title, book.author!),
      pressedScale: 0.985,
      child: FractionallySizedBox(
        widthFactor: lerpDouble(0.8, 1, e),
        child: Builder(
          builder: (context) {
            cardContext = context;
            return card;
          },
        ),
      ),
    );
  }
}

/// Shrinks [style] until the longest word of [title] fits [width], so long
/// German compounds never break mid-word. Never below 60 % of the design size.
/// Cover presented on a stage: a blurred backdrop made from a tiny decode of
/// the same image (nearly free in memory) with the real cover in portrait
/// format on top, so covers are never cropped by the wide card.
class _CoverStage extends ConsumerWidget {
  const _CoverStage({required this.book, required this.parallax, required this.fade});

  final Book book;
  final double parallax;
  final Color fade;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final blobs = ref.watch(servicesProvider).blobs;
    final local = ref.watch(localHashesProvider).value?.contains(book.coverHash) ?? false;
    // The stage sits one card padding inside the card: concentric corners.
    return ClipRRect(
      borderRadius: BorderRadius.circular(ReadrShape.concentric(t.shape.card, t.space.lg)),
      child: LayoutBuilder(
        builder: (context, box) {
          final coverH = box.maxHeight * 0.86;
          return Stack(
            fit: StackFit.expand,
            children: [
              if (local)
                ImageFiltered(
                  imageFilter: ImageFilter.blur(sigmaX: 18, sigmaY: 18, tileMode: TileMode.decal),
                  child: Transform.scale(
                    scale: 1.25,
                    child: Image(
                      image: ResizeImage(BlobImage(book.coverHash!, blobs), width: 48),
                      fit: BoxFit.cover,
                      filterQuality: FilterQuality.low,
                      gaplessPlayback: true,
                    ),
                  ),
                ),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [fade.withValues(alpha: 0.15), fade.withValues(alpha: 0.75)],
                  ),
                ),
              ),
              Center(
                child: Transform.translate(
                  offset: Offset(0, parallax * 18),
                  child: DecoratedBox(
                    decoration: BoxDecoration(borderRadius: t.shape.coverRadius, boxShadow: t.depth.shadows(3)),
                    child: Cover(book: book, height: coverH, width: coverH * 2 / 3),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

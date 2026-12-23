import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/painting.dart';
import 'package:image/image.dart' as img;

import '../document/doc_model.dart';
import 'reader_style.dart';

/// Placement of (part of) a block on a page.
class PageItem {
  const PageItem({
    required this.block,
    required this.start,
    required this.end,
    required this.top,
    required this.height,
    this.imageSize,
  });

  final int block;

  /// Character range of the block shown here (text blocks).
  final int start;
  final int end;
  final double top;
  final double height;

  /// Display size of an image block.
  final Size? imageSize;
}

class PageSlice {
  PageSlice(this.section, this.items, this.startOffset, this.endOffset);

  final int section;
  final List<PageItem> items;

  /// Section-relative character range covered by this page.
  final int startOffset;
  final int endOffset;

  /// Lowest point taken on the page, which is where a following section
  /// can run on.
  double get bottom => items.fold(0.0, (y, i) => math.max(y, i.top + i.height));
}

/// Reads image dimensions from file headers without decoding pixels.
Size? imageHeaderSize(Uint8List bytes) {
  try {
    final decoder = img.findDecoderForData(bytes);
    final info = decoder?.startDecode(bytes);
    if (info == null || info.width == 0 || info.height == 0) return null;
    return Size(info.width.toDouble(), info.height.toDouble());
  } on Object {
    return null;
  }
}

/// Measures blocks with [TextPainter] exactly the way they are painted, then
/// breaks them into pages. Paragraph parts are split at line boundaries with
/// widow/orphan control; headings keep with the following text; a picture
/// that would leave a large gap shrinks into it instead.
class Paginator {
  Paginator(this.style, this.contentSize, this.imageSizes);

  final ReaderStyle style;
  final Size contentSize;

  /// Intrinsic image sizes by resource key (missing → placeholder ratio).
  final Map<String, Size> imageSizes;

  static const pageMarkerHeight = 30.0;

  TextPainter _painter(DocBlock b, int start, double width) {
    final tp = TextPainter(
      text: style.span(b, start, b.text.length),
      textAlign: style.alignFor(b),
      textDirection: TextDirection.ltr,
      textScaler: TextScaler.noScaling,
    )..layout(maxWidth: math.max(10, width));
    return tp;
  }

  Size imageDisplaySize(DocBlock b, {double maxHeightFraction = 0.92}) {
    final intrinsic = imageSizes[b.src] ?? const Size(4, 3);
    final maxW = style.textWidth(b, contentSize.width);
    final maxH = contentSize.height * maxHeightFraction;
    // Small images (icons, ornaments) are not blown up beyond 2x.
    var w = math.min(maxW, intrinsic.width * 2);
    var h = w * intrinsic.height / intrinsic.width;
    if (h > maxH) {
      h = maxH;
      w = h * intrinsic.width / intrinsic.height;
    }
    return Size(w, h);
  }

  /// Height of every block for continuous (scroll) mode, including the space
  /// above it.
  List<double> measure(DocSection section) => [
    for (var i = 0; i < section.blocks.length; i++) _blockHeight(section, i),
  ];

  /// [measure] in slices of about [budget], yielding to the frames in
  /// between, so laying out a long section does not stall a scrolling view.
  Future<List<double>> measureSliced(DocSection section, {Duration budget = const Duration(milliseconds: 4)}) async {
    final heights = <double>[];
    final clock = Stopwatch()..start();
    for (var i = 0; i < section.blocks.length; i++) {
      if (clock.elapsed > budget) {
        await Future<void>.delayed(Duration.zero);
        clock.reset();
      }
      heights.add(_blockHeight(section, i));
    }
    return heights;
  }

  /// Height of block [i] with the space above it.
  double _blockHeight(DocSection section, int i) {
    final b = section.blocks[i];
    final spacing = style.spacingBefore(b, i == 0 ? null : section.blocks[i - 1]);
    final h = switch (b.kind) {
      BlockKind.image => imageDisplaySize(b, maxHeightFraction: 0.8).height,
      BlockKind.divider => style.fontSize * 2,
      BlockKind.pageMarker => pageMarkerHeight,
      _ => _textHeight(b),
    };
    return spacing + h;
  }

  double _textHeight(DocBlock b) {
    final tp = _painter(b, 0, style.textWidth(b, contentSize.width));
    // A disposed painter has no layout left to ask.
    final h = tp.height;
    tp.dispose();
    return h;
  }

  /// Breaks [section] into pages. With [startY] the first page begins that
  /// far down, below the end of the section before it on the same page.
  /// Height of the headings right after block [bi], with the space above
  /// each.
  double _headingsAfter(DocSection section, int bi) {
    var height = 0.0;
    for (var i = bi + 1; i < section.blocks.length && i <= bi + 2; i++) {
      final b = section.blocks[i];
      if (b.kind != BlockKind.heading) break;
      final tp = _painter(b, 0, style.textWidth(b, contentSize.width));
      height += style.spacingBefore(b, section.blocks[i - 1]) + tp.height;
      tp.dispose();
    }
    return height;
  }

  /// Lays [section] out on pages. [startY] is where it runs on below the
  /// section before; a section that starts a fresh page begins [drop] lower
  /// instead, which leaves its first page as empty above as it would be.
  List<PageSlice> paginate(DocSection section, {double startY = 0, double drop = 0}) {
    final pages = <PageSlice>[];
    final pageH = contentSize.height;
    var items = <PageItem>[];
    // A dropped start is still an empty page, only one that begins lower.
    var floor = startY > 0 ? 0.0 : math.min(drop, pageH * 0.25);
    var y = startY > 0 ? startY : floor;
    // Something is above on this page, from this section or the one before.
    bool occupied() => items.isNotEmpty || y > floor;
    DocBlock? prev;
    var pageStart = 0;

    void newPage(int endOffset) {
      pages.add(PageSlice(section.index, items, pageStart, endOffset));
      items = <PageItem>[];
      y = 0;
      floor = 0;
      pageStart = endOffset;
    }

    final bodyLine = style.fontSize * style.lineHeight;
    for (var bi = 0; bi < section.blocks.length; bi++) {
      final b = section.blocks[bi];
      // At the top of a page a box still needs its padding above the text.
      final topPad = b.boxed ? style.boxPad : 0.0;
      switch (b.kind) {
        case BlockKind.image || BlockKind.divider || BlockKind.pageMarker:
          var size = b.kind == BlockKind.image
              ? imageDisplaySize(b)
              : Size(contentSize.width, b.kind == BlockKind.divider ? style.fontSize * 2 : pageMarkerHeight);
          var spacing = occupied() ? style.spacingBefore(b, prev ?? b) : topPad;
          final room = pageH - y - spacing;
          if (size.height > room && occupied()) {
            // Moving the picture on would leave the rest of this page empty;
            // a somewhat smaller picture is the better trade.
            if (b.kind == BlockKind.image && room >= math.max(size.height * 0.6, pageH * 0.25)) {
              size = Size(size.width * room / size.height, room);
            } else {
              newPage(b.offset);
              spacing = topPad;
            }
          }
          items.add(
            PageItem(
              block: bi,
              start: 0,
              end: 0,
              top: y + spacing,
              height: size.height,
              imageSize: b.kind == BlockKind.image ? size : null,
            ),
          );
          y += spacing + size.height;
        default:
          final width = style.textWidth(b, contentSize.width);
          var start = 0;
          while (start < b.text.length) {
            final tp = _painter(b, start, width);
            final spacing = !occupied() ? topPad : (start > 0 ? 0.0 : style.spacingBefore(b, prev ?? b));
            final avail = pageH - y - spacing;
            // Headings need room for at least two lines of the text they
            // lead into, below any headings right after them (a title and
            // its deck), so none is left alone at the bottom of a page.
            final need = b.kind == BlockKind.heading
                ? tp.height + _headingsAfter(section, bi) + 2 * bodyLine
                : tp.height;
            if (need <= avail) {
              items.add(PageItem(block: bi, start: start, end: b.text.length, top: y + spacing, height: tp.height));
              y += spacing + tp.height;
              tp.dispose();
              break;
            }
            if (b.kind == BlockKind.heading) {
              final height = tp.height;
              tp.dispose();
              if (!occupied()) {
                // Not even a fresh page has the room: place it anyway, and
                // end the page if the heading alone fills it.
                items.add(
                  PageItem(
                    block: bi,
                    start: start,
                    end: b.text.length,
                    top: y + spacing,
                    height: math.min(height, pageH - y - spacing),
                  ),
                );
                y = math.min(y + spacing + height, pageH);
                if (height >= pageH) newPage(b.offset + b.text.length);
                break;
              }
              newPage(b.offset + start);
              continue;
            }
            final lines = tp.computeLineMetrics();
            var fit = 0;
            var used = 0.0;
            for (final l in lines) {
              if (used + l.height > avail + 0.5) break;
              used += l.height;
              fit++;
            }
            // Orphan: never leave a single first line at the bottom.
            if (fit == 1 && lines.length > 1) fit = 0;
            // Widow: never carry a single last line to the next page.
            if (fit > 1 && lines.length - fit == 1) fit--;
            if (fit == 0) {
              if (occupied()) {
                tp.dispose();
                newPage(b.offset + start);
                continue;
              }
              // Not even one line fits an empty page (huge font): force one.
              fit = 1;
            }
            var height = 0.0;
            for (var i = 0; i < fit; i++) {
              height += lines[i].height;
            }
            final splitAt = fit >= lines.length
                ? b.text.length
                : start + tp.getPositionForOffset(Offset(0, height + lines[fit].height / 2)).offset;
            tp.dispose();
            if (splitAt <= start) {
              // Defensive: guarantee progress.
              items.add(PageItem(block: bi, start: start, end: b.text.length, top: y + spacing, height: avail));
              newPage(b.offset + b.text.length);
              break;
            }
            items.add(PageItem(block: bi, start: start, end: splitAt, top: y + spacing, height: height));
            newPage(b.offset + splitAt);
            start = splitAt;
          }
      }
      prev = b;
    }
    if (items.isNotEmpty || pages.isEmpty) newPage(section.charCount);
    return pages;
  }
}

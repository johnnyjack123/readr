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
/// widow/orphan control; headings keep with the following text.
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
    final maxW = contentSize.width;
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
  List<double> measure(DocSection section) {
    final heights = <double>[];
    DocBlock? prev;
    for (final b in section.blocks) {
      final spacing = style.spacingBefore(b, prev);
      final h = switch (b.kind) {
        BlockKind.image => imageDisplaySize(b, maxHeightFraction: 0.8).height,
        BlockKind.divider => style.fontSize * 2,
        BlockKind.pageMarker => pageMarkerHeight,
        _ => _textHeight(b),
      };
      heights.add(spacing + h);
      prev = b;
    }
    return heights;
  }

  double _textHeight(DocBlock b) {
    final tp = _painter(b, 0, contentSize.width - style.indentFor(b));
    // A disposed painter has no layout left to ask.
    final h = tp.height;
    tp.dispose();
    return h;
  }

  List<PageSlice> paginate(DocSection section) {
    final pages = <PageSlice>[];
    final pageH = contentSize.height;
    var items = <PageItem>[];
    var y = 0.0;
    DocBlock? prev;
    var pageStart = 0;

    void newPage(int endOffset) {
      pages.add(PageSlice(section.index, items, pageStart, endOffset));
      items = <PageItem>[];
      y = 0;
      pageStart = endOffset;
    }

    final bodyLine = style.fontSize * style.lineHeight;
    for (var bi = 0; bi < section.blocks.length; bi++) {
      final b = section.blocks[bi];
      switch (b.kind) {
        case BlockKind.image || BlockKind.divider || BlockKind.pageMarker:
          final size = b.kind == BlockKind.image
              ? imageDisplaySize(b)
              : Size(contentSize.width, b.kind == BlockKind.divider ? style.fontSize * 2 : pageMarkerHeight);
          var spacing = items.isEmpty ? 0.0 : style.spacingBefore(b, prev);
          if (y + spacing + size.height > pageH && items.isNotEmpty) {
            newPage(b.offset);
            spacing = 0;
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
          final width = contentSize.width - style.indentFor(b);
          var start = 0;
          while (start < b.text.length) {
            final tp = _painter(b, start, width);
            var spacing = items.isEmpty ? 0.0 : style.spacingBefore(b, start == 0 ? prev : b);
            if (start > 0) spacing = 0;
            final avail = pageH - y - spacing;
            // Headings need room for at least two lines of following text.
            final need = b.kind == BlockKind.heading ? tp.height + 2 * bodyLine : tp.height;
            if (need <= avail) {
              items.add(PageItem(block: bi, start: start, end: b.text.length, top: y + spacing, height: tp.height));
              y += spacing + tp.height;
              tp.dispose();
              break;
            }
            if (b.kind == BlockKind.heading) {
              tp.dispose();
              if (items.isEmpty) {
                // A heading taller than a page: place it anyway.
                items.add(
                  PageItem(block: bi, start: start, end: b.text.length, top: 0, height: math.min(tp.height, pageH)),
                );
                newPage(b.offset + b.text.length);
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
              if (items.isNotEmpty) {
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

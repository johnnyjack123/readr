import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../document/doc_model.dart';
import '../engine/layout.dart';
import '../engine/reader_style.dart';

/// Loads image bytes from a reflow source lazily and decodes them at display
/// size only.
class SourceImage extends StatefulWidget {
  const SourceImage({super.key, required this.source, required this.src, required this.size, this.alt});

  final ReflowSource source;
  final String src;
  final Size size;
  final String? alt;

  @override
  State<SourceImage> createState() => _SourceImageState();
}

class _SourceImageState extends State<SourceImage> {
  Uint8List? _bytes;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    widget.source.resource(widget.src).then((b) {
      if (!mounted) return;
      setState(() {
        _bytes = b;
        _failed = b == null;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    if (_failed) {
      return SizedBox.fromSize(
        size: widget.size,
        child: Center(child: Text(widget.alt ?? '', textAlign: TextAlign.center)),
      );
    }
    final bytes = _bytes;
    return SizedBox.fromSize(
      size: widget.size,
      child: bytes == null
          ? const SizedBox()
          : Image.memory(
              bytes,
              cacheWidth: (widget.size.width * dpr).round(),
              fit: BoxFit.contain,
              gaplessPlayback: true,
              semanticLabel: widget.alt,
              errorBuilder: (context, _, _) => const SizedBox(),
            ),
    );
  }
}

/// Paints one text fragment. The full remaining text is laid out and clipped
/// to the measured height so justified lines stay justified across pages.
class FragmentText extends StatelessWidget {
  const FragmentText({
    super.key,
    required this.block,
    required this.start,
    required this.height,
    required this.style,
    this.highlights = const [],
  });

  final DocBlock block;
  final int start;
  final double height;
  final ReaderStyle style;
  final List<(int, int, Color)> highlights;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: ClipRect(
        child: OverflowBox(
          alignment: Alignment.topLeft,
          minHeight: 0,
          maxHeight: double.infinity,
          child: RichText(
            text: style.span(block, start, block.text.length, highlights: highlights),
            textAlign: style.alignFor(block),
            textScaler: TextScaler.noScaling,
          ),
        ),
      ),
    );
  }
}

/// Visual extras around a block (list marker, quote bar, ornaments).
class BlockFrame extends StatelessWidget {
  const BlockFrame({
    super.key,
    required this.block,
    required this.style,
    required this.child,
    required this.firstFragment,
    this.onPageMarker,
  });

  final DocBlock block;
  final ReaderStyle style;
  final Widget child;
  final bool firstFragment;
  final ValueChanged<int>? onPageMarker;

  @override
  Widget build(BuildContext context) {
    final indent = style.indentFor(block);
    switch (block.kind) {
      case BlockKind.listItem:
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Padding(
              padding: EdgeInsets.only(left: indent),
              child: child,
            ),
            if (firstFragment && block.marker != null)
              Positioned(
                left: indent - style.fontSize * 1.3,
                top: 0,
                child: Text(block.marker!, style: style.base.copyWith(color: style.inkMuted)),
              ),
          ],
        );
      case BlockKind.quote:
        return Padding(
          padding: EdgeInsets.only(left: indent),
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: style.accent.withValues(alpha: 0.5), width: 3)),
            ),
            child: Padding(
              padding: EdgeInsets.only(left: style.fontSize * 0.6),
              child: child,
            ),
          ),
        );
      case BlockKind.divider:
        return Center(
          child: Text(
            '⁂',
            style: style.base.copyWith(color: style.inkMuted, fontSize: style.fontSize * 1.2),
          ),
        );
      case BlockKind.pageMarker:
        return Center(
          child: Material(
            color: style.ink.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(99),
            child: InkWell(
              borderRadius: BorderRadius.circular(99),
              onTap: onPageMarker == null ? null : () => onPageMarker!(block.page ?? 1),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: style.fontSize * 0.8, vertical: 4),
                child: Text(
                  context.l10n.readerPageMarker(block.page ?? 1),
                  style: style.base.copyWith(fontSize: style.fontSize * 0.68, color: style.inkMuted, height: 1.2),
                ),
              ),
            ),
          ),
        );
      default:
        return child;
    }
  }
}

/// One section's share of a page. Usually a page shows one section; the
/// reflowed pages of a PDF run on, so a page can end one and begin the next.
class PagePart {
  const PagePart({required this.slice, required this.section, this.highlights = const {}});

  final PageSlice slice;
  final DocSection section;

  /// Block index → highlight ranges (block-relative).
  final Map<int, List<(int, int, Color)>> highlights;
}

/// A whole page of the paged reflow reader.
class ReflowPage extends StatelessWidget {
  const ReflowPage({
    super.key,
    required this.parts,
    required this.style,
    required this.source,
    required this.padding,
    required this.header,
    required this.footer,
    this.onPageMarker,
  });

  final List<PagePart> parts;
  final ReaderStyle style;
  final ReflowSource source;
  final EdgeInsets padding;
  final String header;
  final String footer;
  final ValueChanged<int>? onPageMarker;

  @override
  Widget build(BuildContext context) {
    final meta = style.base.copyWith(fontSize: style.fontSize * 0.62, color: style.inkMuted, height: 1.2);
    return ColoredBox(
      color: style.paper,
      child: Stack(
        children: [
          Positioned(
            left: padding.left,
            right: padding.right,
            top: padding.top - style.fontSize * 1.8,
            child: Text(header, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: meta),
          ),
          Positioned(
            left: padding.left,
            right: padding.right,
            bottom: padding.bottom - style.fontSize * 1.6,
            child: Text(footer, textAlign: TextAlign.center, style: meta),
          ),
          Positioned.fill(
            left: padding.left,
            right: padding.right,
            top: padding.top,
            bottom: padding.bottom,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                for (final part in parts)
                  for (final item in part.slice.items)
                    Positioned(left: 0, right: 0, top: item.top, child: _item(part, item)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _item(PagePart part, PageItem item) {
    final b = part.section.blocks[item.block];
    final Widget content = switch (b.kind) {
      BlockKind.image => Center(
        child: SourceImage(source: source, src: b.src!, size: item.imageSize!, alt: b.alt),
      ),
      BlockKind.divider || BlockKind.pageMarker => SizedBox(height: item.height),
      _ => FragmentText(
        block: b,
        start: item.start,
        height: item.height,
        style: style,
        highlights: part.highlights[item.block] ?? const [],
      ),
    };
    return BlockFrame(
      block: b,
      style: style,
      firstFragment: item.start == 0,
      onPageMarker: onPageMarker,
      child: content,
    );
  }
}

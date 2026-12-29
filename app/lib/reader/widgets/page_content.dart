import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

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
    unawaited(
      widget.source.resource(widget.src).then((b) {
        if (!mounted) return;
        setState(() {
          _bytes = b;
          _failed = b == null;
        });
      }),
    );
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
    final framed = _frame(context);
    return block.boxed
        ? Padding(
            padding: EdgeInsets.only(right: style.boxPad),
            child: framed,
          )
        : framed;
  }

  Widget _frame(BuildContext context) {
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
        return indent > 0
            ? Padding(
                padding: EdgeInsets.only(left: indent),
                child: child,
              )
            : child;
    }
  }
}

/// The fill of a tinted box behind one of its blocks. It reaches [above] and
/// [below] the block, so the fills of neighbouring boxed blocks meet; only
/// the [first] and [last] block of the box round their corners.
class BoxFill extends StatelessWidget {
  const BoxFill({
    super.key,
    required this.style,
    required this.above,
    required this.below,
    required this.first,
    required this.last,
    required this.child,
  });

  final ReaderStyle style;
  final double above;
  final double below;
  final bool first;
  final bool last;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final r = Radius.circular(style.fontSize * 0.5);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: 0,
          right: 0,
          top: -above,
          bottom: -below,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: style.boxFill,
              borderRadius: BorderRadius.vertical(top: first ? r : Radius.zero, bottom: last ? r : Radius.zero),
            ),
          ),
        ),
        child,
      ],
    );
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
                  for (final (top, bottom) in _boxes(part))
                    Positioned(
                      left: 0,
                      right: 0,
                      top: top,
                      height: bottom - top,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: style.boxFill,
                          borderRadius: BorderRadius.circular(style.fontSize * 0.5),
                        ),
                      ),
                    ),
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

  /// Top and bottom of the fill of each run of boxed blocks on this page.
  List<(double, double)> _boxes(PagePart part) {
    final out = <(double, double)>[];
    double? top;
    var bottom = 0.0;
    for (final item in part.slice.items) {
      if (part.section.blocks[item.block].boxed) {
        top ??= item.top - style.boxPad;
        bottom = item.top + item.height + style.boxPad;
      } else if (top != null) {
        out.add((top, bottom));
        top = null;
      }
    }
    if (top != null) out.add((top, bottom));
    return out;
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

/// A page in miniature, for a bookmark: the text from [offset] on, set the
/// way the reader sets it and scaled down. Pictures show as a tinted area,
/// which reads the same at this size and loads nothing.
class PagePreview extends StatefulWidget {
  const PagePreview({super.key, required this.load, required this.offset, required this.style, required this.width});

  final Future<DocSection> Function() load;
  final int offset;
  final ReaderStyle style;

  /// Text width of the reader's pages.
  final double width;

  @override
  State<PagePreview> createState() => _PagePreviewState();
}

class _PagePreviewState extends State<PagePreview> {
  late final Future<DocSection> _section = widget.load();

  @override
  Widget build(BuildContext context) {
    final style = widget.style;
    return FutureBuilder(
      future: _section,
      builder: (context, snap) {
        final s = snap.data;
        if (s == null || s.blocks.isEmpty) return ColoredBox(color: style.paper);
        final margin = style.fontSize * 1.5;
        final w = widget.width + 2 * margin;
        final first = s.blockAt(widget.offset);
        final children = <Widget>[];
        var chars = 0;
        DocBlock? prev;
        // About a page of text; the rest would be clipped anyway.
        for (var i = first; i < s.blocks.length && chars < 2500; i++) {
          final b = s.blocks[i];
          final start = i == first ? (widget.offset - b.offset).clamp(0, b.length) : 0;
          final spacing = style.spacingBefore(b, prev);
          if (prev != null) children.add(SizedBox(height: spacing));
          final Widget content = switch (b.kind) {
            BlockKind.image => SizedBox(
              height: widget.width * 0.6,
              child: ColoredBox(color: style.ink.withValues(alpha: 0.08)),
            ),
            BlockKind.divider || BlockKind.pageMarker => SizedBox(height: style.fontSize * 2),
            _ => BlockFrame(
              block: b,
              style: style,
              firstFragment: start == 0,
              child: RichText(
                text: style.span(b, start, b.text.length),
                textAlign: style.alignFor(b),
                textScaler: TextScaler.noScaling,
              ),
            ),
          };
          final next = i + 1 < s.blocks.length ? s.blocks[i + 1] : null;
          children.add(
            !b.boxed
                ? content
                : BoxFill(
                    style: style,
                    above: prev?.boxed ?? false ? spacing : style.boxPad,
                    below: next?.boxed ?? false ? 0 : style.boxPad,
                    first: !(prev?.boxed ?? false),
                    last: !(next?.boxed ?? false),
                    child: content,
                  ),
          );
          chars += b.length - start;
          prev = b;
        }
        return FittedBox(
          fit: BoxFit.cover,
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: w,
            height: w * 4 / 3,
            child: ColoredBox(
              color: style.paper,
              child: Padding(
                padding: EdgeInsets.all(margin),
                child: ClipRect(
                  child: OverflowBox(
                    alignment: Alignment.topLeft,
                    maxHeight: double.infinity,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: children,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

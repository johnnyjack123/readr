import 'dart:typed_data';
import 'dart:ui' show Size;

/// Kinds of blocks the reflow engine knows how to lay out.
enum BlockKind { paragraph, heading, quote, pre, listItem, caption, image, divider, pageMarker }

/// Inline style flags (bit set).
abstract final class Inline {
  static const bold = 1;
  static const italic = 2;
  static const code = 4;
  static const link = 8;
  static const sup = 16;
  static const sub = 32;
  static const underline = 64;
  static const strike = 128;
}

/// A styled range inside a block's plain text.
class InlineRun {
  const InlineRun(this.start, this.end, this.flags, [this.href]);

  final int start;
  final int end;
  final int flags;
  final String? href;
}

/// One layout unit: a paragraph, heading, image… Text offsets are plain-text
/// offsets, which keeps locators and highlights independent of styling.
class DocBlock {
  DocBlock({
    required this.kind,
    this.text = '',
    this.runs = const [],
    this.level = 0,
    this.marker,
    this.src,
    this.alt,
    this.page,
    this.boxed = false,
  });

  final BlockKind kind;
  final String text;
  final List<InlineRun> runs;

  /// Heading level (1–6) or list depth (1…).
  final int level;

  /// List bullet or number.
  final String? marker;

  /// Resource key of an image.
  final String? src;
  final String? alt;

  /// Source page (PDF reflow page markers).
  final int? page;

  /// Part of a box set apart from the running text (a tinted info box in a
  /// PDF). Consecutive boxed blocks share one panel.
  final bool boxed;

  /// Offset of this block's first character inside its section.
  int offset = 0;

  int get length => text.length;
  bool get isText => kind != BlockKind.image && kind != BlockKind.divider && kind != BlockKind.pageMarker;
}

/// A chunk of a document that is loaded, laid out and released as a unit.
/// Long chapters are split into several sections so memory stays bounded.
class DocSection {
  DocSection({required this.index, required this.blocks, this.title, this.anchors = const {}}) {
    var o = 0;
    for (final b in blocks) {
      b.offset = o;
      o += b.length;
    }
    charCount = o;
  }

  final int index;
  final String? title;
  final List<DocBlock> blocks;

  /// Element id → block index (for table-of-contents fragments).
  final Map<String, int> anchors;
  late final int charCount;

  /// Block containing [offset] (clamped).
  int blockAt(int offset) {
    var lo = 0;
    var hi = blocks.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (blocks[mid].offset <= offset) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return lo.clamp(0, blocks.isEmpty ? 0 : blocks.length - 1);
  }
}

class TocEntry {
  const TocEntry({required this.title, required this.section, this.depth = 0, this.offset = 0});

  factory TocEntry.fromJson(Map<String, Object?> j) => TocEntry(
    title: j['t'] as String? ?? '',
    section: (j['s'] as num?)?.toInt() ?? 0,
    depth: (j['d'] as num?)?.toInt() ?? 0,
    offset: (j['o'] as num?)?.toInt() ?? 0,
  );

  final String title;
  final int section;
  final int depth;

  /// Character offset inside the section.
  final int offset;

  Map<String, Object?> toJson() => {'t': title, 's': section, 'd': depth, 'o': offset};
}

/// A reflowable document that hands out sections lazily.
abstract class ReflowSource {
  int get sectionCount;

  /// Character count per section (drives progress and page estimates).
  List<int> get sectionChars;
  List<TocEntry> get toc;

  Future<DocSection> section(int index);

  /// A section's text for find-in-book. Sources may skip work only the
  /// display needs (finding pictures), so offsets can differ a little from
  /// [section]; the reader matches again once it shows the section.
  Future<DocSection> searchSection(int index) => section(index);

  /// Raw bytes of an image referenced by [DocBlock.src].
  Future<Uint8List?> resource(String key);

  /// Intrinsic size of an image when the source knows it without loading
  /// the image (layout then needs no bytes).
  Size? imageSize(String key) => null;

  /// Original page count for sources derived from fixed layouts (PDF reflow).
  int? get fixedPageCount => null;

  /// Sections are pieces of one running text (the pages of a PDF), so paged
  /// reading runs on from one into the next instead of starting each on a
  /// fresh page.
  bool get continuous => false;

  void dispose() {}

  int get totalChars => sectionChars.fold(0, (a, b) => a + b);

  /// Fraction of the document before ([section], [offset]).
  double percentAt(int section, int offset) {
    final total = totalChars;
    if (total == 0) return sectionCount == 0 ? 0 : section / sectionCount;
    var before = 0;
    for (var i = 0; i < section && i < sectionChars.length; i++) {
      before += sectionChars[i];
    }
    return ((before + offset) / total).clamp(0.0, 1.0);
  }

  /// Inverse of [percentAt].
  (int section, int offset) positionAt(double percent) {
    final total = totalChars;
    if (total == 0) return ((percent * sectionCount).floor().clamp(0, sectionCount - 1), 0);
    var target = (percent * total).round();
    for (var i = 0; i < sectionChars.length; i++) {
      if (target < sectionChars[i] || i == sectionChars.length - 1) {
        return (i, target.clamp(0, sectionChars[i]));
      }
      target -= sectionChars[i];
    }
    return (0, 0);
  }
}

/// Splits block lists into sections of at most [maxChars] at block boundaries.
List<List<DocBlock>> splitBlocks(List<DocBlock> blocks, {int maxChars = 40000}) {
  final out = <List<DocBlock>>[];
  var current = <DocBlock>[];
  var chars = 0;
  for (final b in blocks) {
    final breakBefore = chars + b.length > maxChars && current.isNotEmpty;
    // Prefer to start a new section at a heading once a section is half full.
    final headingBreak = b.kind == BlockKind.heading && b.level <= 2 && chars > maxChars ~/ 2;
    if (breakBefore || headingBreak) {
      out.add(current);
      current = [];
      chars = 0;
    }
    current.add(b);
    chars += b.length;
  }
  if (current.isNotEmpty || out.isEmpty) out.add(current);
  return out;
}

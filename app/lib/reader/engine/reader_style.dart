import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/settings.dart';
import '../../core/design/tokens.dart';
import '../document/doc_model.dart';

/// Reading surfaces offered independently of the app theme (like the paper
/// choices of a printed book). `PaperMode.theme` uses the theme's own paper.
abstract final class ReaderPalettes {
  static (Color paper, Color ink, Color muted) of(PaperMode mode, ReadrColors theme) => switch (mode) {
    PaperMode.theme => (theme.paper, theme.ink, theme.inkMuted),
    PaperMode.white => (const Color(0xFFFFFFFF), const Color(0xFF1B1B1B), const Color(0xFF6B6B6B)),
    PaperMode.sepia => (const Color(0xFFF4ECD8), const Color(0xFF4E3B2A), const Color(0xFF8A7560)),
    PaperMode.gray => (const Color(0xFF3B3B40), const Color(0xFFE4E4E6), const Color(0xFFA8A8AE)),
    PaperMode.night => (const Color(0xFF000000), const Color(0xFFB8B8B8), const Color(0xFF6E6E6E)),
  };

  static bool isDark(Color paper) => paper.computeLuminance() < 0.25;
}

/// Everything the layout engine needs to measure and paint text. Built from
/// settings + theme tokens; equal styles produce identical layouts.
@immutable
class ReaderStyle {
  ReaderStyle({
    required this.fontFamily,
    required this.headingFamily,
    required this.fontSize,
    required this.lineHeight,
    required this.justify,
    required this.paper,
    required this.ink,
    required this.inkMuted,
    required this.accent,
    required this.selection,
    required this.highlighters,
    required this.margin,
  });

  factory ReaderStyle.from(BuildContext context, AppSettings s) {
    final t = context.tokens;
    final (paper, ink, muted) = ReaderPalettes.of(s.paper, t.colors);
    final scaler = MediaQuery.textScalerOf(context);
    final fontSize = scaler.scale(s.fontSize);
    // Without hyphenation, justified text on a narrow measure tears wide
    // gaps between words; below ~26 em per line it reads better ragged.
    final measureEm = MediaQuery.sizeOf(context).width * 0.86 / s.margin.clamp(0.5, 2) / fontSize;
    return ReaderStyle(
      fontFamily: s.readerFont == 'theme' ? t.text.uiFamily : s.readerFont,
      headingFamily: t.text.displayFamily,
      fontSize: fontSize,
      lineHeight: s.lineHeight,
      justify: s.justify && measureEm >= 26,
      paper: paper,
      ink: ink,
      inkMuted: muted,
      accent: s.paper == PaperMode.theme ? t.colors.accent : muted,
      selection: t.colors.selection,
      highlighters: DocumentInks.highlighters,
      margin: s.margin,
    );
  }

  final String fontFamily;
  final String headingFamily;
  final double fontSize;
  final double lineHeight;
  final bool justify;
  final Color paper;
  final Color ink;
  final Color inkMuted;
  final Color accent;
  final Color selection;
  final List<Color> highlighters;
  final double margin;

  late final TextStyle base = TextStyle(
    fontFamily: fontFamily,
    fontSize: fontSize,
    height: lineHeight,
    color: ink,
    fontFeatures: const [FontFeature.enable('kern'), FontFeature.enable('liga')],
  );

  /// Key that changes whenever a re-layout is needed.
  String get layoutKey => '$fontFamily|$headingFamily|$fontSize|$lineHeight|$justify|$margin';

  TextStyle styleFor(DocBlock b) => switch (b.kind) {
    BlockKind.heading =>
      b.level <= 2
          ? base.copyWith(fontFamily: headingFamily, fontSize: fontSize * (b.level == 1 ? 1.65 : 1.38), height: 1.2)
          : base.copyWith(fontWeight: FontWeight.w700, fontSize: fontSize * (b.level == 3 ? 1.15 : 1.0), height: 1.3),
    BlockKind.caption => base.copyWith(
      fontSize: fontSize * 0.84,
      fontStyle: FontStyle.italic,
      color: inkMuted,
      height: 1.4,
    ),
    BlockKind.pre => base.copyWith(fontFamily: 'monospace', fontSize: fontSize * 0.82, height: 1.4),
    _ => base,
  };

  TextAlign alignFor(DocBlock b) => switch (b.kind) {
    BlockKind.heading => b.level <= 2 ? TextAlign.center : TextAlign.start,
    BlockKind.caption => TextAlign.center,
    BlockKind.pre => TextAlign.start,
    _ => justify ? TextAlign.justify : TextAlign.start,
  };

  /// Room between the edge of a tinted box and its text (see [DocBlock.boxed]).
  double get boxPad => fontSize * 0.9;

  /// Fill of a tinted box: a wash of the ink, which suits every paper.
  Color get boxFill => ink.withValues(alpha: 0.07);

  /// Left indent of a block (lists, quotes, the inside of a box).
  double indentFor(DocBlock b) =>
      (b.boxed ? boxPad : 0) +
      switch (b.kind) {
        BlockKind.listItem => fontSize * 1.5 * math.max(1, b.level),
        BlockKind.quote => fontSize * 1.2,
        _ => 0,
      };

  /// Width [b]'s text is set at in a content box [width] wide.
  double textWidth(DocBlock b, double width) => width - indentFor(b) - (b.boxed ? boxPad : 0);

  /// Vertical space above [b] when it follows [prev]. Going into or out of a
  /// box adds the box's own padding, so its fill has room around the text.
  double spacingBefore(DocBlock b, DocBlock? prev) {
    if (prev == null) return 0;
    if (b.boxed != prev.boxed) return fontSize * 1.2 + boxPad;
    if (b.kind == BlockKind.heading) return fontSize * (b.level <= 2 ? 2.0 : 1.3);
    if (prev.kind == BlockKind.heading) return fontSize * 0.7;
    if (b.kind == BlockKind.listItem && prev.kind == BlockKind.listItem) return fontSize * 0.3;
    if (b.kind == BlockKind.image || prev.kind == BlockKind.image) return fontSize * 0.9;
    if (b.kind == BlockKind.caption) return fontSize * 0.4;
    if (b.kind == BlockKind.pageMarker) return fontSize * 1.2;
    return fontSize * 0.62;
  }

  /// Page padding for a viewport; content is capped at a comfortable measure.
  EdgeInsets pagePadding(Size viewport, EdgeInsets safe) {
    final maxContent = fontSize * 36;
    var h = (viewport.width * 0.075 * margin).clamp(16.0, 96.0);
    final content = viewport.width - 2 * h;
    if (content > maxContent) h = (viewport.width - maxContent) / 2;
    return EdgeInsets.fromLTRB(h + safe.left, safe.top + 52, h + safe.right, safe.bottom + 44);
  }

  /// Builds the inline span for `b.text[start..end]` with run styles and
  /// highlight backgrounds applied.
  TextSpan span(DocBlock b, int start, int end, {List<(int, int, Color)> highlights = const [], TextStyle? style}) {
    final s = style ?? styleFor(b);
    final text = b.text;
    end = end.clamp(0, text.length);
    start = start.clamp(0, end);
    if (b.runs.isEmpty && highlights.isEmpty) {
      return TextSpan(text: text.substring(start, end), style: s);
    }
    // Boundaries where style can change.
    final cuts = <int>{start, end};
    for (final r in b.runs) {
      if (r.end > start && r.start < end) {
        cuts
          ..add(r.start.clamp(start, end))
          ..add(r.end.clamp(start, end));
      }
    }
    for (final h in highlights) {
      if (h.$2 > start && h.$1 < end) {
        cuts
          ..add(h.$1.clamp(start, end))
          ..add(h.$2.clamp(start, end));
      }
    }
    final sorted = cuts.toList()..sort();
    final children = <TextSpan>[];
    for (var i = 0; i < sorted.length - 1; i++) {
      final a = sorted[i];
      final z = sorted[i + 1];
      if (z <= a) continue;
      var flags = 0;
      for (final r in b.runs) {
        if (r.start <= a && r.end >= z) flags |= r.flags;
      }
      Color? bg;
      for (final h in highlights) {
        if (h.$1 <= a && h.$2 >= z) bg = h.$3;
      }
      children.add(TextSpan(text: text.substring(a, z), style: _inline(flags, bg)));
    }
    return TextSpan(style: s, children: children);
  }

  TextStyle? _inline(int flags, Color? bg) {
    if (flags == 0 && bg == null) return null;
    final deco = <TextDecoration>[
      if (flags & Inline.underline != 0 || flags & Inline.link != 0) TextDecoration.underline,
      if (flags & Inline.strike != 0) TextDecoration.lineThrough,
    ];
    return TextStyle(
      fontWeight: flags & Inline.bold != 0 ? FontWeight.w700 : null,
      fontStyle: flags & Inline.italic != 0 ? FontStyle.italic : null,
      fontFamily: flags & Inline.code != 0 ? 'monospace' : null,
      color: flags & Inline.link != 0 ? accent : null,
      decoration: deco.isEmpty ? null : TextDecoration.combine(deco),
      decorationColor: flags & Inline.link != 0 ? accent.withValues(alpha: 0.5) : null,
      fontFeatures: flags & Inline.sup != 0
          ? const [FontFeature.superscripts()]
          : flags & Inline.sub != 0
          ? const [FontFeature.subscripts()]
          : null,
      backgroundColor: bg,
    );
  }
}

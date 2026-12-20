import 'dart:math' as math;
import 'dart:ui';

import 'package:pdfrx/pdfrx.dart';

import '../document/pdf_reflow.dart';

/// One character with its box, normalised to the page (0..1, origin top-left).
class PageGlyph {
  const PageGlyph(this.ch, this.rect);

  final String ch;
  final Rect rect;
}

class PageTextLine {
  PageTextLine(this.glyphs) : bounds = glyphs.map((g) => g.rect).reduce((a, b) => a.expandToInclude(b));

  final List<PageGlyph> glyphs;
  final Rect bounds;
}

/// Character geometry of a PDF page, from the PDF's own text or – for scans –
/// from the OCR text layer. Used to snap marker strokes to text lines and to
/// copy the marked text.
class PageText {
  PageText(this.lines);

  final List<PageTextLine> lines;

  bool get isEmpty => lines.isEmpty;

  static Future<PageText> load(PdfPage page, {TextLayer? layer}) async {
    final lines = <PageTextLine>[];
    final raw = await page.loadText();
    if (raw != null) {
      final w = page.width;
      final h = page.height;
      var cur = <PageGlyph>[];
      void close() {
        while (cur.isNotEmpty && cur.last.ch == ' ') {
          cur.removeLast();
        }
        if (cur.isNotEmpty) lines.add(PageTextLine(cur));
        cur = <PageGlyph>[];
      }

      final n = math.min(raw.fullText.length, raw.charRects.length);
      for (var i = 0; i < n; i++) {
        final ch = raw.fullText[i];
        if (ch == '\n' || ch == '\r') {
          close();
          continue;
        }
        final r = raw.charRects[i];
        final rect = Rect.fromLTRB(r.left / w, 1 - r.top / h, r.right / w, 1 - r.bottom / h);
        if (ch.trim().isEmpty || rect.height <= 0) {
          if (cur.isNotEmpty && cur.last.ch != ' ') {
            final p = cur.last.rect;
            cur.add(PageGlyph(' ', Rect.fromLTWH(p.right, p.top, 0, p.height)));
          }
          continue;
        }
        if (cur.isNotEmpty) {
          final p = cur.last.rect;
          final sameLine = (rect.center.dy - p.center.dy).abs() < math.max(rect.height, p.height) * 0.6;
          if (!sameLine || rect.left < p.left - p.height * 2) close();
        }
        cur.add(PageGlyph(ch == '\u0002' || ch == '\u00AD' ? '-' : ch, rect));
      }
      close();
    }
    final ocr = layer?.pages[page.pageNumber];
    if (lines.fold<int>(0, (a, l) => a + l.glyphs.length) < 10 && ocr != null && ocr.isNotEmpty) {
      lines.clear();
      // OCR boxes are per line; characters are spread evenly over the box.
      for (final (text, x, y, lw, lh) in ocr) {
        if (text.isEmpty) continue;
        final cw = lw / text.length;
        lines.add(
          PageTextLine([
            for (var i = 0; i < text.length; i++) PageGlyph(text[i], Rect.fromLTWH(x + i * cw, y, cw, lh)),
          ]),
        );
      }
    }
    return PageText(lines);
  }

  /// Nearest (line, glyph) to [p], when [p] lies on a text line.
  (int, int)? _hit(Offset p) {
    int? best;
    var bestD = double.infinity;
    for (var i = 0; i < lines.length; i++) {
      final b = lines[i].bounds;
      final band = b.height * 0.45;
      if (p.dy < b.top - band || p.dy > b.bottom + band) continue;
      if (p.dx < b.left - 0.03 || p.dx > b.right + 0.03) continue;
      final d = (p.dy - b.center.dy).abs();
      if (d < bestD) {
        bestD = d;
        best = i;
      }
    }
    if (best == null) return null;
    final glyphs = lines[best].glyphs;
    var gi = glyphs.length - 1;
    for (var k = 0; k < glyphs.length; k++) {
      if (glyphs[k].rect.center.dx >= p.dx) {
        gi = k;
        break;
      }
    }
    return (best, gi);
  }

  /// Snaps a marker stroke to the text between its start and end, like a
  /// text selection. Returns one rectangle per touched line plus the text,
  /// or null when the stroke is not on text (it then stays a free stroke).
  ({List<Rect> rects, String text})? snap(List<Offset> stroke) {
    if (lines.isEmpty || stroke.isEmpty) return null;
    var a = _hit(stroke.first);
    var b = _hit(stroke.last);
    if (a == null || b == null) return null;
    if (b.$1 < a.$1 || (b.$1 == a.$1 && b.$2 < a.$2)) (a, b) = (b, a);
    final rects = <Rect>[];
    final text = StringBuffer();
    for (var li = a.$1; li <= b.$1; li++) {
      final g = lines[li].glyphs;
      var from = li == a.$1 ? a.$2 : 0;
      var to = li == b.$1 ? b.$2 : g.length - 1;
      while (from < to && g[from].ch == ' ') {
        from++;
      }
      while (to > from && g[to].ch == ' ') {
        to--;
      }
      // Whole words, like a text selection.
      while (from > 0 && g[from - 1].ch != ' ') {
        from--;
      }
      while (to < g.length - 1 && g[to + 1].ch != ' ') {
        to++;
      }
      var r = g[from].rect;
      for (var k = from + 1; k <= to; k++) {
        r = r.expandToInclude(g[k].rect);
      }
      rects.add(r);
      final part = g.sublist(from, to + 1).map((x) => x.ch).join();
      final s = text.toString();
      if (s.endsWith('-') && part.isNotEmpty && part[0].toLowerCase() == part[0] && part[0].toUpperCase() != part[0]) {
        text
          ..clear()
          ..write(s.substring(0, s.length - 1));
      } else if (s.isNotEmpty) {
        text.write(' ');
      }
      text.write(part);
    }
    return (rects: rects, text: text.toString());
  }

  /// Line rectangles of [quote] on this page, for highlights made in the
  /// reflow view, which only know their text.
  List<Rect>? findQuote(String quote) {
    final words = quote.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).map(RegExp.escape).toList();
    if (words.isEmpty || lines.isEmpty) return null;
    final buf = StringBuffer();
    final at = <(int, int)>[];
    for (var li = 0; li < lines.length; li++) {
      if (li > 0) {
        buf.write(' ');
        at.add((li, -1));
      }
      final g = lines[li].glyphs;
      for (var gi = 0; gi < g.length; gi++) {
        buf.write(g[gi].ch);
        for (var k = 0; k < g[gi].ch.length; k++) {
          at.add((li, gi));
        }
      }
    }
    final m = RegExp(words.join(r'[\s\u00AD-]*')).firstMatch(buf.toString());
    if (m == null) return null;
    final byLine = <int, Rect>{};
    for (var i = m.start; i < m.end; i++) {
      final (li, gi) = at[i];
      if (gi < 0 || lines[li].glyphs[gi].ch == ' ') continue;
      final r = lines[li].glyphs[gi].rect;
      byLine[li] = byLine[li]?.expandToInclude(r) ?? r;
    }
    return byLine.values.toList();
  }
}

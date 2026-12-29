import 'dart:math' as math;

import 'package:pdfrx/pdfrx.dart';

import 'pdf_reflow.dart' show joinLine, sentenceEnd;

/// A selection in the PDF view as running text. pdfrx copies every line of
/// the page as a line of its own; here the lines a paragraph wraps into are
/// joined again (hyphenation undone), and a line break stays only where a
/// paragraph or a block of text ends.
///
/// [pageOf] gives the page of a page number, for the rotation it is shown
/// with; without it the text is judged as if the page were upright.
String flowingText(List<PdfPageTextRange> ranges, {PdfPage? Function(int pageNumber)? pageOf}) {
  final pages = <String>[];
  for (final range in ranges) {
    final full = range.pageText.fullText;
    final lines = _lines(range.pageText, pageOf?.call(range.pageNumber));
    final starts = _paragraphStarts(lines);
    final paragraphs = <String>[];
    var paragraph = '';
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (line.end <= range.start || line.start >= range.end) continue;
      final part = _clean(full.substring(math.max(line.start, range.start), math.min(line.end, range.end)));
      if (part.isEmpty) continue;
      if (starts[i] && paragraph.isNotEmpty) {
        paragraphs.add(paragraph);
        paragraph = '';
      }
      paragraph = joinLine(paragraph, part);
    }
    if (paragraph.isNotEmpty) paragraphs.add(paragraph);
    if (paragraphs.isNotEmpty) pages.add(paragraphs.join('\n'));
  }
  return pages.join('\n');
}

/// PDFium reports a hyphen at a line break as U+0002 and a soft hyphen as
/// U+00AD; both become '-' so [joinLine] can join the word again.
String _clean(String s) => s.replaceAll(_hyphens, '-').trim();

final _hyphens = RegExp('[\u0002\u00AD]');

/// A line of the page text with its box, top-down as the page is shown.
class _Line {
  _Line(this.start, this.end, this.text, this.l, this.t, this.r, this.b)
    : size = (b - t) / ((_tall.hasMatch(text) ? 0.72 : 0.5) + (_deep.hasMatch(text) ? 0.21 : 0));

  /// Where it is in [PdfPageText.fullText], without its line feed.
  final int start;
  final int end;
  final String text;
  final double l;
  final double t;
  final double r;
  final double b;

  /// Approximate type size. Glyph boxes are tight, so a line's box reaches
  /// as high and as low as its letters do.
  final double size;

  double get h => b - t;
}

/// Letters that reach the cap height, and letters that reach below the line.
final _tall = RegExp(r'[\p{Lu}\p{N}bdfhklt]', unicode: true);
final _deep = RegExp('[gjpqy]');

/// The page's lines. pdfrx ends each line with a line feed, but PDFium runs
/// a line that ends in a hyphen on into the next one, so a line also ends
/// where the next glyph is not beside the previous one.
List<_Line> _lines(PdfPageText text, PdfPage? page) {
  final full = text.fullText;
  final rects = text.charRects;
  final rotation = page?.rotation.index ?? 0;
  final out = <_Line>[];
  var start = 0;
  var l = double.infinity;
  var t = double.infinity;
  var r = double.negativeInfinity;
  var b = double.negativeInfinity;
  void close(int end) {
    if (l.isFinite) out.add(_Line(start, end, _clean(full.substring(start, end)), l, t, r, b));
    start = end;
    l = t = double.infinity;
    r = b = double.negativeInfinity;
  }

  final n = math.min(full.length, rects.length);
  for (var i = 0; i < n; i++) {
    if (full[i] == '\n') {
      close(i);
      start = i + 1;
      continue;
    }
    if (full[i].trim().isEmpty) continue;
    final rect = page != null && rotation != 0 ? rects[i].rotate(rotation, page) : rects[i];
    // PDF space grows upwards.
    final top = -rect.top;
    final bottom = -rect.bottom;
    if (l.isFinite) {
      final h = math.max(b - t, bottom - top);
      if (math.min(b, bottom) <= math.max(t, top) || rect.left < r - 2 * h) close(i);
    }
    l = math.min(l, rect.left);
    r = math.max(r, rect.right);
    t = math.min(t, top);
    b = math.max(b, bottom);
  }
  close(full.length);
  return out;
}

/// A list item's marker: a bullet, a dash, "1." or "a)".
final _marker = RegExp(r'^([•◦▪▫‣⁃●○■□►▸✓✔*·–—-]|\(?\d{1,3}[.)]|\(?[a-z]\))\s');

/// A marker that is never part of running text.
final _bullet = RegExp(r'^[•◦▪▫‣⁃●○■□►▸✓✔]');

/// Whether each line starts a paragraph, by the signs the reflow view reads
/// (see `_paragraphs` in pdf_reflow.dart): more space above it than between
/// the lines around it, an indented first line, a short line before it that
/// ends a sentence, a list marker; and the text moving on to another column
/// or block, which the reading order shows as a line that is not below the
/// previous one.
List<bool> _paragraphStarts(List<_Line> lines) {
  final n = lines.length;
  final starts = List.filled(n, true);
  if (n < 2) return starts;
  bool follows(_Line a, _Line b) => b.t > a.t + math.min(a.h, b.h) * 0.5 && math.min(a.r, b.r) > math.max(a.l, b.l);

  // Glyph boxes are tight, so the ordinary gap between lines is measured
  // between neighbouring lines, as `paragraphGap` in pdf_reflow.dart does,
  // not derived from the line height.
  final em = (lines.map((l) => l.size).toList()..sort())[n ~/ 2];
  final gaps = [
    for (var i = 1; i < n; i++)
      if (follows(lines[i - 1], lines[i])) math.max(0.0, lines[i].t - lines[i - 1].b),
  ]..sort();
  final lineGap = gaps.length >= 2 ? gaps[(gaps.length - 1) ~/ 4] : em * 0.3;

  for (var from = 0; from < n;) {
    var to = from + 1;
    while (to < n && follows(lines[to - 1], lines[to])) {
      to++;
    }
    final block = lines.sublist(from, to);
    final left = block.map((l) => l.l).reduce(math.min);
    final right = block.map((l) => l.r).reduce(math.max);
    for (var i = from + 1; i < to; i++) {
      final a = lines[i - 1];
      final b = lines[i];
      // Larger type has wider gaps between its lines.
      final size = math.max(a.h, b.h);
      final gap = b.t - a.b;
      final spaced = gap > lineGap + 0.6 * size || gap > 1.8 * size;
      // A hanging indent is no paragraph: the lines of a list item start
      // further in than its marker.
      final indented = b.l > left + 0.6 * em && a.l <= left + 0.4 * em && !_marker.hasMatch(a.text);
      // Only in text type: a title may break after "vs." or "Nr."
      final short = a.size < em * 1.2 && a.r < right - 2 * em && sentenceEnd.hasMatch(a.text);
      final item = _bullet.hasMatch(b.text) || (_marker.hasMatch(b.text) && sentenceEnd.hasMatch(a.text));
      starts[i] = spaced || indented || short || item || _otherSize(a, b);
    }
    from = to;
  }
  return starts;
}

/// Whether [a] and [b] are set in clearly different sizes: both the height
/// of their letters and the width of their glyphs differ. Either alone
/// misleads: OCR line boxes vary in height with the scan, and a short line
/// of narrow letters ("Zeitkristall vs.") is as narrow as smaller type.
bool _otherSize(_Line a, _Line b) {
  if (a.text.length < 3 || b.text.length < 3) return false;
  final high = a.size / b.size;
  final wide = (a.r - a.l) / a.text.length / ((b.r - b.l) / b.text.length);
  return (high > 1.3 && wide > 1.3) || (high < 1 / 1.3 && wide < 1 / 1.3);
}

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset, Rect, Size;

import 'package:flutter/foundation.dart' show compute, visibleForTesting;

import 'package:pdfrx/pdfrx.dart';

import 'doc_model.dart';
import 'ocr_layout.dart';
import 'ocr_pages.dart';
import 'pdf_char_styles.dart';
import 'pdf_figures.dart';

/// Text with one [Inline] flag set per UTF-16 unit; null [styles] is plain.
typedef _Styled = ({String text, List<int>? styles});

/// One visual text line on a PDF page, in top-left page coordinates (points).
class ReflowLine {
  ReflowLine();

  final _sb = StringBuffer();
  double l = double.infinity;
  double t = double.infinity;
  double r = -double.infinity;
  double b = -double.infinity;
  final _heights = <double>[];
  final _tall = <double>[];
  double _lastRight = -1;
  double _maxH = 0;
  double _wSum = 0;
  int _wN = 0;
  bool _pendingSpace = false;
  String _lastChar = '';
  String _beforeLast = '';
  int _lastStyle = 0;

  /// Typical word gap of the page relative to the glyph height, when the
  /// PDF has its own spaces (see [linesFromChars]).
  double? _spaceRatio;

  /// Flags per written unit, created with the first styled one.
  List<int>? _styles;

  /// Resource key when this "line" is a figure (picture, chart) instead of text.
  String? figure;

  /// The lines on a tinted box when this "line" stands for the whole box.
  List<ReflowLine>? boxed;

  String get text => _sb.toString().trim();
  bool get isEmpty => _sb.isEmpty;

  /// [text] with the style of each unit.
  _Styled get _styled => _trim((text: _sb.toString(), styles: _styles));

  void _put(String unit, int style) {
    if (style != 0) _styles ??= List.filled(_sb.length, 0, growable: true);
    _sb.write(unit);
    _styles?.add(style);
  }

  /// Approximate font size: the median height of capitals, digits and
  /// letters with an ascender (the lower median, so one initial letter does
  /// not count). Without such glyphs, the 85th percentile of all glyph
  /// heights. A percentile of all glyphs would follow the mix of letters:
  /// headings in the same type came out a tenth apart.
  double get size {
    if (_tall.isNotEmpty) {
      final h = [..._tall]..sort();
      return h[(h.length - 1) ~/ 2];
    }
    if (_heights.isEmpty) return math.max(1, b - t);
    final h = [..._heights]..sort();
    return h[((h.length - 1) * 0.85).round()];
  }

  void _add(String ch, double x0, double y0, double x1, double y1, [int style = 0]) {
    final h = y1 - y0;
    if (!isEmpty) {
      // Glyph boxes are tight, so letter gaps vary with side bearings; a word
      // gap is judged against the line's average glyph width instead.
      final avgW = _wN == 0 ? h * 0.5 : _wSum / _wN;
      final ref = math.max(_maxH, h);
      // Where the PDF spaces its words itself, only a gap close to its own
      // word gap is one: some fonts report boxes as wide as the advance, so
      // a loose pair like "ur" comes close to the rule above.
      final minGap = math.max(math.max(0.55 * avgW, 0.25 * ref), 0.6 * (_spaceRatio ?? 0) * ref);
      final wordGap = x0 - _lastRight > minGap;
      // Punctuation has wide side bearings in some fonts; a gap next to it is
      // no word gap (real spaces in the PDF still count).
      final glued =
          _noSpaceBefore.contains(ch) ||
          _noSpaceAfter.contains(_lastChar) ||
          // A decimal or thousands separator: "2,5", "1.000".
          ((_lastChar == ',' || _lastChar == '.') && _isDigit(_beforeLast) && _isDigit(ch)) ||
          // Digits keep their advance whatever their shape; a narrow "1"
          // leaves a gap that is no space ("14", "112").
          (_isDigit(_lastChar) && _isDigit(ch) && x0 - _lastRight < 0.45 * math.max(_maxH, h));
      if ((_pendingSpace || (wordGap && !glued)) && _lastChar != ' ') {
        // A space inside an italic phrase is italic, one before it is not.
        _put(' ', _lastStyle & style);
        _beforeLast = _lastChar;
        _lastChar = ' ';
      }
    }
    _maxH = math.max(_maxH, h);
    _wSum += x1 - x0;
    _wN++;
    _pendingSpace = false;
    _put(ch, style);
    _beforeLast = _lastChar;
    _lastChar = ch;
    _lastStyle = style;
    l = math.min(l, x0);
    r = math.max(r, x1);
    t = math.min(t, y0);
    b = math.max(b, y1);
    _heights.add(h);
    if (_tall.length < 400 && _capHeight.contains(ch)) _tall.add(h);
    _lastRight = x1;
  }

  /// Builds a line directly from an OCR text-layer line.
  factory ReflowLine.fromBox(String text, double l, double t, double r, double b) {
    final line = ReflowLine();
    line._sb.write(text);
    line.l = l;
    line.t = t;
    line.r = r;
    line.b = b;
    line._heights.add((b - t) * 0.8);
    return line;
  }

  /// A figure placed in the reading order like a (tall) line.
  factory ReflowLine.figure(String key, Rect r) {
    final line = ReflowLine.fromBox('', r.left, r.top, r.right, r.bottom);
    line.figure = key;
    return line;
  }

  /// A tinted box placed in the reading order like a (tall) line; its own
  /// [lines] are read apart from the column around it.
  factory ReflowLine.box(Rect r, List<ReflowLine> lines) {
    final line = ReflowLine.fromBox('', r.left, r.top, r.right, r.bottom);
    line.boxed = lines;
    return line;
  }

  bool get isText => figure == null && boxed == null;
}

const _noSpaceBefore = '.,;:!?)]}%’”“';

/// Capitals and digits without accents or parts below the line, and lower
/// case letters with an ascender: their height follows the font size.
const _capHeight = 'ABCDEFGHIJKLMNOPRSTUVWXYZ0123456789bdfhkl';

bool _isDigit(String c) => c.length == 1 && c.codeUnitAt(0) >= 0x30 && c.codeUnitAt(0) <= 0x39;
const _noSpaceAfter = '([{„‘“’/';

/// Characters that render as boxes: private use (symbol fonts, icons),
/// lone surrogates and replacement characters.
bool _isJunk(int u) => (u >= 0xE000 && u <= 0xF8FF) || (u >= 0xD800 && u <= 0xDFFF) || u >= 0xFFFD;

/// Groups the characters PDFium reports into visual lines.
///
/// PDFium already emits line breaks, but some producers write rows across
/// several columns in one go; a large horizontal jump therefore also starts
/// a new line so columns can be separated later. Glyphs without text (icon
/// fonts) are left out; their boxes go to [symbols] when given. [styles]
/// holds the [Inline] flags of each character, as [loadCharStyles] reads them.
List<ReflowLine> linesFromChars(
  String text,
  List<PdfRect> rects,
  double pageHeight, {
  List<Rect>? symbols,
  Uint8List? styles,
}) {
  final lines = <ReflowLine>[];
  ReflowLine? cur;
  final n = math.min(text.length, rects.length);
  final spaceRatio = _pageSpaceRatio(text, rects, n);
  void close() {
    if (cur != null && cur!.text.isNotEmpty) lines.add(cur!);
    cur = null;
  }

  for (var i = 0; i < n; i++) {
    final ch = text[i];
    if (ch == '\n' || ch == '\r') {
      close();
      continue;
    }
    final rect = rects[i];
    final w = rect.right - rect.left;
    final h = rect.top - rect.bottom;
    if (ch.trim().isEmpty || h <= 0 || w < 0) {
      cur?._pendingSpace = true;
      continue;
    }
    if (_isJunk(ch.codeUnitAt(0))) {
      symbols?.add(Rect.fromLTRB(rect.left, pageHeight - rect.top, rect.right, pageHeight - rect.bottom));
      continue;
    }
    final y0 = pageHeight - rect.top;
    final y1 = pageHeight - rect.bottom;
    final c = cur;
    if (c != null) {
      final ref = math.max(h, c._maxH);
      // Glyph boxes are tight, so punctuation sits high (’ “ +) or low (, „)
      // and the centres of neighbouring glyphs are not comparable. A glyph
      // belongs to the line when it overlaps the line's vertical band; small
      // marks may sit just outside it.
      final overlap = math.min(y1, c.b) - math.max(y0, c.t);
      final sameLine = overlap > 0 || (h < ref * 0.5 && overlap > -ref * 0.25);
      final gap = rect.left - c._lastRight;
      if (!sameLine || gap > 1.6 * ref || gap < -ref * 2) close();
    }
    cur ??= ReflowLine().._spaceRatio = spaceRatio;
    // PDFium reports a hyphen at a line break as U+0002; soft hyphens as
    // U+00AD. Both become '-' so de-hyphenation can join the word again.
    final style = styles != null && i < styles.length ? styles[i] : 0;
    cur!._add(ch == '\u00AD' || ch == '\u0002' ? '-' : ch, rect.left, y0, rect.right, y1, style);
  }
  close();
  return lines;
}

typedef _FigureScan = ({
  Uint8List bgra,
  int width,
  int height,
  double scale,
  List<Rect> textBoxes,
  List<int> textChars,
  List<bool> prose,
  List<Rect> symbols,
});

/// Tinted boxes and figure regions of a rendered page (see `pdf_figures.dart`).
(List<TintedBox>, List<(Rect, List<int>)>) _scanFigures(_FigureScan s) {
  final boxes = findTintedBoxes(bgra: s.bgra, width: s.width, height: s.height, scale: s.scale, textBoxes: s.textBoxes);
  final found = findFigureRegions(
    bgra: s.bgra,
    width: s.width,
    height: s.height,
    scale: s.scale,
    textBoxes: s.textBoxes,
    textChars: s.textChars,
    prose: s.prose,
    symbols: s.symbols,
    boxes: boxes,
  );
  return (boxes, found);
}

/// The median gap across the PDF's own spaces, relative to the taller of
/// the two glyphs beside it, or null when the page has too few of them.
double? _pageSpaceRatio(String text, List<PdfRect> rects, int n) {
  final ratios = <double>[];
  for (var i = 1; i + 1 < n && ratios.length < 400; i++) {
    if (text[i] != ' ') continue;
    final a = rects[i - 1];
    final b = rects[i + 1];
    final ha = a.top - a.bottom;
    final hb = b.top - b.bottom;
    if (text[i - 1].trim().isEmpty || text[i + 1].trim().isEmpty || ha <= 0 || hb <= 0) continue;
    // Both neighbours on one line.
    if (math.min(a.top, b.top) - math.max(a.bottom, b.bottom) <= 0) continue;
    final gap = b.left - a.right;
    if (gap > 0) ratios.add(gap / math.max(ha, hb));
  }
  return ratios.length < 8 ? null : _median(ratios);
}

double _median(Iterable<double> values) {
  final v = values.toList()..sort();
  return v.isEmpty ? 10 : v[v.length ~/ 2];
}

/// Widest vertical whitespace channel splitting [lines] into left/right.
(double, double)? _verticalGap(List<ReflowLine> lines, double minGap) {
  if (lines.length < 4) return null;
  final xs = [...lines]..sort((a, b) => a.l.compareTo(b.l));
  var coverEnd = xs.first.r;
  (double, double)? best;
  var leftCount = 1;
  for (var i = 1; i < xs.length; i++) {
    final gap = xs[i].l - coverEnd;
    // Both sides need real content, otherwise it is just ragged text.
    if (gap > minGap && leftCount >= 2 && xs.length - i >= 2) {
      if (best == null || gap > best.$2 - best.$1) best = (coverEnd, xs[i].l);
    }
    coverEnd = math.max(coverEnd, xs[i].r);
    leftCount++;
  }
  return best;
}

List<(double, double)> _horizontalGaps(List<ReflowLine> lines, double minGap) {
  final ys = [...lines]..sort((a, b) => a.t.compareTo(b.t));
  final gaps = <(double, double)>[];
  var coverEnd = ys.first.b;
  for (var i = 1; i < ys.length; i++) {
    if (ys[i].t - coverEnd > minGap) gaps.add((coverEnd, ys[i].t));
    coverEnd = math.max(coverEnd, ys[i].b);
  }
  return gaps;
}

/// Recursive XY-cut: splits a page into text regions in reading order.
///
/// Column gutters are cut first. When a region has no gutter (e.g. a headline
/// spans all columns) it is cut horizontally, preferring the cut that exposes
/// a column structure below or above it – otherwise coincident paragraph gaps
/// would interleave the halves of different columns.
List<List<ReflowLine>> xyCut(List<ReflowLine> lines, double pageWidth, double bodySize, {double? minGapY}) {
  if (lines.length < 2) return [lines];
  final gapY = minGapY ?? paragraphGap(lines, bodySize);
  final minGapX = math.max(bodySize * 0.8, pageWidth * 0.012);
  final v = _verticalGap(lines, minGapX);
  if (v != null) {
    final mid = (v.$1 + v.$2) / 2;
    final left = lines.where((l) => l.r <= mid).toList();
    final right = lines.where((l) => l.r > mid).toList();
    if (left.isNotEmpty && right.isNotEmpty) {
      return [...xyCut(left, pageWidth, bodySize, minGapY: gapY), ...xyCut(right, pageWidth, bodySize, minGapY: gapY)];
    }
  }
  final gaps = _horizontalGaps(lines, gapY);
  if (gaps.isEmpty) return [lines];
  (double, double)? chosen;
  var chosenSize = -1.0;
  for (final g in gaps) {
    final mid = (g.$1 + g.$2) / 2;
    final top = lines.where((l) => l.b <= mid).toList();
    final bottom = lines.where((l) => l.b > mid).toList();
    final exposes = _verticalGap(top, minGapX) != null || _verticalGap(bottom, minGapX) != null;
    if (exposes && g.$2 - g.$1 > chosenSize) {
      chosen = g;
      chosenSize = g.$2 - g.$1;
    }
  }
  chosen ??= gaps.reduce((a, b) => (b.$2 - b.$1) > (a.$2 - a.$1) ? b : a);
  final mid = (chosen.$1 + chosen.$2) / 2;
  final top = lines.where((l) => l.b <= mid).toList();
  final bottom = lines.where((l) => l.b > mid).toList();
  if (top.isEmpty || bottom.isEmpty) return [lines];
  return [...xyCut(top, pageWidth, bodySize, minGapY: gapY), ...xyCut(bottom, pageWidth, bodySize, minGapY: gapY)];
}

/// Smallest vertical gap that separates regions rather than lines: clearly
/// larger than the ordinary gap between consecutive lines of one column.
///
/// Glyph boxes from PDFium are tight (x-height for lower case), so the gap
/// is measured between neighbouring lines instead of derived from the font
/// size – otherwise every interline gap would look like a region break.
double paragraphGap(List<ReflowLine> lines, double bodySize) {
  final ys = [...lines.where((l) => l.isText)]..sort((a, b) => a.t.compareTo(b.t));
  final gaps = <double>[];
  for (var i = 0; i < ys.length; i++) {
    final a = ys[i];
    for (var j = i + 1; j < ys.length && j < i + 12; j++) {
      final b = ys[j];
      final overlapX = math.min(a.r, b.r) - math.max(a.l, b.l);
      if (overlapX > 0 && b.t >= a.b - bodySize * 0.2) {
        gaps.add(math.max(0, b.t - a.b));
        break;
      }
    }
  }
  if (gaps.length < 3) return bodySize * 0.5;
  // Gaps between glyph boxes vary by the ascenders and descenders present,
  // so the margin scales with the line box height, not with the gap.
  return _median(gaps) + 0.6 * _median(ys.map((l) => l.b - l.t));
}

const _keepHyphenBefore = {'und', 'oder', 'bis', 'sowie', 'als', 'wie', 'and', 'or', 'to'};
final _lowerStart = RegExp(r'^[a-zäöüß]');

/// A line that ends like this may end its paragraph.
final sentenceEnd = RegExp(r'[.!?:;"“”»«)]$');

bool _isLetter(String c) => c.toLowerCase() != c.toUpperCase();

/// Joins wrapped lines, undoing end-of-line hyphenation.
String joinLine(String acc, String next) {
  final (keep, glue) = _joinAt(acc, next);
  return acc.substring(0, keep) + glue + next;
}

/// How [joinLine] puts [acc] and [next] together: the length of [acc] that
/// stays and what goes between.
(int, String) _joinAt(String acc, String next) {
  if (acc.isEmpty) return (0, '');
  if (acc.endsWith('-') && acc.length > 1 && _isLetter(acc[acc.length - 2]) && next.isNotEmpty) {
    final firstWord = next.split(' ').first.toLowerCase();
    if (_lowerStart.hasMatch(next)) {
      return _keepHyphenBefore.contains(firstWord) ? (acc.length, ' ') : (acc.length - 1, '');
    }
    // A compound broken at its own hyphen ("Smart-" / "Home").
    if (_isLetter(next[0])) return (acc.length, '');
  }
  return (acc.length, ' ');
}

/// [joinLine] for styled text; a space between two italic words is italic.
_Styled _joinStyled(_Styled acc, _Styled next) {
  final (keep, glue) = _joinAt(acc.text, next.text);
  final text = acc.text.substring(0, keep) + glue + next.text;
  final a = acc.styles;
  final b = next.styles;
  if (a == null && b == null) return (text: text, styles: null);
  final left = a ?? List.filled(acc.text.length, 0);
  final right = b ?? List.filled(next.text.length, 0);
  final between = keep > 0 && right.isNotEmpty ? left[keep - 1] & right.first : 0;
  return (text: text, styles: [...left.take(keep), for (var i = 0; i < glue.length; i++) between, ...right]);
}

_Styled _trim(_Styled s) {
  final start = s.text.length - s.text.trimLeft().length;
  final end = s.text.trimRight().length;
  if (start == 0 && end == s.text.length) return s;
  if (end <= start) return (text: '', styles: null);
  return (text: s.text.substring(start, end), styles: s.styles?.sublist(start, end));
}

/// Inline runs for the flags in [styles].
@visibleForTesting
List<InlineRun> runsOf(List<int>? styles) {
  if (styles == null) return const [];
  final runs = <InlineRun>[];
  for (var i = 0; i < styles.length;) {
    var j = i + 1;
    while (j < styles.length && styles[j] == styles[i]) {
      j++;
    }
    if (styles[i] != 0) runs.add(InlineRun(i, j, styles[i]));
    i = j;
  }
  return runs;
}

_Styled _styledOf(DocBlock b) {
  if (b.runs.isEmpty) return (text: b.text, styles: null);
  final styles = List.filled(b.text.length, 0);
  for (final r in b.runs) {
    for (var i = r.start; i < r.end && i < styles.length; i++) {
      styles[i] |= r.flags;
    }
  }
  return (text: b.text, styles: styles);
}

final _midSentence = RegExp(r'[\p{L}\p{N},]$|\p{L}-$', unicode: true);

/// Puts paragraphs back together that a column break or an inserted box,
/// picture or caption cut off mid-sentence; the inserts follow the joined
/// paragraph. The continuation must start in lower case, which a new
/// paragraph practically never does, or follow right after a comma: decks
/// and bylines often end without a full stop. At most one paragraph is
/// skipped, so body text is never pulled across other body text; a tinted
/// box is skipped as a whole.
///
/// A paragraph in [open] ran to the end of its column in a full line, so it
/// goes on in the next paragraph whatever that starts with (German nouns
/// start in upper case).
@visibleForTesting
List<DocBlock> stitchParagraphs(List<DocBlock> blocks, {Set<DocBlock> open = const {}}) {
  final out = [...blocks];
  final cut = {...open};
  for (var i = 0; i < out.length; i++) {
    while (out[i].kind == BlockKind.paragraph && _midSentence.hasMatch(out[i].text)) {
      final next = _continuation(out, i, cut.contains(out[i]));
      if (next == null) break;
      final text = _joinStyled(_styledOf(out[i]), _styledOf(out[next]));
      final joined = DocBlock(
        kind: BlockKind.paragraph,
        text: text.text,
        runs: runsOf(text.styles),
        boxed: out[i].boxed,
      );
      if (cut.contains(out[next])) cut.add(joined);
      out
        ..removeAt(next)
        ..[i] = joined;
    }
  }
  return out;
}

int? _continuation(List<DocBlock> blocks, int i, bool open) {
  final boxed = blocks[i].boxed;
  var skipped = 0;
  var passed = 0;
  for (var j = i + 1; j < blocks.length; j++) {
    final b = blocks[j];
    if (b.boxed != boxed) {
      // The text in a box ends with the box.
      if (boxed) return null;
      continue;
    }
    if (++passed > 4) return null;
    if (b.kind == BlockKind.pageMarker || (b.kind == BlockKind.heading && (open || b.level < 3))) return null;
    if (b.kind != BlockKind.paragraph) continue;
    if (open || _lowerStart.hasMatch(b.text)) return j;
    if (j == i + 1 && blocks[i].text.endsWith(',')) return j;
    if (++skipped > 1) return null;
  }
  return null;
}

/// Turns one region's lines into paragraph blocks. A last paragraph that
/// fills its last line to the edge of the column goes into [open]: the
/// column ended, not the paragraph.
List<DocBlock> _paragraphs(List<ReflowLine> region, double bodySize, double pageWidth, Set<DocBlock> open) {
  region.sort((a, b) {
    final dy = a.t - b.t;
    return dy.abs() > math.min(a.size, b.size) * 0.5 ? dy.sign.toInt() : a.l.compareTo(b.l);
  });
  final textLines = region.where((l) => l.isText).toList();
  if (textLines.isEmpty) {
    return [
      for (final f in region)
        if (f.boxed case final lines?)
          ..._boxBlocks(lines, bodySize, pageWidth)
        else
          DocBlock(kind: BlockKind.image, src: f.figure),
    ];
  }
  final left = textLines.map((l) => l.l).reduce(math.min);
  final right = textLines.map((l) => l.r).reduce(math.max);
  final out = <DocBlock>[];
  _Styled text = (text: '', styles: null);
  var size = 0.0;
  var lineCount = 0;
  ReflowLine? prev;

  void emit() {
    final styled = _trim(text);
    final t = styled.text;
    if (t.isEmpty) return;
    final runs = runsOf(styled.styles);
    final ratio = size / bodySize;
    // Short lines need less: a heading set a size or two above the text
    // (12.5 on 9.5 pt) measures barely 1.3, a lead paragraph is long.
    if ((ratio > 1.3 && t.length < 220) || (ratio > 1.18 && t.length < 90)) {
      out.add(DocBlock(kind: BlockKind.heading, text: t, runs: runs, level: ratio > 1.8 ? 1 : (ratio > 1.45 ? 2 : 3)));
    } else if (ratio < 0.84 && t.length < 400) {
      out.add(DocBlock(kind: BlockKind.caption, text: t, runs: runs));
    } else {
      out.add(DocBlock(kind: BlockKind.paragraph, text: t, runs: runs));
    }
  }

  // Ordinary gap between consecutive lines of this region; only clearly
  // larger gaps separate paragraphs (glyph boxes are too tight to judge the
  // gap against the font size). The lower quartile, not the median: in a
  // box of widely spaced labels above a few lines of text, most gaps are
  // label gaps.
  final gaps = <double>[
    for (var i = 1; i < textLines.length; i++)
      if (textLines[i].t >= textLines[i - 1].b - bodySize * 0.2) math.max(0, textLines[i].t - textLines[i - 1].b),
  ]..sort();
  final lineGap = gaps.length >= 2 ? gaps[(gaps.length - 1) ~/ 4] : bodySize * 0.3;
  final lineBox = _median(textLines.map((l) => l.b - l.t));

  for (final line in region) {
    if (!line.isText) {
      emit();
      text = (text: '', styles: null);
      prev = null;
      final lines = line.boxed;
      out.addAll(
        lines != null ? _boxBlocks(lines, bodySize, pageWidth) : [DocBlock(kind: BlockKind.image, src: line.figure)],
      );
      continue;
    }
    final s = line.size;
    var newPara = prev == null;
    if (prev != null) {
      final gap = line.t - prev.b;
      final sizeJump = (s - prev.size).abs() > prev.size * 0.2;
      final indented = line.l > left + s * 0.9 && prev.l <= left + s * 0.5;
      // A heading's lines are all short, and "vs." or "Nr." end one.
      final prevShort = prev.size < bodySize * 1.18 && prev.r < right - s * 3 && sentenceEnd.hasMatch(prev.text);
      // Lines this far apart are no running text, whatever the region's
      // spacing: rows of a list, labels next to icons.
      final airy = gap > lineBox * 1.8;
      newPara = gap > lineGap + 0.6 * lineBox || airy || sizeJump || indented || prevShort;
    }
    if (newPara) {
      emit();
      text = line._styled;
      size = s;
      lineCount = 1;
    } else {
      text = _joinStyled(text, line._styled);
      lineCount++;
    }
    prev = line;
  }
  emit();
  final last = prev;
  if (last != null && lineCount >= 2 && out.isNotEmpty && out.last.kind == BlockKind.paragraph) {
    if (last.r >= right - math.max(last.size * 2, (right - left) * 0.06)) open.add(out.last);
  }
  return out;
}

/// The blocks of a tinted box: read on their own, columns inside the box
/// included, and marked so they are set apart.
List<DocBlock> _boxBlocks(List<ReflowLine> lines, double bodySize, double pageWidth) {
  final open = <DocBlock>{};
  final blocks = [
    for (final region in xyCut(lines, pageWidth, bodySize))
      if (region.isNotEmpty) ..._paragraphs(region, bodySize, pageWidth, open),
  ];
  return [
    for (final b in stitchParagraphs(_labelLists(blocks, inBox: true), open: open))
      DocBlock(
        kind: b.kind,
        text: b.text,
        runs: b.runs,
        level: b.level,
        marker: b.marker,
        src: b.src,
        alt: b.alt,
        page: b.page,
        boxed: true,
      ),
  ];
}

/// Short lines in a row, two or more of them set like small headings, are a
/// list of labels (contacts, specs), not headings: a heading leads into text.
/// In a box ([inBox]) three short lines are enough. They become list items,
/// which keeps them on their own lines when paragraphs are stitched.
List<DocBlock> _labelLists(List<DocBlock> blocks, {bool inBox = false}) {
  bool short(DocBlock b) =>
      (b.kind == BlockKind.paragraph || (b.kind == BlockKind.heading && b.level == 3)) &&
      b.text.length < 48 &&
      !sentenceEnd.hasMatch(b.text);
  for (var i = 0; i < blocks.length; i++) {
    var j = i;
    while (j < blocks.length && short(blocks[j]) && blocks[j].boxed == blocks[i].boxed) {
      j++;
    }
    // A heading over plain labels is their title, not one of them.
    if (j - i > 3 &&
        blocks[i].kind == BlockKind.heading &&
        blocks.sublist(i + 1, j).every((b) => b.kind != BlockKind.heading)) {
      i++;
    }
    final run = blocks.sublist(i, j);
    if (run.length >= 3 && (inBox || run.where((b) => b.kind == BlockKind.heading).length >= 2)) {
      for (var k = i; k < j; k++) {
        blocks[k] = DocBlock(
          kind: BlockKind.listItem,
          text: blocks[k].text,
          runs: blocks[k].runs,
          level: 1,
          marker: '•',
          boxed: blocks[k].boxed,
        );
      }
    }
    i = math.max(i, j - 1);
  }
  return blocks;
}

final _furniture = RegExp(r'^(\d{1,4}|[ivxlcdm]{1,6}|seite \d+.*|page \d+.*|\d+ ?/ ?\d+)$', caseSensitive: false);

/// Reflows a PDF page (or OCR text-layer page) into blocks.
List<DocBlock> reflowLines(List<ReflowLine> lines, double pageWidth, double pageHeight, int page) {
  // Drop running headers/footers and page numbers in the outer 6 %.
  final body = lines.where((l) {
    if (!l.isText) return true;
    final edge = l.b < pageHeight * 0.06 || l.t > pageHeight * 0.94;
    return !(edge && (l.text.length < 40 || _furniture.hasMatch(l.text)));
  }).toList();
  final blocks = <DocBlock>[DocBlock(kind: BlockKind.pageMarker, page: page)];
  if (body.isEmpty) return blocks;
  final bodySize = _bodySize([
    for (final l in body) ...(l.boxed ?? [l]),
  ]);
  final open = <DocBlock>{};
  for (final region in xyCut(body, pageWidth, bodySize)) {
    if (region.isNotEmpty) blocks.addAll(_paragraphs(region, bodySize, pageWidth, open));
  }
  return stitchParagraphs(_labelLists(blocks), open: open);
}

/// Body text size: the median line size weighted by text length.
double _bodySize(List<ReflowLine> lines) {
  final weighted = <double>[];
  for (final l in lines) {
    if (!l.isText) continue;
    for (var i = 0; i < math.max(1, l.text.length ~/ 20); i++) {
      weighted.add(l.size);
    }
  }
  return _median(weighted);
}

/// True when the page's text is laid out in two or more columns.
bool isMultiColumn(List<ReflowLine> lines, double pageWidth) {
  if (lines.length < 12) return false;
  final bodySize = _median(lines.map((l) => l.size));
  final gapY = paragraphGap(lines, bodySize);
  return xyCut(lines, pageWidth, bodySize, minGapY: gapY).where((r) => r.length >= 4).length >= 2 &&
      _verticalGapAnywhere(lines, pageWidth, bodySize, gapY);
}

bool _verticalGapAnywhere(List<ReflowLine> lines, double pageWidth, double bodySize, double gapY) {
  final minGapX = math.max(bodySize * 0.8, pageWidth * 0.012);
  if (_verticalGap(lines, minGapX) != null) return true;
  for (final g in _horizontalGaps(lines, gapY)) {
    final mid = (g.$1 + g.$2) / 2;
    if (_verticalGap(lines.where((l) => l.b > mid).toList(), minGapX) != null) return true;
    if (_verticalGap(lines.where((l) => l.b <= mid).toList(), minGapX) != null) return true;
  }
  return false;
}

/// One recognised line of a scanned page. Boxes are normalised to 0..1,
/// origin top-left, on the page as it is shown (rotation applied).
class OcrLine {
  OcrLine(this.words, this.boxes);

  /// The words in reading order; none is empty or holds a space.
  final List<String> words;

  /// x, y, w, h of the line, then of each word.
  final Float32List boxes;

  String get text => words.join(' ');
  double get x => boxes[0];
  double get y => boxes[1];
  double get w => boxes[2];
  double get h => boxes[3];

  /// x, y, w, h of word [i].
  (double, double, double, double) word(int i) =>
      (boxes[4 + i * 4], boxes[5 + i * 4], boxes[6 + i * 4], boxes[7 + i * 4]);
}

/// OCR text layer (docs/SYNC.md "OCR text layers"): the scanned pages only.
class TextLayer {
  TextLayer(this.pages);

  /// page number → recognised lines in reading order.
  final Map<int, List<OcrLine>> pages;

  /// Parses off the UI thread: a long book's layer is many megabytes.
  static Future<TextLayer?> load(Uint8List? bytes) async => bytes == null ? null : compute(parse, bytes);

  static TextLayer? parse(Uint8List? bytes) {
    if (bytes == null) return null;
    try {
      final j = jsonDecode(utf8.decode(bytes)) as Map<String, Object?>;
      final out = <int, List<OcrLine>>{};
      for (final pg in (j['pages'] as List? ?? const [])) {
        final m = (pg as Map).cast<String, Object?>();
        if (m['ocr'] != true) continue;
        final lines = <OcrLine>[];
        for (final ln in (m['lines'] as List? ?? const [])) {
          final lm = (ln as Map).cast<String, Object?>();
          final words = <String>[];
          final boxes = <double>[for (final v in (lm['b'] as List).cast<num>().take(4)) v.toDouble()];
          for (final w in (lm['w'] as List? ?? const [])) {
            final wm = (w as Map).cast<String, Object?>();
            final t = ((wm['t'] as String?) ?? '').replaceAll(RegExp(r'\s+'), '');
            final b = (wm['b'] as List?)?.cast<num>();
            if (t.isEmpty || b == null || b.length < 4) continue;
            words.add(t);
            boxes.addAll([for (final v in b.take(4)) v.toDouble()]);
          }
          if (words.isEmpty || boxes.length != 4 + words.length * 4) continue;
          lines.add(OcrLine(words, Float32List.fromList(boxes)));
        }
        out[(m['page'] as num).toInt()] = ocrReadingOrder(lines);
      }
      return TextLayer(out);
    } on Object {
      return null;
    }
  }
}

/// Reflow view of a PDF: one section per page, so locators map 1:1 to pages
/// (`section == page - 1`) and switching between original and reflow keeps
/// the reading position.
class PdfReflowSource extends ReflowSource {
  PdfReflowSource._(this.doc, this.textLayer, this.toc);

  static Future<PdfReflowSource> open(PdfDocument doc, {TextLayer? textLayer}) async {
    final toc = <TocEntry>[];
    void walk(List<PdfOutlineNode> nodes, int depth) {
      for (final n in nodes) {
        final page = n.dest?.pageNumber;
        if (page != null && n.title.trim().isNotEmpty) {
          toc.add(TocEntry(title: n.title.trim(), section: page - 1, depth: depth));
        }
        walk(n.children, depth + 1);
      }
    }

    try {
      walk(await doc.loadOutline(), 0);
    } on Object {
      // Outline is optional.
    }
    return PdfReflowSource._(doc, textLayer, toc);
  }

  final PdfDocument doc;
  final TextLayer? textLayer;
  @override
  final List<TocEntry> toc;
  final _cache = <int, DocSection>{};
  final _order = <int>[];
  final _images = <String, Uint8List>{};

  @override
  int get sectionCount => doc.pages.length;

  @override
  late final List<int> sectionChars = List.filled(doc.pages.length, 2000);

  @override
  int? get fixedPageCount => doc.pages.length;

  @override
  bool get continuous => true;

  @override
  Future<DocSection> section(int index) async {
    final cached = _cache[index];
    if (cached != null) return cached;
    final page = doc.pages[index];
    final symbols = <Rect>[];
    final lines = await withFigures(page, await pageLines(index + 1, symbols: symbols, styled: true), symbols: symbols);
    final blocks = reflowLines(lines, page.width, page.height, index + 1);
    final s = DocSection(index: index, blocks: blocks);
    _cache[index] = s;
    _order.add(index);
    if (_order.length > 6) _cache.remove(_order.removeAt(0));
    return s;
  }

  /// The page's text without rendering it for pictures, which is what
  /// makes [section] slow; their labels stay in the text here.
  @override
  Future<DocSection> searchSection(int index) async {
    final cached = _cache[index];
    if (cached != null) return cached;
    final page = doc.pages[index];
    return DocSection(
      index: index,
      blocks: reflowLines(await pageLines(index + 1), page.width, page.height, index + 1),
    );
  }

  /// Lines of a page from the PDF text layer, or from OCR when it has none.
  /// Boxes of icon glyphs go to [symbols] when given. [styled] reads the
  /// fonts for italics as well, which search and analysis can do without.
  Future<List<ReflowLine>> pageLines(int pageNumber, {List<Rect>? symbols, bool styled = false}) async {
    // The PDF's own text: the character styles count its characters.
    final page = doc.pages[pageNumber - 1].nativePage;
    final raw = await page.loadText();
    final styles = raw != null && styled ? await loadCharStyles(page) : null;
    var lines = raw == null
        ? <ReflowLine>[]
        : linesFromChars(raw.fullText, raw.charRects, page.height, symbols: symbols, styles: styles);
    final ocr = textLayer?.pages[pageNumber];
    if (lines.length < 2 && ocr != null) {
      lines = [
        for (final l in ocr)
          ReflowLine.fromBox(
            l.text,
            l.x * page.width,
            l.y * page.height,
            (l.x + l.w) * page.width,
            (l.y + l.h) * page.height,
          ),
      ];
    }
    return lines;
  }

  /// Adds the page's pictures and drawings as figure lines and drops the
  /// text that belongs to them (labels inside a chart, lettering on a photo).
  /// The lines and pictures on a tinted box are gathered into one box line.
  Future<List<ReflowLine>> withFigures(PdfPage page, List<ReflowLine> lines, {List<Rect> symbols = const []}) async {
    final scale = math.min(300 / page.width, 600 / page.height);
    final w = math.max(1, (page.width * scale).round());
    final h = math.max(1, (page.height * scale).round());
    PdfImage? image;
    try {
      image = await page.render(
        width: w,
        height: h,
        fullWidth: w.toDouble(),
        fullHeight: h.toDouble(),
        backgroundColor: 0xFFFFFFFF,
        annotationRenderingMode: PdfAnnotationRenderingMode.none,
      );
    } on Object {
      return lines;
    }
    if (image == null) return lines;
    final bodySize = _bodySize(lines);
    final _FigureScan scan;
    try {
      scan = (
        bgra: Uint8List.fromList(image.pixels),
        width: image.width,
        height: image.height,
        scale: image.width / page.width,
        textBoxes: [for (final l in lines) Rect.fromLTRB(l.l, l.t, l.r, l.b)],
        textChars: [for (final l in lines) l.text.length],
        prose: [for (final l in lines) l.text.length >= 15 && l.size >= bodySize * 0.85],
        symbols: symbols,
      );
    } finally {
      image.dispose();
    }
    // The pixel scan takes a phone tens of milliseconds a page, too long for
    // the UI isolate while the reflow scrolls on into the next page.
    final (boxes, found) = await compute(_scanFigures, scan);
    if (found.isEmpty && boxes.isEmpty) return lines;
    final drop = {for (final (_, inside) in found) ...inside};
    final all = [
      for (var i = 0; i < lines.length; i++)
        if (!drop.contains(i)) lines[i],
      for (final (r, _) in found) ReflowLine.figure(_figureKey(page.pageNumber, r), r),
    ];
    if (boxes.isEmpty) return all;
    final inBox = <ReflowLine, int>{};
    for (final l in all) {
      final c = Offset((l.l + l.r) / 2, (l.t + l.b) / 2);
      final k = boxes.indexWhere((b) => b.rect.contains(c));
      if (k >= 0) inBox[l] = k;
    }
    return [
      for (final l in all)
        if (!inBox.containsKey(l)) l,
      for (var k = 0; k < boxes.length; k++)
        if (inBox.values.contains(k))
          _box([
            for (final l in all)
              if (inBox[l] == k) l,
          ]),
    ];
  }

  /// The box takes the place of what is on it. Its fill may reach into the
  /// gutter, so the gutter would no longer separate the columns around it.
  static ReflowLine _box(List<ReflowLine> lines) {
    var r = Rect.fromLTRB(lines.first.l, lines.first.t, lines.first.r, lines.first.b);
    for (final l in lines) {
      r = r.expandToInclude(Rect.fromLTRB(l.l, l.t, l.r, l.b));
    }
    return ReflowLine.box(r, lines);
  }

  static String _figureKey(int page, Rect r) =>
      'fig:$page:${[r.left, r.top, r.right, r.bottom].map((v) => v.toStringAsFixed(1)).join(',')}';

  static (int, Rect)? _parseFigure(String key) {
    final parts = key.split(':');
    if (parts.length != 3 || parts[0] != 'fig') return null;
    final page = int.tryParse(parts[1]);
    final v = parts[2].split(',').map(double.tryParse).toList();
    if (page == null || v.length != 4 || v.contains(null)) return null;
    return (page, Rect.fromLTRB(v[0]!, v[1]!, v[2]!, v[3]!));
  }

  /// Figures show at up to twice their size in points, like a 144 dpi image.
  @override
  Size? imageSize(String key) {
    final f = _parseFigure(key);
    return f == null ? null : Size(f.$2.width * 2, f.$2.height * 2);
  }

  /// Renders a figure's area of its page.
  @override
  Future<Uint8List?> resource(String key) async {
    final cached = _images.remove(key);
    if (cached != null) return _images[key] = cached;
    final f = _parseFigure(key);
    if (f == null || f.$1 < 1 || f.$1 > doc.pages.length) return null;
    final page = doc.pages[f.$1 - 1];
    final r = f.$2;
    // Sharp on a phone held upright, without rendering huge bitmaps.
    final scale = math.min(3.0, 1400 / math.max(1, r.width));
    final w = math.max(1, (r.width * scale).round());
    final h = math.max(1, (r.height * scale).round());
    try {
      final image = await page.render(
        x: (r.left * scale).round(),
        y: (r.top * scale).round(),
        width: w,
        height: h,
        fullWidth: page.width * scale,
        fullHeight: page.height * scale,
        backgroundColor: 0xFFFFFFFF,
        annotationRenderingMode: PdfAnnotationRenderingMode.none,
      );
      if (image == null) return null;
      final bytes = bmpFromBgra(image.pixels, image.width, image.height);
      image.dispose();
      _images[key] = bytes;
      while (_images.length > 3) {
        _images.remove(_images.keys.first);
      }
      return bytes;
    } on Object {
      return null;
    }
  }
}

/// Samples a few pages to decide whether reflow helps and is possible.
Future<({bool hasText, bool multiColumn})> analysePdf(PdfDocument doc, {TextLayer? layer}) async {
  final count = doc.pages.length;
  final samples = {0, count ~/ 2, math.min(count - 1, 2)}.where((i) => i >= 0 && i < count);
  var hasText = false;
  var multi = false;
  final source = await PdfReflowSource.open(doc, textLayer: layer);
  for (final i in samples) {
    final lines = await source.pageLines(i + 1);
    if (lines.length >= 3) hasText = true;
    if (isMultiColumn(lines, doc.pages[i].width)) multi = true;
  }
  return (hasText: hasText, multiColumn: multi);
}

import 'dart:typed_data';

import 'pdf_reflow.dart' show OcrLine;

/// A gap wider than this many average character widths ends a line segment.
/// Word spaces in the OCR layers measure 0.5 to 1.5 character widths, the
/// gutter between a margin note and the body 8 and more.
const double _gutterChars = 3;

/// [lines] of one scanned page in reading order.
///
/// Tesseract sometimes reads a margin note and the body text beside it as one
/// line, so dragging a selection down the body picks up the margin as well.
/// Lines are first cut where words are a column gutter apart; the pieces are
/// then ordered by their position on the page (see [_order]).
List<OcrLine> ocrReadingOrder(List<OcrLine> lines) => _order([for (final l in lines) ...splitAtGutters(l)]);

/// [line] cut into pieces wherever two neighbouring words are further apart
/// than a column gutter.
List<OcrLine> splitAtGutters(OcrLine line) {
  final n = line.words.length;
  if (n < 2) return [line];
  var chars = 0;
  var width = 0.0;
  for (var i = 0; i < n; i++) {
    chars += line.words[i].length;
    width += line.word(i).$3;
  }
  final gutter = _gutterChars * width / chars;
  final pieces = <OcrLine>[];
  var start = 0;
  for (var i = 1; i < n; i++) {
    final (px, _, pw, _) = line.word(i - 1);
    final (x, _, _, _) = line.word(i);
    if (x - (px + pw) > gutter) {
      pieces.add(_piece(line, start, i));
      start = i;
    }
  }
  if (start == 0) return [line];
  return pieces..add(_piece(line, start, n));
}

/// Words [start] until [end] of [line] as a line of their own.
OcrLine _piece(OcrLine line, int start, int end) {
  final boxes = Float32List(4 + (end - start) * 4);
  var left = double.infinity;
  var top = double.infinity;
  var right = double.negativeInfinity;
  var bottom = double.negativeInfinity;
  for (var i = start; i < end; i++) {
    final (x, y, w, h) = line.word(i);
    boxes.setAll(4 + (i - start) * 4, [x, y, w, h]);
    if (x < left) left = x;
    if (y < top) top = y;
    if (x + w > right) right = x + w;
    if (y + h > bottom) bottom = y + h;
  }
  boxes.setAll(0, [left, top, right - left, bottom - top]);
  return OcrLine(line.words.sublist(start, end), boxes);
}

/// Reading order of text lines after T. M. Breuel, "High Performance
/// Document Layout Analysis" (2003): a line comes before another one if
///
/// 1. both overlap horizontally and it is the upper one, or
/// 2. it lies entirely to the left of the other one and no line between the
///    two (vertically) reaches across both.
///
/// A topological sort then yields one order that keeps every column together
/// and puts left columns before right ones, unless a line spanning both, such
/// as a headline, separates them. Lines that the rules leave free keep the
/// order from top to bottom.
List<OcrLine> _order(List<OcrLine> lines) {
  final n = lines.length;
  if (n < 2) return lines;
  // Positions sorted from top to bottom (then left to right), so the lines
  // between two lines are those between them in this list.
  final byY = List<int>.generate(n, (i) => i);
  double cy(int i) => lines[i].y + lines[i].h / 2;
  byY.sort((a, b) {
    final c = cy(a).compareTo(cy(b));
    return c != 0 ? c : lines[a].x.compareTo(lines[b].x);
  });
  final l = Float64List(n);
  final r = Float64List(n);
  final c = Float64List(n);
  for (var k = 0; k < n; k++) {
    final line = lines[byY[k]];
    l[k] = line.x;
    r[k] = line.x + line.w;
    c[k] = cy(byY[k]);
  }

  // Edges between positions in byY.
  final next = List<List<int>>.generate(n, (_) => []);
  final waiting = List<int>.filled(n, 0);
  void edge(int from, int to) {
    next[from].add(to);
    waiting[to]++;
  }

  // Rule 2 asks whether a line strictly between p and q (vertically) reaches
  // across both. Instead of scanning those lines for every pair, two running
  // extremes over the lines between p and the current q answer it: a page of
  // a table has hundreds of pieces.
  for (var p = 0; p < n; p++) {
    // Rightmost end of the lines between that start left of p's right edge.
    var reachRight = double.negativeInfinity;
    // Leftmost start of the lines between that end right of p's left edge.
    var reachLeft = double.infinity;
    var k = p + 1;
    while (k < n && c[k] <= c[p]) {
      k++;
    }
    for (var q = p + 1; q < n; q++) {
      for (; k < q && c[k] < c[q]; k++) {
        if (l[k] < r[p] && r[k] > reachRight) reachRight = r[k];
        if (r[k] > l[p] && l[k] < reachLeft) reachLeft = l[k];
      }
      if (l[p] < r[q] && l[q] < r[p]) {
        edge(p, q);
      } else if (r[p] <= l[q]) {
        // p is left of q.
        if (reachRight <= l[q]) edge(p, q);
      } else if (reachLeft >= r[q]) {
        // q is left of p.
        edge(q, p);
      }
    }
  }

  // Kahn's algorithm, taking the topmost free line first. OCR noise can make
  // the rules contradict each other; the topmost remaining line then breaks
  // the cycle.
  final out = <OcrLine>[];
  final done = List<bool>.filled(n, false);
  for (var step = 0; step < n; step++) {
    var pick = -1;
    for (var k = 0; k < n; k++) {
      if (done[k]) continue;
      if (waiting[k] == 0) {
        pick = k;
        break;
      }
      if (pick < 0) pick = k;
    }
    done[pick] = true;
    out.add(lines[byY[pick]]);
    for (final k in next[pick]) {
      waiting[k]--;
    }
  }
  return out;
}

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Rect;

/// Finds pictures, charts and drawings on a rendered PDF page.
///
/// PDF text is known exactly, everything else is not: images and vector
/// drawings carry no structure the reader can query on every platform. So
/// the page is rendered small, the known text lines are masked out, and
/// what is left that differs from the page background is grouped into
/// regions. Thin long strokes (column rules, separators) are dropped first,
/// otherwise they would chain neighbouring figures and text together.
///
/// [bgra] is the page rendered at [scale] pixels per point. [textBoxes] are
/// text lines in top-left page points, [textChars] their lengths and
/// [prose] marks lines of running text (body size, sentence length).
/// Returns figure rectangles in page points, each with the indices of the
/// text boxes that belong to it (labels, lettering on a picture).
List<(Rect, List<int>)> findFigureRegions({
  required Uint8List bgra,
  required int width,
  required int height,
  required double scale,
  required List<Rect> textBoxes,
  required List<int> textChars,
  required List<bool> prose,
}) {
  const cell = 4;
  final gw = (width + cell - 1) ~/ cell;
  final gh = (height + cell - 1) ~/ cell;
  if (gw < 4 || gh < 4 || bgra.length < width * height * 4) return const [];

  // Page background: the most common colour, quantised to 4 bits a channel.
  final counts = <int, int>{};
  for (var i = 0; i < width * height; i += 5) {
    final o = i * 4;
    final key = (bgra[o] >> 4) << 8 | (bgra[o + 1] >> 4) << 4 | (bgra[o + 2] >> 4);
    counts[key] = (counts[key] ?? 0) + 1;
  }
  var bg = 0xFFF;
  var best = -1;
  counts.forEach((k, n) {
    if (n > best) {
      best = n;
      bg = k;
    }
  });
  final bgB = ((bg >> 8) & 15) * 16 + 8;
  final bgG = ((bg >> 4) & 15) * 16 + 8;
  final bgR = (bg & 15) * 16 + 8;

  // Cells covered by text, with a little room for anti-aliasing.
  final text = Uint8List(gw * gh);
  for (final r in textBoxes) {
    final pad = 1.5 + 0.2 * r.height;
    final x0 = (((r.left - pad) * scale) / cell).floor().clamp(0, gw - 1);
    final x1 = (((r.right + pad) * scale) / cell).floor().clamp(0, gw - 1);
    final y0 = (((r.top - pad) * scale) / cell).floor().clamp(0, gh - 1);
    final y1 = (((r.bottom + pad) * scale) / cell).floor().clamp(0, gh - 1);
    for (var y = y0; y <= y1; y++) {
      for (var x = x0; x <= x1; x++) {
        text[y * gw + x] = 1;
      }
    }
  }

  // Ink per cell, and the tight pixel box of the ink in each cell.
  final ink = Uint16List(gw * gh);
  final minX = Int32List(gw * gh)..fillRange(0, gw * gh, 1 << 30);
  final minY = Int32List(gw * gh)..fillRange(0, gw * gh, 1 << 30);
  final maxX = Int32List(gw * gh)..fillRange(0, gw * gh, -1);
  final maxY = Int32List(gw * gh)..fillRange(0, gw * gh, -1);
  final filled = Uint16List(gw * gh); // non-background pixels under text
  for (var y = 0; y < height; y++) {
    final row = (y ~/ cell) * gw;
    for (var x = 0; x < width; x++) {
      final c = row + x ~/ cell;
      final o = (y * width + x) * 4;
      final d = math.max((bgra[o] - bgB).abs(), math.max((bgra[o + 1] - bgG).abs(), (bgra[o + 2] - bgR).abs()));
      if (d <= 48) continue;
      if (text[c] == 1) {
        filled[c]++;
        continue;
      }
      ink[c]++;
      if (x < minX[c]) minX[c] = x;
      if (x > maxX[c]) maxX[c] = x;
      if (y < minY[c]) minY[c] = y;
      if (y > maxY[c]) maxY[c] = y;
    }
  }
  final on = Uint8List(gw * gh);
  for (var i = 0; i < on.length; i++) {
    if (ink[i] >= 2) on[i] = 1;
  }

  // Drop rules between columns and under headings: long runs of cells whose
  // ink does not touch the ink of the cells beside them. A rule that runs
  // past a picture is still a rule; the picture keeps its own cells.
  bool isOn(int x, int y) => x >= 0 && y >= 0 && x < gw && y < gh && on[y * gw + x] == 1;
  bool joinedX(int x, int y) {
    final c = y * gw + x;
    return (isOn(x - 1, y) && maxX[c - 1] >= minX[c] - 2) || (isOn(x + 1, y) && minX[c + 1] <= maxX[c] + 2);
  }

  bool joinedY(int x, int y) {
    final c = y * gw + x;
    return (isOn(x, y - 1) && maxY[c - gw] >= minY[c] - 2) || (isOn(x, y + 1) && minY[c + gw] <= maxY[c] + 2);
  }

  final drop = <int>[];
  final longV = math.max(6, (gh * 0.2).round());
  for (var x = 0; x < gw; x++) {
    var y = 0;
    while (y < gh) {
      if (!isOn(x, y)) {
        y++;
        continue;
      }
      var e = y;
      var thin = 0;
      while (isOn(x, e)) {
        if (!joinedX(x, e)) thin++;
        e++;
      }
      if (e - y >= longV && thin >= (e - y) * 0.6) {
        for (var k = y; k < e; k++) {
          drop.add(k * gw + x);
        }
      }
      y = e;
    }
  }
  final longH = math.max(6, (gw * 0.25).round());
  for (var y = 0; y < gh; y++) {
    var x = 0;
    while (x < gw) {
      if (!isOn(x, y)) {
        x++;
        continue;
      }
      var e = x;
      var thin = 0;
      while (isOn(e, y)) {
        if (!joinedY(e, y)) thin++;
        e++;
      }
      if (e - x >= longH && thin >= (e - x) * 0.6) {
        for (var k = x; k < e; k++) {
          drop.add(y * gw + k);
        }
      }
      x = e;
    }
  }
  for (final i in drop) {
    on[i] = 0;
  }
  // Text printed on a coloured area (an info box, a title on a photo) joins
  // the parts of that area; text on the bare page keeps things apart.
  for (var i = 0; i < on.length; i++) {
    if (text[i] == 1 && filled[i] >= cell * cell * 0.85) {
      on[i] = 2;
      final x = (i % gw) * cell;
      final y = (i ~/ gw) * cell;
      minX[i] = x;
      minY[i] = y;
      maxX[i] = math.min(width - 1, x + cell - 1);
      maxY[i] = math.min(height - 1, y + cell - 1);
    }
  }

  // Connected regions; cells up to one empty cell apart still connect.
  final seen = Uint8List(gw * gh);
  final regions = <(Rect, int)>[]; // pixel box, ink cells
  final stack = <int>[];
  for (var i = 0; i < on.length; i++) {
    if (on[i] != 1 || seen[i] == 1) continue;
    var n = 0; // ink cells; joining cells under text do not count
    var cx0 = gw, cy0 = gh, cx1 = -1, cy1 = -1;
    var px0 = 1 << 30, py0 = 1 << 30, px1 = -1, py1 = -1;
    seen[i] = 1;
    stack.add(i);
    while (stack.isNotEmpty) {
      final c = stack.removeLast();
      if (on[c] == 1) n++;
      final x = c % gw;
      final y = c ~/ gw;
      cx0 = math.min(cx0, x);
      cx1 = math.max(cx1, x);
      cy0 = math.min(cy0, y);
      cy1 = math.max(cy1, y);
      px0 = math.min(px0, minX[c]);
      px1 = math.max(px1, maxX[c]);
      py0 = math.min(py0, minY[c]);
      py1 = math.max(py1, maxY[c]);
      for (var dy = -2; dy <= 2; dy++) {
        final ny = y + dy;
        if (ny < 0 || ny >= gh) continue;
        for (var dx = -2; dx <= 2; dx++) {
          final nx = x + dx;
          if (nx < 0 || nx >= gw) continue;
          final k = ny * gw + nx;
          if (on[k] != 0 && seen[k] == 0) {
            seen[k] = 1;
            stack.add(k);
          }
        }
      }
    }
    // Specks (stray anti-aliasing, scan noise) are not worth grouping.
    if (n >= 3) regions.add((Rect.fromLTRB(px0 / scale, py0 / scale, (px1 + 1) / scale, (py1 + 1) / scale), n));
  }
  // Grouping is quadratic; a noisy scan should not stall the reader.
  if (regions.length > 150) {
    regions.sort((a, b) => b.$2.compareTo(a.$2));
    regions.removeRange(150, regions.length);
  }

  // Parts of one drawing (the bars of a chart, a photo with its frame) lie
  // close together; running text between two parts keeps them apart.
  final reach = 3 * cell / scale;
  final parts = [for (final (r, n) in regions) (r, n)];
  bool proseBetween(Rect a, Rect b) {
    final span = a.expandToInclude(b);
    for (var i = 0; i < textBoxes.length; i++) {
      final c = textBoxes[i].center;
      if (prose[i] && span.contains(c) && !a.contains(c) && !b.contains(c)) return true;
    }
    return false;
  }

  var merged = true;
  while (merged) {
    merged = false;
    outer:
    for (var a = 0; a < parts.length; a++) {
      for (var b = a + 1; b < parts.length; b++) {
        if (parts[a].$1.inflate(reach).overlaps(parts[b].$1) && !proseBetween(parts[a].$1, parts[b].$1)) {
          parts[a] = (parts[a].$1.expandToInclude(parts[b].$1), parts[a].$2 + parts[b].$2);
          parts.removeAt(b);
          merged = true;
          break outer;
        }
      }
    }
  }

  final pageW = width / scale;
  final pageH = height / scale;
  final pageArea = pageW * pageH;
  final cellArea = (cell / scale) * (cell / scale);
  final totalChars = textChars.fold(0, (a, b) => a + b);
  final out = <(Rect, List<int>)>[];
  for (final (f, n) in parts) {
    // Big enough to matter, and filled enough not to be stray specks.
    if (f.width < 40 || f.height < 30 || f.width * f.height < pageArea * 0.01) continue;
    if (n * cellArea < f.width * f.height * 0.12) continue;
    // Short labels at the edge belong to the drawing (axis labels, units).
    var box = f;
    var grown = true;
    while (grown) {
      grown = false;
      for (var i = 0; i < textBoxes.length; i++) {
        final t = textBoxes[i];
        if (prose[i] || textChars[i] > 12 || box.contains(t.center)) continue;
        if (box.inflate(math.max(12, t.height * 1.5)).overlaps(t)) {
          box = box.expandToInclude(t);
          grown = true;
        }
      }
    }
    final inside = [
      for (var i = 0; i < textBoxes.length; i++)
        if (box.contains(textBoxes[i].center)) i,
    ];
    final chars = inside.fold(0, (a, i) => a + textChars[i]);
    // A tinted box behind paragraphs, or a full-page picture with the
    // article on top, is background: the text is the content.
    if (inside.where((i) => prose[i]).length >= 2 || (chars > 60 && chars > totalChars * 0.5)) continue;
    for (final i in inside) {
      box = box.expandToInclude(textBoxes[i]);
    }
    // A little air, so lettering at the edge is not cut.
    out.add((box.inflate(3).intersect(Rect.fromLTWH(0, 0, pageW, pageH)), inside));
    if (out.length == 12) break;
  }
  return out;
}

/// Wraps BGRA pixels in a BMP container, which every image decoder reads
/// without a costly compression step.
Uint8List bmpFromBgra(Uint8List bgra, int width, int height) {
  const header = 54;
  final out = Uint8List(header + width * height * 4);
  final d = ByteData.view(out.buffer);
  out[0] = 0x42; // 'B'
  out[1] = 0x4D; // 'M'
  d.setUint32(2, out.length, Endian.little);
  d.setUint32(10, header, Endian.little);
  d.setUint32(14, 40, Endian.little);
  d.setInt32(18, width, Endian.little);
  d.setInt32(22, -height, Endian.little); // negative: rows run top-down
  d.setUint16(26, 1, Endian.little);
  d.setUint16(28, 32, Endian.little);
  d.setUint32(34, width * height * 4, Endian.little);
  out.setRange(header, out.length, bgra);
  return out;
}

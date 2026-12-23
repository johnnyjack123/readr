import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:readr/reader/document/doc_model.dart';
import 'package:readr/reader/document/pdf_char_styles_ffi.dart';
import 'package:readr/reader/document/pdf_figures.dart';
import 'package:readr/reader/document/pdf_reflow.dart';

/// Glyph boxes as PDFium reports them: tight around the ink, so
/// punctuation sits high (’ “ +) or low (, „) on the line.
(String, List<PdfRect>) _typeset(List<String> lines, {double size = 10, double leading = 12, double top = 100}) {
  final text = StringBuffer();
  final rects = <PdfRect>[];
  const pageHeight = 800.0;
  for (var li = 0; li < lines.length; li++) {
    final base = pageHeight - top - li * leading;
    var x = 50.0;
    for (final ch in lines[li].split('')) {
      final (lo, hi) = switch (ch) {
        ',' || '„' => (-0.2, 0.1),
        '.' => (0.0, 0.1),
        '+' => (0.1, 0.6),
        '’' || '“' => (0.45, 0.72),
        '-' => (0.25, 0.32),
        'g' || 'p' || 'y' => (-0.22, 0.5),
        _ when ch.toUpperCase() == ch && ch.toLowerCase() != ch => (0.0, 0.72),
        'd' || 'f' || 'h' || 'k' || 'l' || 't' || 'b' => (0.0, 0.75),
        _ when RegExp(r'[0-9]').hasMatch(ch) => (0.0, 0.7),
        _ => (0.0, 0.5),
      };
      final w = ch == ' ' ? 0.0 : size * 0.5;
      text.write(ch);
      rects.add(PdfRect(x, base + hi * size, x + w, base + lo * size));
      x += size * 0.55;
    }
    text.write('\r\n');
    rects
      ..add(const PdfRect(0, 0, 0, 0))
      ..add(const PdfRect(0, 0, 0, 0));
  }
  return (text.toString(), rects);
}

void main() {
  test('punctuation stays on its line', () {
    final (text, rects) = _typeset(['nur SFP+, DAC und Fiber', 'der c’t 14/2026 „Smart Home“', 'sind erträglich.']);
    final lines = linesFromChars(text, rects, 800);
    expect(lines.map((l) => l.text), ['nur SFP+, DAC und Fiber', 'der c’t 14/2026 „Smart Home“', 'sind erträglich.']);
  });

  test('boxes as wide as the advance split no word where the PDF has its own spaces', () {
    // Like the c't's text faces: every box is about as wide as the advance,
    // so the gaps between boxes are small and even, and a loose pair like
    // "ur" leaves a gap close to the usual rule. The PDF's spaces are there.
    const line = 'Guter Journalismus kostet 7 Euro. Der Ingenieur versteht es, fair und wahr.';
    final text = StringBuffer();
    final rects = <PdfRect>[];
    var x = 40.0;
    for (final ch in line.split('')) {
      text.write(ch);
      if (ch == ' ') {
        rects.add(PdfRect(x + 0.7, 700, x + 4.6, 700));
        x += 5;
        continue;
      }
      final loose = ch == 'r' && ['u', 'h', 't'].any((p) => text.toString().endsWith('${p}r'));
      final tall = RegExp(r'[A-Z0-9bdfhklt]').hasMatch(ch);
      x += loose ? 2.15 : 1.45;
      rects.add(PdfRect(x, tall ? 706.1 : 704.4, x + 3.8, 700));
      x += 3.8;
    }
    expect(linesFromChars(text.toString(), rects, 800).single.text, line);
  });

  test('a heading two sizes above the text stays one heading', () {
    // 12 on 9.5 pt measures about 1.26: short lines like these are headings,
    // and "vs." at the end of the first line does not end it.
    final (ht, hr) = _typeset(['Zeitkristall vs.', 'Schwingungsquarz'], size: 12, leading: 15, top: 100);
    final (bt, br) = _typeset(
      List.filled(10, 'Wie muss ich mir den grundlegenden Unterschied'),
      size: 9.5,
      leading: 11.5,
      top: 150,
    );
    final lines = linesFromChars(ht + bt, [...hr, ...br], 800);
    final blocks = reflowLines(lines, 600, 800, 1).where((b) => b.kind != BlockKind.pageMarker).toList();
    expect(blocks.first.kind, BlockKind.heading);
    expect(blocks.first.text, 'Zeitkristall vs. Schwingungsquarz');
    expect(blocks[1].kind, BlockKind.paragraph);
  });

  test('glyphs from symbol fonts are dropped', () {
    final (text, rects) = _typeset(['Zeitkind \uE01A']);
    expect(linesFromChars(text, rects, 800).single.text, 'Zeitkind');
  });

  group('figures', () {
    const w = 300, h = 400;
    const scale = 0.5; // 600 x 800 pt page
    Uint8List page() => Uint8List(w * h * 4)..fillRange(0, w * h * 4, 255);
    void fill(Uint8List px, int x0, int y0, int x1, int y1, List<int> bgr) {
      for (var y = y0; y < y1; y++) {
        for (var x = x0; x < x1; x++) {
          final o = (y * w + x) * 4;
          px[o] = bgr[0];
          px[o + 1] = bgr[1];
          px[o + 2] = bgr[2];
        }
      }
    }

    test('a photo next to a column rule is found without the rule', () {
      final px = page();
      fill(px, 150, 20, 151, 380, [40, 40, 40]); // rule along the gutter
      fill(px, 154, 100, 280, 180, [200, 120, 40]); // photo in the right column
      final found = findFigureRegions(
        bgra: px,
        width: w,
        height: h,
        scale: scale,
        textBoxes: const [Rect.fromLTRB(20, 40, 280, 52), Rect.fromLTRB(320, 380, 560, 392)],
        textChars: const [40, 40],
        prose: const [true, true],
      );
      expect(found, hasLength(1));
      final r = found.single.$1;
      expect(r.left, closeTo(308, 4));
      expect(r.right, closeTo(560, 4));
      expect(r.top, closeTo(200, 4));
      expect(r.bottom, closeTo(360, 4));
    });

    test('a tinted box behind paragraphs stays text', () {
      final px = page();
      fill(px, 20, 100, 140, 200, [190, 190, 190]);
      final boxes = [for (var i = 0; i < 6; i++) Rect.fromLTRB(50, 210 + i * 24.0, 270, 222 + i * 24.0)];
      final found = findFigureRegions(
        bgra: px,
        width: w,
        height: h,
        scale: scale,
        textBoxes: boxes,
        textChars: List.filled(6, 40),
        prose: List.filled(6, true),
      );
      expect(found, isEmpty);
    });

    test('rules between labels in a box stay rules where a label hides them', () {
      // A contact box: labels with a rule under each, the rule so close above
      // the next label that the label's mask covers its left part.
      final px = page();
      fill(px, 100, 40, 185, 170, [236, 236, 236]);
      final labels = <Rect>[];
      for (var i = 0; i < 5; i++) {
        final top = 136 + i * 23.3;
        labels.add(Rect.fromLTRB(244, top, 290, top + 8.5));
        final y = ((top + 16.3) * scale).round();
        fill(px, 120, y, 183, y + 1, [40, 40, 40]);
      }
      final found = findFigureRegions(
        bgra: px,
        width: w,
        height: h,
        scale: scale,
        textBoxes: labels,
        textChars: List.filled(5, 10),
        prose: List.filled(5, false),
        boxes: [(rect: const Rect.fromLTRB(200, 80, 370, 340), b: 236, g: 236, r: 236)],
      );
      expect(found, isEmpty);
    });

    test('bars of a chart and their labels form one figure', () {
      final px = page();
      for (var i = 0; i < 6; i++) {
        fill(px, 30 + i * 30, 250 - i * 15, 50 + i * 30, 300, [60, 120, 200]);
      }
      final found = findFigureRegions(
        bgra: px,
        width: w,
        height: h,
        scale: scale,
        textBoxes: const [Rect.fromLTRB(60, 606, 80, 614), Rect.fromLTRB(60, 680, 560, 692)],
        textChars: const [4, 60],
        prose: const [false, true],
      );
      expect(found, hasLength(1));
      // The year label under the bars belongs to the chart, the sentence
      // below it does not.
      expect(found.single.$2, [0]);
    });
  });

  test('figure bitmaps are wrapped as top-down BMP', () {
    final bmp = bmpFromBgra(Uint8List(2 * 3 * 4), 2, 3);
    expect(String.fromCharCodes(bmp.sublist(0, 2)), 'BM');
    expect(ByteData.view(bmp.buffer).getInt32(22, Endian.little), -3);
    expect(bmp.length, 54 + 24);
  });

  group('paragraph stitching', () {
    DocBlock p(String t) => DocBlock(kind: BlockKind.paragraph, text: t);
    List<String> texts(List<DocBlock> b) => [for (final x in b) x.kind == BlockKind.image ? '[img]' : x.text];

    test('a box inside a hyphenated word moves behind the joined paragraph', () {
      final out = stitchParagraphs([
        DocBlock(kind: BlockKind.pageMarker, page: 1),
        p('Auch wenn die Komponenten heute weniger heiß werden, ist der Untersch-'),
        p('Info: Die Fritzbox 7690 kann Zigbee und DECT.'),
        DocBlock(kind: BlockKind.image, src: 'fig:0:1,2,3,4'),
        p('ied zu 1G immer noch bemerkenswert.'),
        p('Neuer Absatz.'),
      ]);
      expect(texts(out), [
        '',
        'Auch wenn die Komponenten heute weniger heiß werden, ist der Unterschied zu 1G immer noch bemerkenswert.',
        'Info: Die Fritzbox 7690 kann Zigbee und DECT.',
        '[img]',
        'Neuer Absatz.',
      ]);
    });

    test('a column break after a comma joins the next column', () {
      expect(texts(stitchParagraphs([p('Die Box regelt Thermostate,'), p('Steckdosen und Lampen.')])), [
        'Die Box regelt Thermostate, Steckdosen und Lampen.',
      ]);
    });

    test('finished paragraphs, decks and new articles stay apart', () {
      final deck = [
        p('Einfache Smart-Home-Funktionen, die erstaunlich weit tragen'),
        p('Die Fritzbox kann mehr als Internet.'),
        p('Für den Test haben wir Geräte angeschlossen.'),
      ];
      expect(texts(stitchParagraphs(deck)), texts(deck));
      final article = [
        p('Hier endet ein Artikel mitten im'),
        DocBlock(kind: BlockKind.heading, text: 'Neuer Artikel', level: 1),
        p('und hier geht es nicht weiter.'),
        p('Ein ganzer Satz.'),
        p('iOS 18 bringt Neues.'),
      ];
      expect(texts(stitchParagraphs(article)), texts(article));
      final far = [p('Abgebrochen mitten im'), p('Kasten eins.'), p('Kasten zwei.'), p('satz weiter.')];
      expect(texts(stitchParagraphs(far)), texts(far));
    });

    test('compounds broken at their hyphen keep it', () {
      expect(joinLine('die Smart-', 'Home-Zentrale'), 'die Smart-Home-Zentrale');
      expect(joinLine('ist der Untersch-', 'ied'), 'ist der Unterschied');
      expect(joinLine('Ein-', 'und Ausgang'), 'Ein- und Ausgang');
      expect(joinLine('Preis 10 -', 'Euro'), 'Preis 10 - Euro');
    });
  });

  group('italics', () {
    test('italic cuts are told by their flags or their names', () {
      expect(isItalicFont('LyonText-RegularItalic', 0x80006), isTrue);
      expect(isItalicFont('Graphik-MediumItalic', 0x80044), isTrue);
      expect(isItalicFont('LyonText-Regular', 0x80046 & ~0x40), isFalse);
      expect(isItalicFont('ABCDEF+MinionPro-It', 0), isTrue);
      expect(isItalicFont('MyriadPro-SemiboldIt', 0), isTrue);
      expect(isItalicFont('Helvetica-Oblique', 0), isTrue);
      expect(isItalicFont('Arial,Italic', 0), isTrue);
      expect(isItalicFont('Graphik-Semibold', 0x80004), isFalse);
      expect(isItalicFont('Courier', 32), isFalse);
      expect(isItalicFont('Sans-Lit', 0), isFalse);
      expect(isItalicFont('Itim', 0), isFalse);
    });

    test('a slanting text matrix is an italic, a rotation is not', () {
      expect(isSlanted(10, 0, 2, 10), isTrue);
      expect(isSlanted(10, 0, 0, 10), isFalse);
      expect(isSlanted(0, 10, -10, 0), isFalse);
      expect(isSlanted(7.07, 7.07, -7.07, 7.07), isFalse);
    });

    test('an italic answer stays italic across lines and a hyphenated word', () {
      final (text, rects) = _typeset([
        'Die Antwort lautet: Ein Quarz schwingt, weil er',
        'piezoelektrisch ist und sich gleichmä-',
        'ßig verformt.',
      ]);
      final from = text.indexOf('Ein ');
      final styles = Uint8List(text.length)..fillRange(from, text.length, Inline.italic);
      final lines = linesFromChars(text, rects, 800, styles: styles);
      final para = reflowLines(lines, 600, 800, 1).singleWhere((b) => b.kind == BlockKind.paragraph);
      expect(
        para.text,
        'Die Antwort lautet: Ein Quarz schwingt, weil er piezoelektrisch ist und sich gleichmäßig verformt.',
      );
      expect(para.runs, hasLength(1));
      expect(para.text.substring(para.runs.single.start, para.runs.single.end), startsWith('Ein Quarz'));
      expect(para.runs.single.end, para.text.length);
      expect(para.runs.single.flags, Inline.italic);
    });

    test('stitched paragraphs keep their italics in one run', () {
      final out = stitchParagraphs([
        DocBlock(kind: BlockKind.paragraph, text: 'Er schrieb: Die Box regelt', runs: const [InlineRun(12, 26, 2)]),
        DocBlock(kind: BlockKind.paragraph, text: 'die Thermostate.', runs: const [InlineRun(0, 15, 2)]),
      ]);
      expect(out.single.text, 'Er schrieb: Die Box regelt die Thermostate.');
      expect(out.single.runs, hasLength(1));
      expect((out.single.runs.single.start, out.single.runs.single.end), (12, 42));
    });

    test('runs follow the flags', () {
      expect(runsOf(null), isEmpty);
      expect(
        [
          for (final r in runsOf([0, 2, 2, 0, 0, 2])) (r.start, r.end, r.flags),
        ],
        [(1, 3, 2), (5, 6, 2)],
      );
    });
  });
}

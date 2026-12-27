import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:readr/reader/annotate/page_text.dart';
import 'package:readr/reader/document/ocr_pages.dart';
import 'package:readr/reader/document/pdf_reflow.dart';

/// A text layer as the server writes it (docs/SYNC.md): page 1 was scanned,
/// page 2 had text of its own.
final _layer = Uint8List.fromList(
  utf8.encode(
    jsonEncode({
      'v': 1,
      'pages': [
        {
          'page': 1,
          'ocr': true,
          'lines': [
            {
              'b': [0.1, 0.2, 0.4, 0.03],
              'w': [
                {
                  't': 'Die',
                  'b': [0.1, 0.2, 0.06, 0.03],
                  'c': 95,
                },
                {
                  't': 'Ableitung',
                  'b': [0.18, 0.2, 0.2, 0.03],
                  'c': 93,
                },
                {
                  't': 'einer',
                  'b': [0.4, 0.2, 0.1, 0.03],
                  'c': 90,
                },
              ],
            },
            {
              'b': [0.1, 0.25, 0.22, 0.03],
              'w': [
                {
                  't': 'Funktion',
                  'b': [0.1, 0.25, 0.18, 0.03],
                  'c': 91,
                },
                {
                  't': 'f',
                  'b': [0.3, 0.25, 0.02, 0.03],
                  'c': 80,
                },
              ],
            },
          ],
        },
        {'page': 2, 'ocr': false},
      ],
    }),
  ),
);

/// Where [match] is shown on [page], as fractions of the page.
Rect _shown(PdfPageTextRange match, PdfPage page) {
  final r = match.bounds.toRect(page: page);
  return Rect.fromLTRB(r.left / page.width, r.top / page.height, r.right / page.width, r.bottom / page.height);
}

void _near(Rect actual, Rect expected) {
  for (final (a, e) in [
    (actual.left, expected.left),
    (actual.top, expected.top),
    (actual.right, expected.right),
    (actual.bottom, expected.bottom),
  ]) {
    expect(a, moreOrLessEquals(e, epsilon: 0.002), reason: '$actual vs $expected');
  }
}

const _ableitung = Rect.fromLTRB(0.18, 0.2, 0.38, 0.23);

void main() {
  // Needs the native PDFium library, which pdfrx downloads on first use.
  final skip = Platform.environment['READR_PDFIUM'] == null ? 'READR_PDFIUM not set' : false;

  test('the layer keeps every word with its box', () {
    final layer = TextLayer.parse(_layer)!;
    expect(layer.pages.keys, [1]);
    final first = layer.pages[1]!.first;
    expect(first.words, ['Die', 'Ableitung', 'einer']);
    expect(first.text, 'Die Ableitung einer');
    final (x, y, w, h) = first.word(1);
    expect(
      [x, y, w, h],
      [
        for (final v in [0.18, 0.2, 0.2, 0.03]) moreOrLessEquals(v, epsilon: 1e-6),
      ],
    );
  });

  test('search and selection find the OCR text of a scanned page', () async {
    await pdfrxInitialize(tmpPath: Directory.systemTemp.createTempSync('pdfrx').path);
    final doc = await PdfDocument.openFile('test/fixtures/magazine.pdf');
    addTearDown(doc.dispose);
    final layer = TextLayer.parse(_layer)!;

    expect(doc.useTextLayer(layer), isTrue);
    expect(doc.pages[0], isA<OcrTextPage>());
    expect(doc.pages[1], isNot(isA<OcrTextPage>()));
    expect(doc.pages[0].nativePage, isNot(isA<OcrTextPage>()));
    // A second call leaves the pages as they are.
    final before = doc.pages[0];
    expect(doc.useTextLayer(layer), isTrue);
    expect(doc.pages[0], same(before));

    // pdfrx's find bar and selection read the page text this way.
    final page = doc.pages[0];
    final text = await page.loadStructuredText();
    expect(text.fullText, contains('Die Ableitung einer'));
    expect(text.fullText, contains('Funktion f'));
    final matches = await text.allMatches('ableitung').toList();
    expect(matches, hasLength(1));
    _near(_shown(matches.single, page), _ableitung);

    // Marker strokes snap to the same lines.
    final lines = (await PageText.load(page)).lines;
    expect([for (final l in lines) l.glyphs.map((g) => g.ch).join()], ['Die Ableitung einer', 'Funktion f']);
    _near(lines.first.bounds, const Rect.fromLTRB(0.1, 0.2, 0.5, 0.23));

    // The reflow reads the PDF's own text (its italics count those characters)
    // and falls back to the layer itself.
    final reflow = await PdfReflowSource.open(doc, textLayer: layer);
    final own = await reflow.pageLines(1);
    expect(own.map((l) => l.text).join(' '), isNot(contains('Ableitung einer')));
  }, skip: skip);

  test('OCR boxes land where the words are shown on rotated pages', () async {
    await pdfrxInitialize(tmpPath: Directory.systemTemp.createTempSync('pdfrx').path);
    final doc = await PdfDocument.openFile('test/fixtures/magazine.pdf');
    addTearDown(doc.dispose);
    final lines = TextLayer.parse(_layer)!.pages[1]!;
    final base = doc.pages[1];
    for (final rotated in [base.rotatedCW90(), base.rotated180(), base.rotatedCCW90()]) {
      final page = OcrTextPage(rotated, lines);
      final text = await page.loadStructuredText();
      final match = (await text.allMatches('Ableitung').toList()).single;
      _near(_shown(match, page), _ableitung);
    }
  }, skip: skip);
}

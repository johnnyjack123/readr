import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:readr/reader/document/ocr_layout.dart';
import 'package:readr/reader/document/pdf_reflow.dart';

const _charWidth = 0.006;
const _space = 0.004;
const _height = 0.011;

/// A line as tesseract reports it: each run of words starts at its x and
/// sets its words with ordinary spaces.
OcrLine _line(double y, List<(double, String)> runs) {
  final words = <String>[];
  final boxes = <double>[];
  for (final (start, text) in runs) {
    var x = start;
    for (final word in text.split(' ')) {
      words.add(word);
      boxes.addAll([x, y, word.length * _charWidth, _height]);
      x += word.length * _charWidth + _space;
    }
  }
  final left = boxes[0];
  final right = boxes[boxes.length - 4] + boxes[boxes.length - 2];
  return OcrLine(words, Float32List.fromList([left, y, right - left, _height, ...boxes]));
}

List<String> _texts(List<OcrLine> lines) => [for (final l in lines) l.text];

void main() {
  test('ordinary lines stay whole and in order', () {
    final lines = [
      _line(0.20, [(0.1, 'Ein ganz gewöhnlicher Absatz mit')]),
      _line(0.22, [(0.1, 'mehreren Zeilen, die einfach')]),
      _line(0.24, [(0.1, 'untereinander stehen.')]),
    ];
    expect(_texts(ocrReadingOrder(lines)), [
      'Ein ganz gewöhnlicher Absatz mit',
      'mehreren Zeilen, die einfach',
      'untereinander stehen.',
    ]);
  });

  test('a wide gap splits a line, a word space does not', () {
    final merged = _line(0.15, [(0.083, 'Siehe Seite 2,'), (0.258, 'Bei einer Fahrt')]);
    final pieces = splitAtGutters(merged);
    expect(_texts(pieces), ['Siehe Seite 2,', 'Bei einer Fahrt']);
    expect(pieces.last.x, moreOrLessEquals(0.258, epsilon: 1e-6));
    final (x, _, _, _) = pieces.last.word(1);
    expect(pieces.last.words[1], 'einer');
    expect(x, moreOrLessEquals(0.258 + 3 * _charWidth + _space, epsilon: 1e-6));
    expect(splitAtGutters(_line(0.2, [(0.1, 'nur ein Satz')])), hasLength(1));
  });

  test('a margin note read into the body lines is kept apart from them', () {
    // The layout that broke selection: a note in the margin shares its lines
    // with the body text next to it.
    final lines = [
      _line(0.051, [(0.084, 'Kapitel')]),
      _line(0.118, [(0.257, '1. Rennen')]),
      _line(0.147, [(0.083, 'Siehe Seite 2,'), (0.258, 'Bei einer Fahrt wurde das Ge-')]),
      _line(0.161, [(0.083, 'Seite 16 und'), (0.257, 'schwindigkeit gemessen.')]),
      _line(0.174, [(0.083, 'Seite 27.')]),
      _line(0.300, [(0.257, 'Ein neuer Absatz im Text.')]),
      _line(0.942, [(0.083, '10 | Grundlagen der Analysis und Geometrie')]),
    ];
    expect(_texts(ocrReadingOrder(lines)), [
      'Kapitel',
      'Siehe Seite 2,',
      'Seite 16 und',
      'Seite 27.',
      '1. Rennen',
      'Bei einer Fahrt wurde das Ge-',
      'schwindigkeit gemessen.',
      'Ein neuer Absatz im Text.',
      '10 | Grundlagen der Analysis und Geometrie',
    ]);
  });

  test('columns under a headline read column by column', () {
    final lines = [
      _line(0.10, [(0.1, 'Eine Überschrift über beide Spalten hinweg')]),
      _line(0.20, [(0.1, 'links eins'), (0.3, 'rechts eins')]),
      _line(0.22, [(0.1, 'links zwei'), (0.3, 'rechts zwei')]),
      _line(0.24, [(0.1, 'links drei'), (0.3, 'rechts drei')]),
    ];
    expect(_texts(ocrReadingOrder(lines)), [
      'Eine Überschrift über beide Spalten hinweg',
      'links eins',
      'links zwei',
      'links drei',
      'rechts eins',
      'rechts zwei',
      'rechts drei',
    ]);
  });

  test('a line across both columns ends the columns above it', () {
    final lines = [
      _line(0.20, [(0.1, 'oben links'), (0.3, 'oben rechts')]),
      _line(0.22, [(0.1, 'oben links'), (0.3, 'oben rechts')]),
      _line(0.30, [(0.1, 'Bildunterschrift über die ganze Breite der Seite')]),
      _line(0.40, [(0.1, 'unten links'), (0.3, 'unten rechts')]),
      _line(0.42, [(0.1, 'unten links'), (0.3, 'unten rechts')]),
    ];
    expect(_texts(ocrReadingOrder(lines)), [
      'oben links',
      'oben links',
      'oben rechts',
      'oben rechts',
      'Bildunterschrift über die ganze Breite der Seite',
      'unten links',
      'unten links',
      'unten rechts',
      'unten rechts',
    ]);
  });

  test('parsing a layer puts its lines in reading order', () {
    Map<String, Object> json(OcrLine l) => {
      'b': [l.x, l.y, l.w, l.h],
      'w': [
        for (var i = 0; i < l.words.length; i++)
          {
            't': l.words[i],
            'b': [l.word(i).$1, l.word(i).$2, l.word(i).$3, l.word(i).$4],
            'c': 90,
          },
      ],
    };
    final bytes = utf8.encode(
      jsonEncode({
        'v': 1,
        'pages': [
          {
            'page': 3,
            'ocr': true,
            'lines': [
              json(_line(0.147, [(0.083, 'Rand eins'), (0.258, 'Text eins')])),
              json(_line(0.161, [(0.083, 'Rand zwei'), (0.258, 'Text zwei')])),
            ],
          },
        ],
      }),
    );
    final layer = TextLayer.parse(Uint8List.fromList(bytes))!;
    expect(_texts(layer.pages[3]!), ['Rand eins', 'Rand zwei', 'Text eins', 'Text zwei']);
  });
}

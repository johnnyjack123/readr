import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:readr/reader/document/ocr_pages.dart';
import 'package:readr/reader/document/pdf_copy_text.dart';
import 'package:readr/reader/document/pdf_reflow.dart';

/// A line of 10 pt type with its baseline at [base] (top-down page
/// coordinates), from [x] to its natural width or, justified, to [right].
class _Ln {
  const _Ln(this.base, this.text, {this.x = 50, this.right});

  final double base;
  final String text;
  final double x;
  final double? right;
}

/// [lines] as pdfrx reports page text: a line feed after each line, and
/// every glyph box as high as its line's letters reach (PDFium's boxes are
/// tight, so a line without descenders has a lower box).
PdfPageText _page(List<_Ln> lines, {int pageNumber = 1}) {
  const height = 800.0;
  final text = StringBuffer();
  final rects = <PdfRect>[];
  for (final line in lines) {
    final top = line.base - (RegExp(r'[A-Z0-9bdfhklt]').hasMatch(line.text) ? 7.2 : 5);
    final bottom = line.base + (RegExp('[gjpqy]').hasMatch(line.text) ? 2.1 : 0);
    final width = (line.right ?? line.x + line.text.length * 5) - line.x;
    final advance = width / line.text.length;
    for (var i = 0; i < line.text.length; i++) {
      text.write(line.text[i]);
      rects.add(PdfRect(line.x + i * advance, height - top, line.x + (i + 1) * advance, height - bottom));
    }
    text.write('\n');
    final end = line.x + width;
    rects.add(PdfRect(end, height - top, end, height - bottom));
  }
  return PdfPageText(pageNumber: pageNumber, fullText: text.toString(), charRects: rects, fragments: const []);
}

String _copy(List<_Ln> lines) {
  final text = _page(lines);
  return flowingText([PdfPageTextRange(pageText: text, start: 0, end: text.fullText.length)]);
}

/// A justified line of a column from x 50 to 350.
_Ln _full(double base, String text, {double indent = 0}) => _Ln(base, text, x: 50 + indent, right: 350);

/// An OCR line at [y] (fractions of the page), one word after the other.
OcrLine _ocr(double y, String text) {
  const cw = 0.012;
  const h = 0.015;
  final words = text.split(' ');
  final boxes = <double>[0.1, y, text.length * cw, h];
  var x = 0.1;
  for (final w in words) {
    boxes.addAll([x, y, w.length * cw, h]);
    x += (w.length + 1) * cw;
  }
  return OcrLine(words, Float32List.fromList(boxes));
}

void main() {
  test('wrapped lines join into one, hyphenation undone', () {
    expect(
      _copy([
        _full(100, 'Die Strecke ist lang und hat viele Kurven, die man erst ken-'),
        _full(112, 'nenlernen muss. Wer sie oft fährt, kennt jede Stelle.'),
        const _Ln(124, 'Das braucht Zeit.'),
      ]),
      'Die Strecke ist lang und hat viele Kurven, die man erst kennenlernen muss. '
      'Wer sie oft fährt, kennt jede Stelle. Das braucht Zeit.',
    );
  });

  test('an indented first line starts a paragraph', () {
    expect(
      _copy([
        _full(100, 'Am Ende der Saison schließt die Strecke für den Verkehr'),
        _full(112, 'und alle Teams packen ihre Wagen wieder ein.'),
        _full(124, 'Im Frühjahr öffnet sie wieder, sobald kein Schnee', indent: 15),
        const _Ln(136, 'mehr liegt.'),
      ]),
      'Am Ende der Saison schließt die Strecke für den Verkehr und alle Teams packen ihre Wagen wieder ein.\n'
      'Im Frühjahr öffnet sie wieder, sobald kein Schnee mehr liegt.',
    );
  });

  test('more space above a line starts a paragraph', () {
    expect(
      _copy([
        const _Ln(76, 'Überschrift'),
        _full(100, 'Die erste Zeile eines Absatzes läuft bis zum Rand und'),
        _full(112, 'endet mit einem Punkt genau am Rand der Spalte hier.'),
        _full(134, 'Nach dem Abstand beginnt ein neuer Absatz, der wieder'),
        const _Ln(146, 'kurz endet'),
      ]),
      'Überschrift\n'
      'Die erste Zeile eines Absatzes läuft bis zum Rand und endet mit einem Punkt genau am Rand der Spalte hier.\n'
      'Nach dem Abstand beginnt ein neuer Absatz, der wieder kurz endet',
    );
  });

  test('a short line that ends a sentence ends its paragraph', () {
    expect(
      _copy([
        _full(100, 'Ein Satz läuft über die ganze Zeile und bricht dann'),
        const _Ln(112, 'hier ab.'),
        _full(124, 'Der nächste Absatz beginnt ohne Einzug am linken Rand'),
        const _Ln(136, 'der Spalte'),
      ]),
      'Ein Satz läuft über die ganze Zeile und bricht dann hier ab.\n'
      'Der nächste Absatz beginnt ohne Einzug am linken Rand der Spalte',
    );
  });

  test('text moving on to another column or block keeps its break', () {
    // A margin note beside the body text: the reading order gives the note
    // first, then goes back up to the body.
    expect(
      _copy([
        const _Ln(100, 'Siehe auch'),
        const _Ln(112, 'Seite 16'),
        _full(100, 'Der Text neben der Randnotiz läuft über mehrere', indent: 60),
        const _Ln(112, 'Zeilen weiter.', x: 110),
      ]),
      'Siehe auch Seite 16\nDer Text neben der Randnotiz läuft über mehrere Zeilen weiter.',
    );
  });

  test('list items stay one line each, with their hanging indent', () {
    expect(
      _copy([
        const _Ln(100, 'Mitnehmen:'),
        const _Ln(112, '• einen Helm, der passt und nicht zu schwer'),
        const _Ln(124, 'ist,', x: 60),
        const _Ln(136, '• Handschuhe.'),
      ]),
      'Mitnehmen:\n• einen Helm, der passt und nicht zu schwer ist,\n• Handschuhe.',
    );
  });

  test('only the selected text is copied, each page on its own line', () {
    final first = _page([
      _full(100, 'Die Strecke ist lang und hat viele Kurven, die man erst ken-'),
      const _Ln(112, 'nenlernen muss. Danach geht es'),
    ]);
    final second = _page([const _Ln(100, 'weiter.')], pageNumber: 2);
    final from = first.fullText.indexOf('Kurven');
    expect(
      flowingText([
        PdfPageTextRange(pageText: first, start: from, end: first.fullText.indexOf(' Danach')),
        PdfPageTextRange(pageText: second, start: 0, end: second.fullText.length),
      ]),
      'Kurven, die man erst kennenlernen muss.\nweiter.',
    );
  });

  group('PDFium', () {
    // Needs the native PDFium library, which pdfrx downloads on first use.
    final skip = Platform.environment['READR_PDFIUM'] == null ? 'READR_PDFIUM not set' : false;
    // Opened per test: group hooks would run even when every test is skipped.
    Future<PdfDocument> magazine() async {
      await pdfrxInitialize(tmpPath: Directory.systemTemp.createTempSync('pdfrx').path);
      final doc = await PdfDocument.openFile('test/fixtures/magazine.pdf');
      addTearDown(doc.dispose);
      return doc;
    }

    Future<List<String>> copyAll(PdfPage page) async {
      final text = await page.loadStructuredText();
      final all = PdfPageTextRange(pageText: text, start: 0, end: text.fullText.length);
      return flowingText([all], pageOf: (_) => page).split('\n');
    }

    test('a magazine page copies as paragraphs', () async {
      final doc = await magazine();
      // PDFium runs a line that ends in a hyphen on into the next one.
      expect(
        await copyAll(doc.pages[0]),
        contains(
          'Die Fritzbox kann mehr als Internet: Seit einigen Versionen steuert sie auch Steckdosen, '
          'Thermostate und Lampen. Wir wollten wissen, wie gut das im Alltag funktioniert und ob man '
          'dafür noch eine eigene Zentrale braucht.',
        ),
      );
      // A title stays whole and apart from the smaller line under it.
      expect(
        await copyAll(doc.pages[2]),
        containsAllInOrder(['Zeitkristall vs. Schwingungsquarz', startsWith('Zeitkristalle: Materie')]),
      );
    }, skip: skip);

    test('OCR text of a rotated page joins like upright text', () async {
      final doc = await magazine();
      final lines = [_ocr(0.2, 'Die Ableitung einer Funktion gibt an, wie'), _ocr(0.22, 'stark sie steigt.')];
      for (final page in [doc.pages[1], doc.pages[1].rotatedCW90()]) {
        expect(await copyAll(OcrTextPage(page, lines)), [
          'Die Ableitung einer Funktion gibt an, wie stark sie steigt.',
        ]);
      }
    }, skip: skip);
  });
}

import 'dart:io';
import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:readr/reader/document/doc_model.dart';
import 'package:readr/reader/document/pdf_reflow.dart';

/// Runs against a real two-column PDF when READR_TEST_PDF points to one
/// (the seed script in the handoff notes generates it); skipped otherwise.
void main() {
  final path = Platform.environment['READR_TEST_PDF'];

  test('two-column PDF is detected and reflowed cleanly', () async {
    await pdfrxInitialize(tmpPath: Directory.systemTemp.createTempSync('pdfrx').path);
    final doc = await PdfDocument.openFile(path!);
    final a = await analysePdf(doc);
    expect(a.hasText, isTrue);
    expect(a.multiColumn, isTrue);

    final source = await PdfReflowSource.open(doc);
    final blocks = (await source.section(0)).blocks;
    final text = blocks.where((b) => b.kind == BlockKind.paragraph).map((b) => b.text).join('\n');
    expect(blocks.firstWhere((b) => b.kind == BlockKind.heading).text, 'Lesen ohne Zoomen');
    // Running header and page number are dropped.
    expect(text, isNot(contains('Testmagazin')));
    // No word split by tight glyph boxes, hyphenation at line ends joined.
    expect(text, isNot(contains('ken nt')));
    expect(text, contains('herauslöst'));
    // Paragraphs span many lines instead of one block per line.
    final paragraphs = blocks.where((b) => b.kind == BlockKind.paragraph).toList();
    expect(paragraphs.length, lessThan(15));
    await doc.dispose();
  }, skip: path == null ? 'READR_TEST_PDF not set' : false);

  // Needs the native PDFium library, which pdfrx downloads on first use.
  test(
    'magazine page keeps its pictures and joins its text',
    () async {
      await pdfrxInitialize(tmpPath: Directory.systemTemp.createTempSync('pdfrx').path);
      final doc = await PdfDocument.openFile('test/fixtures/magazine.pdf');
      final source = await PdfReflowSource.open(doc);
      final blocks = (await source.section(0)).blocks;
      final text = blocks.where((b) => b.isText).map((b) => b.text).join('\n');
      final images = blocks.where((b) => b.kind == BlockKind.image).toList();

      // The chart across both columns (with its labels) and the photo.
      expect(images, hasLength(2));
      expect(text, isNot(contains('2025')));
      expect(text, isNot(contains('Watt\n')));
      // The chart comes after the upper text and before its caption.
      final chart = blocks.indexOf(images.first);
      expect(blocks.indexWhere((b) => b.text.contains('Automatisierungen mit')), lessThan(chart));
      expect(blocks[chart + 1].text, startsWith('Bild:'));
      // Punctuation with odd glyph boxes no longer splits lines.
      expect(text, contains('nur SFP+, DAC und Fiber'));
      // The info box no longer cuts "Unterschied" in two.
      expect(text, contains('ist der Unterschied zu 1G'));
      expect(text, contains('„Smart Home“'));
      expect(text, contains('der c’t 15/2026'));
      // The tinted info box is text, not a picture.
      expect(text, contains('Matter wird bereits unterstützt'));

      final bytes = await source.resource(images.last.src!);
      expect(String.fromCharCodes(bytes!.sublist(0, 2)), 'BM');
      expect(source.imageSize(images.last.src!), isNotNull);
      await doc.dispose();
    },
    skip: Platform.environment['READR_PDFIUM'] == null ? 'READR_PDFIUM not set' : false,
  );

  test(
    'a picture never takes a slice of the text beside it',
    () async {
      await pdfrxInitialize(tmpPath: Directory.systemTemp.createTempSync('pdfrx').path);
      final doc = await PdfDocument.openFile('test/fixtures/magazine.pdf');
      final source = await PdfReflowSource.open(doc);
      for (final page in doc.pages) {
        final placed = await source.withFigures(page, await source.pageLines(page.pageNumber));
        final lines = [
          for (final l in placed) ...(l.boxed ?? [l]),
        ];
        for (final f in lines.where((l) => l.figure != null)) {
          final crop = Rect.fromLTRB(f.l, f.t, f.r, f.b);
          for (final t in lines.where((l) => l.figure == null)) {
            final cut = crop.intersect(Rect.fromLTRB(t.l, t.t, t.r, t.b));
            expect(
              cut.width > 0.5 && cut.height > 0.5,
              isFalse,
              reason: 'page ${page.pageNumber}: "${t.text}" is partly inside the picture $crop',
            );
          }
        }
      }
      final text = (await source.section(1)).blocks.where((b) => b.isText).map((b) => b.text).join('\n');
      expect(text, contains('Zeitkind'));
      expect(text, contains('Mehr zur Fritzbox im Heft'));
      expect(text, contains('Ausgewählte Zuschriften'));
      expect(text, contains('der oft gespart wird'));
      await doc.dispose();
    },
    skip: Platform.environment['READR_PDFIUM'] == null ? 'READR_PDFIUM not set' : false,
  );

  test(
    'a tinted box is set apart and the letter it interrupts reads on',
    () async {
      await pdfrxInitialize(tmpPath: Directory.systemTemp.createTempSync('pdfrx').path);
      final doc = await PdfDocument.openFile('test/fixtures/magazine.pdf');
      final source = await PdfReflowSource.open(doc);
      final blocks = (await source.section(2)).blocks;
      int at(String start) => blocks.indexWhere((b) => b.text.startsWith(start));

      // A title over two lines, the first ending in "vs.", is one heading.
      expect(blocks[at('Zeitkristall vs.')].text, 'Zeitkristall vs. Schwingungsquarz');
      expect(blocks[at('Zeitkristall vs.')].kind, BlockKind.heading);
      // The letter goes on after the box, though the next column starts
      // with a capital.
      final letter = blocks[at('Wie muss ich')];
      expect(letter.text, contains('(beziehungsweise die Kombination einer Quarzkristallscheibe'));
      expect(letter.boxed, isFalse);
      // The whole box follows, as text: its rules are no picture.
      final box = [
        for (var i = 0; i < blocks.length; i++)
          if (blocks[i].boxed) i,
      ];
      expect(box.first, at('Wie muss ich') + 1);
      expect(box.last - box.first + 1, box.length, reason: 'the box stays in one piece');
      expect(blocks[box.first].text, 'Wir freuen uns über Post');
      for (final label in ['redaktion@ct.de', 'c’t Forum', 'ct_magazin', '@ct_Magazin', 'c’t magazin']) {
        expect(blocks[at(label)].kind, BlockKind.listItem, reason: label);
        expect(blocks[at(label)].boxed, isTrue, reason: label);
      }
      expect(blocks.where((b) => b.kind == BlockKind.image), isEmpty);
      expect(blocks[box.last + 1].text, 'Psychatroniker');
      // Page numbers in a deck stay whole.
      expect(blocks.map((b) => b.text).join('\n'), contains('c’t 14/2026, S. 112'));
      await doc.dispose();
    },
    skip: Platform.environment['READR_PDFIUM'] == null ? 'READR_PDFIUM not set' : false,
  );

  test(
    'a list of contact labels is not set as headings',
    () async {
      await pdfrxInitialize(tmpPath: Directory.systemTemp.createTempSync('pdfrx').path);
      final doc = await PdfDocument.openFile('test/fixtures/magazine.pdf');
      final source = await PdfReflowSource.open(doc);
      final blocks = (await source.section(1)).blocks;
      DocBlock block(String text) => blocks.firstWhere((b) => b.text == text);
      expect(block('Leserforum').kind, BlockKind.heading);
      for (final label in ['redaktion@ct.de', 'c’t Magazin', 'ct_magazin', '@ct_Magazin']) {
        expect(block(label).kind, BlockKind.listItem, reason: label);
      }
      // A deck under a title stays a heading.
      final first = (await source.section(0)).blocks;
      expect(first.firstWhere((b) => b.text.startsWith('Einfache Smart-Home')).kind, BlockKind.heading);
      await doc.dispose();
    },
    skip: Platform.environment['READR_PDFIUM'] == null ? 'READR_PDFIUM not set' : false,
  );
}

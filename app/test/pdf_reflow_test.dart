import 'dart:io';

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
}

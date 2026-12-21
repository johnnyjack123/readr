import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:readr/reader/document/doc_model.dart';
import 'package:readr/reader/engine/layout.dart';
import 'package:readr/reader/engine/reader_style.dart';

void main() {
  final style = ReaderStyle(
    fontFamily: 'Literata',
    headingFamily: 'Literata',
    fontSize: 18,
    lineHeight: 1.5,
    justify: false,
    paper: const Color(0xFFFFFFFF),
    ink: const Color(0xFF000000),
    inkMuted: const Color(0xFF666666),
    accent: const Color(0xFF0000FF),
    selection: const Color(0x330000FF),
    highlighters: const [Color(0xFFFFF59D)],
    margin: 1,
  );

  test('scroll mode measures every block of a section', () {
    final section = DocSection(
      index: 0,
      blocks: [
        DocBlock(kind: BlockKind.pageMarker, page: 1),
        DocBlock(kind: BlockKind.heading, text: 'Fritzbox im Praxistest', level: 1),
        DocBlock(kind: BlockKind.paragraph, text: 'Die Fritzbox kann mehr als Internet. ' * 30),
        DocBlock(kind: BlockKind.image, src: 'fig:0:1,2,3,4'),
      ],
    );
    final heights = Paginator(style, const Size(400, 700), const {}).measure(section);
    expect(heights, hasLength(4));
    expect(heights.every((h) => h > 0), isTrue);
    // A long paragraph wraps to many lines.
    expect(heights[2], greaterThan(heights[1] * 3));
  });
}

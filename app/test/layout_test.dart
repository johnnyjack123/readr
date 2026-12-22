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

  test('a section can start below the end of the one before', () {
    final section = DocSection(
      index: 1,
      blocks: [
        DocBlock(kind: BlockKind.pageMarker, page: 2),
        DocBlock(kind: BlockKind.paragraph, text: 'Weiter auf der nächsten Seite. ' * 12),
      ],
    );
    final paginator = Paginator(style, const Size(400, 700), const {});
    final fresh = paginator.paginate(section);
    final runOn = paginator.paginate(section, startY: 300);
    expect(fresh.first.items.first.top, 0);
    // Below the given end, with the usual gap before a page marker.
    expect(runOn.first.items.first.top, greaterThan(300));
    expect(runOn.first.bottom, greaterThan(runOn.first.items.first.top));
    // Text that no longer fits moves to the next page, which starts at the top.
    final long = DocSection(
      index: 1,
      blocks: [DocBlock(kind: BlockKind.paragraph, text: 'Ein langer Absatz. ' * 120)],
    );
    final pages = paginator.paginate(long, startY: 600);
    expect(pages.length, greaterThan(1));
    expect(pages[1].items.first.top, 0);
  });

  test('a picture shrinks into the room left instead of leaving it empty', () {
    final section = DocSection(
      index: 0,
      blocks: [
        DocBlock(kind: BlockKind.paragraph, text: 'Text vor dem Bild. ' * 12),
        DocBlock(kind: BlockKind.image, src: 'chart'),
      ],
    );
    // A picture a quarter taller than the room the text leaves.
    final textH = Paginator(style, const Size(400, 700), const {}).measure(section).first;
    final room = 700 - textH - style.spacingBefore(section.blocks[1], section.blocks[0]);
    final paginator = Paginator(style, const Size(400, 700), {'chart': Size(400, room * 1.25)});
    final pages = paginator.paginate(section);
    final full = paginator.imageDisplaySize(section.blocks[1]);
    final picture = pages.first.items.where((i) => i.imageSize != null).firstOrNull;
    // It is on the first page, a little smaller than it would be on its own.
    expect(pages, hasLength(1));
    expect(picture, isNotNull);
    expect(picture!.imageSize!.height, lessThan(full.height));
    expect(picture.imageSize!.height, greaterThanOrEqualTo(full.height * 0.6));
    expect(picture.top + picture.height, lessThanOrEqualTo(700.5));
  });
}

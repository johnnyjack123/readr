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

  test('a chapter starts lower, but only on its first page', () {
    final paginator = Paginator(style, const Size(400, 700), const {});
    final section = DocSection(
      index: 0,
      blocks: [
        DocBlock(kind: BlockKind.heading, text: 'Low Tide', level: 1),
        DocBlock(kind: BlockKind.paragraph, text: 'The library woke with the water. ' * 120),
      ],
    );
    final plain = paginator.paginate(section);
    final dropped = paginator.paginate(section, drop: 48);
    // The title sits the drop lower, with the same gap to its text as before.
    expect(dropped.first.items.first.top, plain.first.items.first.top + 48);
    expect(
      dropped.first.items[1].top - dropped.first.items.first.top,
      moreOrLessEquals(plain.first.items[1].top - plain.first.items.first.top),
    );
    expect(dropped[1].items.first.top, 0);
    // Running on below the section before, there is nothing to drop.
    expect(paginator.paginate(section, startY: 300, drop: 48).first.items.first.top, greaterThan(300));
    expect(
      paginator.paginate(section, startY: 300, drop: 48).first.items.first.top,
      paginator.paginate(section, startY: 300).first.items.first.top,
    );
  });

  test('a title stays with its deck and the text after them', () {
    final paginator = Paginator(style, const Size(400, 700), const {});
    final lead = DocBlock(kind: BlockKind.paragraph, text: 'Text davor. ' * 10);
    final title = DocBlock(kind: BlockKind.heading, text: 'Titel', level: 1);
    final deck = DocBlock(kind: BlockKind.heading, text: 'Eine Unterzeile, die den Titel erklärt', level: 3);
    final body = DocBlock(kind: BlockKind.paragraph, text: 'Der Text beginnt hier. ' * 20);
    // Fill the page so the title and two lines would fit below the lead text,
    // but not the deck as well.
    final leadH = paginator.measure(DocSection(index: 0, blocks: [lead])).first;
    final heights = paginator.measure(DocSection(index: 0, blocks: [title, deck]));
    final line = style.fontSize * style.lineHeight;
    final gaps = style.spacingBefore(lead, lead) + style.spacingBefore(title, lead);
    final startY = 700 - gaps - leadH - heights[0] - 2 * line - 1;
    final pages = paginator.paginate(DocSection(index: 0, blocks: [lead, title, deck, body]), startY: startY);
    // The title moved on with the deck instead of ending the page alone.
    expect(pages.first.items.map((i) => i.block), [0]);
    expect(pages[1].items.map((i) => i.block).take(2), [1, 2]);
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

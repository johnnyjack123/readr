import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:readr/app/providers.dart';
import 'package:readr/core/design/theme_spec.dart';
import 'package:readr/core/design/themes/paper.dart';
import 'package:readr/core/widgets/widgets.dart';
import 'package:readr/data/models/models.dart';
import 'package:readr/data/sync/record_store.dart';
import 'package:readr/features/library/library_tile_parts.dart';
import 'package:readr/l10n/l10n.dart';

Collection _collection(String id, String name, {String? emoji}) =>
    Collection(SyncRecord(type: RecordTypes.collection, id: id, fields: {'name': name, 'emoji': ?emoji}));

LibraryItem _item({required String title, String? author}) => LibraryItem(
  book: Book(
    SyncRecord(
      type: RecordTypes.book,
      id: 'b1',
      fields: {'title': title, 'author': ?author, 'format': 'pdf', 'fileSize': 12400000},
    ),
  ),
  mine: null,
  others: const [],
  readingSeconds: 0,
  isLocal: true,
);

Future<void> _pump(WidgetTester tester, Widget child, {double textScale = 1}) => tester.pumpWidget(
  MaterialApp(
    theme: buildThemeData(paperTheme),
    localizationsDelegates: L10n.delegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('de'),
    home: MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
      child: Scaffold(
        body: Align(alignment: Alignment.topLeft, child: child),
      ),
    ),
  ),
);

void main() {
  testWidgets('a tile shows two collections and counts the rest', (tester) async {
    final cols = [
      _collection('a', 'Mathe', emoji: '📐'),
      _collection('b', 'Abitur'),
      _collection('c', 'Schule'),
      _collection('d', 'Physik'),
    ];
    await _pump(tester, SizedBox(width: 160, child: CollectionBadges(collections: cols, onCover: true)));
    expect(find.text('📐 Mathe'), findsOneWidget);
    expect(find.text('Abitur'), findsOneWidget);
    expect(find.text('Schule'), findsNothing);
    expect(find.text('+2'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await _pump(tester, SizedBox(width: 160, child: CollectionBadges(collections: cols.take(1).toList())));
    expect(find.text('📐 Mathe'), findsOneWidget);
    expect(find.textContaining('+'), findsNothing);

    await _pump(tester, const SizedBox(width: 160, child: CollectionBadges(collections: [])));
    expect(find.byType(Text), findsNothing);
  });

  testWidgets('long collection names shrink instead of overflowing', (tester) async {
    final cols = [
      _collection('a', 'Eine sehr lange Sammlung mit vielen Wörtern'),
      _collection('b', 'Noch eine ziemlich lange Sammlung'),
      _collection('c', 'Dritte'),
    ];
    await _pump(tester, SizedBox(width: 100, child: CollectionBadges(collections: cols, onCover: true)));
    expect(tester.takeException(), isNull);
    expect(find.text('+1'), findsOneWidget);
  });

  testWidgets('the info under a cover fits the height the grid gives it', (tester) async {
    final item = _item(
      title: 'Ableitungen und Integrale für die Oberstufe mit ausführlichen Lösungen',
      author: 'Eine Autorin mit einem langen Namen',
    );
    for (final scale in [1.0, 1.4]) {
      for (final menu in [false, true]) {
        for (final width in [96.0, 125.0, 168.0]) {
          late double extent;
          await _pump(
            tester,
            Builder(
              builder: (context) {
                extent = BookTileInfo.extent(context, menu: menu);
                return SizedBox(
                  width: width,
                  height: extent,
                  child: BookTileInfo(item: item, onMenu: menu ? () {} : null),
                );
              },
            ),
            textScale: scale,
          );
          expect(tester.takeException(), isNull, reason: 'width $width, scale $scale, menu $menu');
          expect(find.byType(IconBtn), menu ? findsOneWidget : findsNothing);
          final info = tester.getSize(find.byType(Column).first);
          expect(info.height, lessThanOrEqualTo(extent), reason: 'width $width, scale $scale, menu $menu');
        }
      }
    }
  });

  testWidgets('the menu button and a right click open the book menu', (tester) async {
    var menus = 0;
    await _pump(
      tester,
      SizedBox(
        width: 160,
        child: Pressable(
          onTap: () {},
          onSecondaryTap: () => menus++,
          child: BookTileInfo(
            item: _item(title: 'Titel'),
            onMenu: () => menus++,
          ),
        ),
      ),
    );
    await tester.tap(find.byType(IconBtn));
    await tester.pumpAndSettle();
    expect(menus, 1);
    await tester.tap(find.text('Titel'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    expect(menus, 2);
  });
}

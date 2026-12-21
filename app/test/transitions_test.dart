import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:readr/app/transitions.dart';
import 'package:readr/core/design/themes/paper.dart';

void main() {
  for (final motion in PageMotion.values) {
    testWidgets('${motion.name} page pushes and pops over a material page', (tester) async {
      final tokens = paperTheme.tokens;
      var pages = <Page<void>>[const MaterialPage(child: Text('below'))];
      late StateSetter setPages;
      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) {
              setPages = setState;
              return Navigator(pages: pages, onDidRemovePage: (page) => setState(() => pages = pages.sublist(0, 1)));
            },
          ),
        ),
      );

      final card = tester.element(find.text('below'));
      ReaderLaunch.from(card, radius: 12);
      setPages(() => pages = [...pages, ReadrPage<void>(child: const Text('above'), motion: motion, tokens: tokens)]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      // Halfway, both pages are on screen.
      expect(find.text('below'), findsOneWidget);
      expect(find.text('above'), findsOneWidget);
      // The page below follows the new page's lead.
      if (motion == PageMotion.push) expect(tester.getTopLeft(find.text('below')).dx, lessThan(-20));
      await tester.pumpAndSettle();
      expect(find.text('above'), findsOneWidget);

      setPages(() => pages = pages.sublist(0, 1));
      await tester.pumpAndSettle();
      expect(find.text('above'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}

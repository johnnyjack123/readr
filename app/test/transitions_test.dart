import 'package:material_ui/material_ui.dart';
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

  group('back swipe', () {
    Future<StateSetter> open(
      WidgetTester tester,
      List<Page<void>> Function() pages,
      void Function(List<Page<void>>) set,
    ) async {
      late StateSetter setPages;
      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) {
              setPages = setState;
              return Navigator(pages: pages(), onDidRemovePage: (page) => setState(() => set(pages().sublist(0, 1))));
            },
          ),
        ),
      );
      return setPages;
    }

    for (final (name, child) in [
      ('a page swiped right goes back', const SizedBox.expand(child: Text('above'))),
      (
        'a guarded page stays',
        SizedBox.expand(
          child: SwipeBackGuard(allow: () => false, child: const Text('above')),
        ),
      ),
    ]) {
      testWidgets(name, (tester) async {
        var pages = <Page<void>>[const MaterialPage(child: Text('below'))];
        final setPages = await open(tester, () => pages, (p) => pages = p);
        setPages(
          () => pages = [...pages, ReadrPage<void>(child: child, motion: PageMotion.push, tokens: paperTheme.tokens)],
        );
        await tester.pumpAndSettle();

        final width = tester.view.physicalSize.width / tester.view.devicePixelRatio;
        final drag = await tester.startGesture(Offset(width * 0.3, 300));
        for (var i = 0; i < 10; i++) {
          await drag.moveBy(Offset(width * 0.06, 0));
          await tester.pump(const Duration(milliseconds: 16));
        }
        final guarded = child.child is SwipeBackGuard;
        // The page follows the finger while it is down.
        if (!guarded) expect(tester.getTopLeft(find.text('above')).dx, greaterThan(width * 0.4));
        await drag.up();
        await tester.pumpAndSettle();
        expect(find.text('above'), guarded ? findsOneWidget : findsNothing);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('scrolling down is no swipe', (tester) async {
      var pages = <Page<void>>[const MaterialPage(child: Text('below'))];
      final setPages = await open(tester, () => pages, (p) => pages = p);
      setPages(
        () => pages = [
          ...pages,
          ReadrPage<void>(
            child: ListView(children: [for (var i = 0; i < 60; i++) Text('line $i')]),
            motion: PageMotion.push,
            tokens: paperTheme.tokens,
          ),
        ],
      );
      await tester.pumpAndSettle();
      // Mostly down, a little to the right.
      await tester.drag(find.text('line 5'), const Offset(30, -300));
      await tester.pumpAndSettle();
      expect(find.text('line 0'), findsNothing);
      expect(find.byType(ListView), findsOneWidget);
    });
  });
}

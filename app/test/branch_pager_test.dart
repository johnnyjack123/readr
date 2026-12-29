import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:readr/core/design/theme_spec.dart';
import 'package:readr/core/design/themes/paper.dart';
import 'package:readr/features/shell/branch_pager.dart';

const _width = 400.0;

/// Four tabs in a [BranchPager] on a phone-sized screen, with a bar that
/// shows which tab is current and switches tabs like the app's bottom bar.
Future<void> _open(WidgetTester tester) async {
  tester.view
    ..physicalSize = const Size(_width, 800)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final router = GoRouter(
    routes: [
      StatefulShellRoute(
        builder: (context, state, shell) => Scaffold(
          body: shell,
          bottomNavigationBar: Row(
            children: [
              for (var i = 0; i < 4; i++)
                Expanded(
                  child: TextButton(
                    key: ValueKey('tab $i'),
                    onPressed: () => shell.goBranch(i),
                    child: Text(i == shell.currentIndex ? 'bar $i' : '$i'),
                  ),
                ),
            ],
          ),
        ),
        navigatorContainerBuilder: (context, shell, children) => BranchPager(shell: shell, children: children),
        branches: [
          for (final (i, path) in ['/', '/b', '/c', '/d'].indexed)
            StatefulShellBranch(
              preload: true,
              routes: [
                GoRoute(
                  path: path,
                  builder: (_, _) => Center(child: Text('page $i')),
                ),
              ],
            ),
        ],
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(MaterialApp.router(theme: buildThemeData(paperTheme), routerConfig: router));
  await tester.pumpAndSettle();
}

/// The tab marked in the bar and the page filling the screen are [i].
void _shows(WidgetTester tester, int i) {
  expect(find.text('bar $i'), findsOneWidget);
  expect(tester.getCenter(find.text('page $i')).dx, moreOrLessEquals(_width / 2, epsilon: 1));
}

void main() {
  testWidgets('a swipe moves to the next tab', (tester) async {
    await _open(tester);
    await tester.dragFrom(const Offset(300, 300), const Offset(-300, 0));
    await tester.pumpAndSettle();
    _shows(tester, 1);
  });

  testWidgets('a tap on the bar during a swipe wins', (tester) async {
    await _open(tester);
    await tester.tap(find.byKey(const ValueKey('tab 1')));
    await tester.pumpAndSettle();
    _shows(tester, 1);

    // Swiping left from the library, a second finger taps the profile.
    final swipe = await tester.startGesture(const Offset(300, 300));
    await swipe.moveBy(const Offset(-40, 0));
    await swipe.moveBy(const Offset(-80, 0));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('tab 3')));
    await tester.pump();
    await swipe.moveBy(const Offset(60, 0));
    await swipe.up();
    await tester.pumpAndSettle();
    _shows(tester, 3);
  });

  testWidgets('a tap while a swipe settles wins', (tester) async {
    await _open(tester);
    // Too short to change tabs: the page springs back.
    await tester.dragFrom(const Offset(300, 300), const Offset(-100, 0));
    await tester.pump(const Duration(milliseconds: 16));
    await tester.tap(find.byKey(const ValueKey('tab 2')));
    await tester.pumpAndSettle();
    _shows(tester, 2);
  });

  testWidgets('a second tap during the slide to the first one wins', (tester) async {
    await _open(tester);
    await tester.tap(find.byKey(const ValueKey('tab 1')));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tap(find.byKey(const ValueKey('tab 0')));
    await tester.pumpAndSettle();
    _shows(tester, 0);

    await tester.tap(find.byKey(const ValueKey('tab 1')));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tap(find.byKey(const ValueKey('tab 2')));
    await tester.pumpAndSettle();
    _shows(tester, 2);
  });
}

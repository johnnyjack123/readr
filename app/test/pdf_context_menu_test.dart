import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:readr/l10n/l10n.dart';
import 'package:readr/reader/widgets/pdf_context_menu.dart';

class _Selection implements PdfTextSelectionDelegate {
  _Selection({this.hasSelectedText = true, this.isSelectingAllText = false});

  @override
  final bool hasSelectedText;
  @override
  final bool isSelectingAllText;
  @override
  bool get isTextSelectionEnabled => true;
  @override
  bool get isCopyAllowed => true;

  var selectAllCalls = 0;
  @override
  Future<void> selectAllText() async => selectAllCalls++;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget? _menu(_Selection selection, VoidCallback onCopy) => pdfContextMenu(
  PdfViewerContextMenuBuilderParams(
    isTextSelectionEnabled: true,
    anchorA: const Offset(120, 300),
    textSelectionDelegate: selection,
    dismissContextMenu: () {},
    contextMenuFor: PdfViewerPart.selectedText,
  ),
  onCopy: onCopy,
);

/// The menu inside the app's own localizations, as the reader shows it.
Future<void> _pump(WidgetTester tester, Widget menu) => tester.pumpWidget(
  MaterialApp(
    localizationsDelegates: L10n.delegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('de'),
    home: Scaffold(body: Stack(children: [menu])),
  ),
);

void main() {
  final platforms = TargetPlatformVariant({TargetPlatform.android, TargetPlatform.windows});

  testWidgets('copies and selects all under the app localizations', (tester) async {
    final selection = _Selection();
    var copies = 0;
    await _pump(tester, _menu(selection, () => copies++)!);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Kopieren'));
    expect(copies, 1);
    await tester.tap(find.text('Alle auswählen'));
    expect(selection.selectAllCalls, 1);
  }, variant: platforms);

  testWidgets('offers copy only for selected text', (tester) async {
    await _pump(tester, _menu(_Selection(hasSelectedText: false), () {})!);
    expect(find.text('Kopieren'), findsNothing);
    expect(find.text('Alle auswählen'), findsOneWidget);
  }, variant: platforms);

  test('has no menu when there is nothing to do', () {
    expect(_menu(_Selection(hasSelectedText: false, isSelectingAllText: true), () {}), isNull);
  });
}

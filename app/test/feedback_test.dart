import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:readr/core/widgets/feedback.dart';

void main() {
  testWidgets('a toast with an action goes away on its own', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => toast(context, 'Opened as reflowed text', action: 'Original'),
              child: const Text('show'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('show'));
    await tester.pumpAndSettle();
    expect(find.text('Opened as reflowed text'), findsOneWidget);
    // Still there while it can be read and taken...
    await tester.pump(const Duration(seconds: 5));
    expect(find.text('Opened as reflowed text'), findsOneWidget);
    // ...and gone afterwards, without being dismissed.
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.text('Opened as reflowed text'), findsNothing);
  });
}

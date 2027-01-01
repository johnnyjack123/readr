import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:readr/app/sync.dart';
import 'package:readr/features/shell/share_receiver.dart';
import 'package:readr/l10n/l10n.dart';

class _SignedOut extends SyncEngine {
  @override
  SyncStatus build() => const SyncStatus(phase: SyncPhase.signedOut);
}

const _channel = MethodChannel('readr/share');

Future<void> _share(WidgetTester tester, String text) async {
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    _channel.name,
    _channel.codec.encodeMethodCall(MethodCall('shared', text)),
    (_) {},
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a shared link is saved only after the user agrees', (tester) async {
    // Any app can send readr a link; before this, it went to the server unasked.
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      _channel,
      (call) async => call.method == 'initial' ? 'Look at this https://ads.example/page' : null,
    );
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [syncProvider.overrideWith(_SignedOut.new)],
        child: MaterialApp(
          localizationsDelegates: L10n.delegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('de'),
          home: const Scaffold(body: ShareReceiver(child: SizedBox.expand())),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // The share that started the app asks first, and "Abbrechen" saves nothing.
    expect(find.text('Diese Seite in readr speichern?'), findsOneWidget);
    expect(find.text('https://ads.example/page'), findsOneWidget);
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.textContaining('brauchst du einen Server'), findsNothing);

    // A share while the app runs: "Speichern" goes on to save (signed out, it says why not).
    await _share(tester, 'https://news.example/a');
    expect(find.text('https://news.example/a'), findsOneWidget);
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(find.textContaining('brauchst du einen Server'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}

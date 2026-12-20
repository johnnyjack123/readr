import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:readr/l10n/l10n.dart';

Map<String, Object?> _arb(String name) =>
    (jsonDecode(File('lib/l10n/$name').readAsStringSync()) as Map).cast<String, Object?>();

void main() {
  test('German translates every English message', () {
    final en = _arb('app_en.arb').keys.where((k) => !k.startsWith('@'));
    final de = _arb('app_de.arb').keys.where((k) => !k.startsWith('@')).toSet();
    expect(en.where((k) => !de.contains(k)), isEmpty);
  });

  test('unsupported device languages fall back to English', () {
    const supported = AppLocalizations.supportedLocales;
    expect(L10n.resolve(const [Locale('fr'), Locale('de', 'AT')], supported), const Locale('de'));
    expect(L10n.resolve(const [Locale('en', 'GB')], supported), const Locale('en'));
    expect(L10n.resolve(const [Locale('fr')], supported), const Locale('en'));
    expect(L10n.resolve(null, supported), const Locale('en'));
  });

  testWidgets('loading a locale updates L10n.current', (tester) async {
    late String fromContext;
    await tester.pumpWidget(
      Localizations(
        locale: const Locale('de'),
        delegates: L10n.delegates,
        child: Builder(
          builder: (context) {
            fromContext = context.l10n.navLibrary;
            return const SizedBox();
          },
        ),
      ),
    );
    expect(fromContext, 'Bibliothek');
    expect(L10n.current.localeName, 'de');
  });
}

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'app_localizations.dart';

export 'app_localizations.dart';

extension L10nX on BuildContext {
  AppLocalizations get l10n => AppLocalizations.of(this);
}

/// App-wide access to the active translations.
///
/// Widgets use `context.l10n`. [current] serves code without a
/// [BuildContext] (formatting helpers, model fallbacks); [delegate] keeps it
/// in step with the locale the app resolved.
abstract final class L10n {
  static AppLocalizations current = lookupAppLocalizations(fallback);

  /// Used when none of the device languages is supported.
  static const fallback = Locale('en');

  /// Language codes offered in the settings, in picker order.
  static const languages = ['en', 'de'];

  /// Endonyms for the language picker; never translated.
  static const languageNames = {'en': 'English', 'de': 'Deutsch'};

  static const delegate = _TrackingDelegate();

  static const delegates = <LocalizationsDelegate<Object?>>[
    delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
  ];

  /// Picks the first preferred language the app supports, else English.
  static Locale resolve(List<Locale>? preferred, Iterable<Locale> supported) {
    for (final p in preferred ?? const <Locale>[]) {
      for (final s in supported) {
        if (s.languageCode == p.languageCode) return s;
      }
    }
    return fallback;
  }
}

/// Loads [AppLocalizations] and publishes it as [L10n.current].
class _TrackingDelegate extends LocalizationsDelegate<AppLocalizations> {
  const _TrackingDelegate();

  @override
  bool isSupported(Locale locale) => AppLocalizations.delegate.isSupported(locale);

  @override
  Future<AppLocalizations> load(Locale locale) {
    final l = lookupAppLocalizations(locale);
    L10n.current = l;
    return SynchronousFuture(l);
  }

  @override
  bool shouldReload(_TrackingDelegate old) => false;
}

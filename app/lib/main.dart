import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdfrx/pdfrx.dart';

import 'app/providers.dart';
import 'app/router.dart';
import 'app/services.dart';
import 'app/sync.dart';
import 'core/design/theme_spec.dart';
import 'core/design/themes/registry.dart';
import 'core/util/haptics.dart';
import 'l10n/l10n.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await pdfrxFlutterInitialize();
  final services = await AppServices.init();

  // Covers are decoded at display size, so a modest cache holds a whole
  // screenful of feed and library without growing with the library.
  PaintingBinding.instance.imageCache
    ..maximumSize = 200
    ..maximumSizeBytes = 64 << 20;

  LicenseRegistry.addLicense(() async* {
    final ofl = await rootBundle.loadString('assets/fonts/OFL.txt');
    yield LicenseEntryWithLineBreaks([L10n.current.settingsFontLicense], ofl);
  });

  runApp(ProviderScope(overrides: [servicesProvider.overrideWithValue(services)], child: const ReadrApp()));
}

class ReadrApp extends ConsumerWidget {
  const ReadrApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    Haptics.enabled = settings.haptics;
    final router = ref.watch(routerProvider);
    // Keeps the sync engine alive for the whole app lifetime.
    ref.listen(syncProvider, (_, _) {});
    final dark = MediaQuery.platformBrightnessOf(context) == Brightness.dark;
    final spec = themeById(settings.autoDark && dark ? settings.darkThemeId : settings.themeId);
    final motion = spec.tokens.motion;
    return MaterialApp.router(
      title: 'readr',
      debugShowCheckedModeBanner: false,
      theme: buildThemeData(spec),
      themeAnimationDuration: motion.slow,
      themeAnimationCurve: motion.standard,
      routerConfig: router,
      locale: settings.locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: L10n.delegates,
      localeListResolutionCallback: L10n.resolve,
      scrollBehavior: const _ReadrScrollBehavior(),
    );
  }
}

/// Springy overscroll everywhere (the feed opts out), and mouse and
/// trackpad drag the feed and pagers like touch on desktop.
class _ReadrScrollBehavior extends MaterialScrollBehavior {
  const _ReadrScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());

  // Bouncing replaces the stretch/glow indicator.
  @override
  Widget buildOverscrollIndicator(BuildContext context, Widget child, ScrollableDetails details) => child;

  @override
  Set<PointerDeviceKind> get dragDevices => {
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.trackpad,
    PointerDeviceKind.stylus,
  };
}

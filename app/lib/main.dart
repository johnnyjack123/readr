import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/providers.dart';
import 'app/router.dart';
import 'app/services.dart';
import 'app/sync.dart';
import 'core/design/theme_spec.dart';
import 'core/design/themes/registry.dart';
import 'core/util/haptics.dart';
import 'import/online_covers.dart';
import 'l10n/l10n.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final services = await AppServices.init();

  // Covers are decoded at a few fixed display sizes, so a modest cache holds
  // a whole screenful of feed and library without growing with the library.
  PaintingBinding.instance.imageCache
    ..maximumSize = 150
    ..maximumSizeBytes = 40 << 20;

  if (!kIsWeb) _GpuCacheBudget().attach();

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
    // New books (imported here or synced from elsewhere) get a cover from
    // Open Library when they bring none and the user asked for it.
    ref.listen(booksProvider, (_, next) {
      final books = next.value;
      if (books != null && ref.read(settingsProvider).onlineCovers) {
        unawaited(ref.read(coverFillerProvider).fillMissing(books));
      }
    });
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

/// Skia keeps up to twelve window-sized screenfuls of idle GPU textures
/// (blur passes, layers) by default. On machines whose GPU shares system
/// memory that counts against RAM, and readr never reuses more than a few,
/// so the budget is four screenfuls, updated when the window resizes. The
/// engine ignores the call under Impeller.
class _GpuCacheBudget with WidgetsBindingObserver {
  Timer? _debounce;
  int _applied = 0;

  void attach() {
    WidgetsBinding.instance.addObserver(this);
    _apply();
  }

  @override
  void didChangeMetrics() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), _apply);
  }

  void _apply() {
    final views = WidgetsBinding.instance.platformDispatcher.views;
    if (views.isEmpty) return;
    final size = views.first.physicalSize;
    final bytes = (size.width * size.height * 4 * 4).round().clamp(24 << 20, 160 << 20);
    // Small resizes are not worth a round trip to the raster thread.
    if ((bytes - _applied).abs() < _applied / 5) return;
    _applied = bytes;
    unawaited(SystemChannels.skia.invokeMethod<void>('Skia.setResourceCacheMaxBytes', bytes).catchError((Object _) {}));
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

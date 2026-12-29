import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/design/tokens.dart';
import '../data/models/models.dart';
import '../features/auth/login_screen.dart';
import '../features/feed/feed_screen.dart';
import '../features/library/library_screen.dart';
import '../features/profile/profile_screen.dart';
import '../features/search/search_screen.dart';
import '../features/settings/gallery_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/shell/app_shell.dart';
import '../features/shell/branch_pager.dart';
import '../features/shell/share_receiver.dart';
import '../features/stats/stats_screen.dart';
import '../reader/screens/reader_screen.dart';
import 'sync.dart';
import 'transitions.dart';

/// Page driven by the active theme's motion tokens; entrances use the
/// theme's enter curve, exits are faster (asymmetric motion).
Page<void> _page(BuildContext context, GoRouterState state, Widget child, PageMotion motion) =>
    ReadrPage<void>(key: state.pageKey, name: state.name, child: child, motion: motion, tokens: context.tokens);

/// Phones and tablets swipe between the tabs (see [BranchPager]).
final _swipesTabs =
    !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

final routerProvider = Provider<GoRouter>((ref) {
  // In the browser the library is the account's: nothing is stored for
  // later and nothing works offline, so the web app starts at sign-in.
  final signedIn = ValueNotifier(ref.read(syncProvider).signedIn);
  ref.listen(syncProvider.select((s) => s.signedIn), (_, v) => signedIn.value = v);
  ref.onDispose(signedIn.dispose);

  final router = GoRouter(
    initialLocation: '/',
    refreshListenable: kIsWeb ? signedIn : null,
    redirect: (context, state) {
      if (!kIsWeb) return null;
      final atLogin = state.matchedLocation == '/login';
      if (!signedIn.value) return atLogin ? null : '/login';
      return atLogin ? '/' : null;
    },
    routes: [
      GoRoute(
        path: '/login',
        pageBuilder: (context, state) => _page(context, state, const LoginScreen(), PageMotion.fade),
      ),
      StatefulShellRoute(
        builder: (context, state, shell) => ShareReceiver(child: AppShell(shell: shell)),
        navigatorContainerBuilder: (context, shell, children) => BranchPager(shell: shell, children: children),
        branches: [
          StatefulShellBranch(
            routes: [GoRoute(path: '/', builder: (_, _) => const FeedScreen())],
          ),
          // On phones the tabs are swiped through, so the next one has to be
          // there before it slides in.
          StatefulShellBranch(
            preload: _swipesTabs,
            routes: [GoRoute(path: '/library', builder: (_, _) => const LibraryScreen())],
          ),
          StatefulShellBranch(
            preload: _swipesTabs,
            routes: [GoRoute(path: '/stats', builder: (_, _) => const StatsScreen())],
          ),
          StatefulShellBranch(
            preload: _swipesTabs,
            routes: [GoRoute(path: '/profile', builder: (_, _) => const ProfileScreen())],
          ),
        ],
      ),
      GoRoute(
        path: '/read/:id',
        pageBuilder: (context, state) => _page(
          context,
          state,
          ReaderScreen(
            bookId: state.pathParameters['id']!,
            jumpTo: state.extra is Locator ? state.extra! as Locator : null,
          ),
          PageMotion.zoom,
        ),
      ),
      GoRoute(
        path: '/settings',
        pageBuilder: (context, state) => _page(context, state, const SettingsScreen(), PageMotion.push),
        routes: [
          GoRoute(
            path: 'gallery',
            pageBuilder: (context, state) => _page(context, state, const GalleryScreen(), PageMotion.push),
          ),
        ],
      ),
      GoRoute(
        path: '/search',
        pageBuilder: (context, state) =>
            _page(context, state, SearchScreen(initialQuery: state.extra as String?), PageMotion.fade),
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});

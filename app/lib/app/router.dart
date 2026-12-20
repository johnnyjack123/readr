import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/design/tokens.dart';
import '../data/models/models.dart';
import '../features/feed/feed_screen.dart';
import '../features/library/library_screen.dart';
import '../features/profile/profile_screen.dart';
import '../features/search/search_screen.dart';
import '../features/settings/gallery_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/shell/app_shell.dart';
import '../features/stats/stats_screen.dart';
import '../reader/screens/reader_screen.dart';

enum _Transition { rise, slide, fade }

/// Page transition driven by the active theme's motion tokens; entrances
/// use the theme's enter curve, exits are faster (asymmetric motion).
Page<void> _page(BuildContext context, GoRouterState state, Widget child, _Transition kind) {
  final m = context.motion;
  return CustomTransitionPage<void>(
    key: state.pageKey,
    child: child,
    transitionDuration: m.reduced ? m.fast : m.slow,
    reverseTransitionDuration: m.exitOf(m.reduced ? m.fast : m.slow),
    transitionsBuilder: (context, animation, secondary, child) {
      final curved = CurvedAnimation(parent: animation, curve: m.enter, reverseCurve: m.exit);
      if (m.reduced || kind == _Transition.fade) {
        return FadeTransition(opacity: curved, child: child);
      }
      if (kind == _Transition.slide) {
        return SlideTransition(
          position: Tween(begin: const Offset(1, 0), end: Offset.zero).animate(curved),
          child: child,
        );
      }
      // Reader: rises from slightly below while scaling up, like a book
      // being pulled from the feed.
      return FadeTransition(
        opacity: CurvedAnimation(parent: animation, curve: const Interval(0, 0.6)),
        child: ScaleTransition(
          scale: Tween(begin: 0.94, end: 1.0).animate(curved),
          child: SlideTransition(
            position: Tween(begin: const Offset(0, 0.04), end: Offset.zero).animate(curved),
            child: child,
          ),
        ),
      );
    },
  );
}

final routerProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    initialLocation: '/',
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => AppShell(shell: shell),
        branches: [
          StatefulShellBranch(
            routes: [GoRoute(path: '/', builder: (_, _) => const FeedScreen())],
          ),
          StatefulShellBranch(
            routes: [GoRoute(path: '/library', builder: (_, _) => const LibraryScreen())],
          ),
          StatefulShellBranch(
            routes: [GoRoute(path: '/stats', builder: (_, _) => const StatsScreen())],
          ),
          StatefulShellBranch(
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
          _Transition.rise,
        ),
      ),
      GoRoute(
        path: '/settings',
        pageBuilder: (context, state) => _page(context, state, const SettingsScreen(), _Transition.slide),
        routes: [
          GoRoute(
            path: 'gallery',
            pageBuilder: (context, state) => _page(context, state, const GalleryScreen(), _Transition.slide),
          ),
        ],
      ),
      GoRoute(
        path: '/search',
        pageBuilder: (context, state) =>
            _page(context, state, SearchScreen(initialQuery: state.extra as String?), _Transition.fade),
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});

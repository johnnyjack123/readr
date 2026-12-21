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
import 'transitions.dart';

/// Page driven by the active theme's motion tokens; entrances use the
/// theme's enter curve, exits are faster (asymmetric motion).
Page<void> _page(BuildContext context, GoRouterState state, Widget child, PageMotion motion) =>
    ReadrPage<void>(key: state.pageKey, name: state.name, child: child, motion: motion, tokens: context.tokens);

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

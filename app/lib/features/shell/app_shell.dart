import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/providers.dart';
import '../../core/design/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../import/importer.dart';
import '../../l10n/l10n.dart';
import '../../core/util/haptics.dart';

/// Whether floating chrome (the nav bar) is shown; the feed hides it while
/// the user swipes so cards get the full stage.
final chromeVisibleProvider = NotifierProvider<ChromeVisible, bool>(ChromeVisible.new);

class ChromeVisible extends Notifier<bool> {
  @override
  bool build() => true;

  void set(bool visible) => state = visible;
}

class _Dest {
  const _Dest(this.icon, this.label);

  final IconData icon;
  final String Function(AppLocalizations) label;
}

final _dests = [
  _Dest(LucideIcons.layers, (l) => l.navFeed),
  _Dest(LucideIcons.libraryBig, (l) => l.navLibrary),
  _Dest(LucideIcons.chartColumn, (l) => l.navStats),
  _Dest(LucideIcons.user, (l) => l.navProfile),
];

/// Bottom padding for scrollable shell screens. The Scaffold already adds
/// the nav bar's height to the bottom padding (extendBody), so this only adds
/// breathing room.
double navReserve(BuildContext context) => MediaQuery.paddingOf(context).bottom + context.tokens.space.lg;

/// Imports files via the picker and reports the result.
Future<void> runImport(BuildContext context, WidgetRef ref) async {
  final importer = Importer(ref.read(servicesProvider), ref.read(libraryRepoProvider));
  final messenger = ScaffoldMessenger.of(context);
  final l = context.l10n;
  final report = await importer.pickAndImport(
    dialogTitle: l.importTitle,
    onProgress: (done, total, name) {
      if (total > 1 && done < total) {
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text(l.importProgress(done + 1, total)), duration: const Duration(seconds: 20)),
          );
      }
    },
  );
  messenger.hideCurrentSnackBar();
  final parts = <String>[
    if (report.added > 0) l.importAdded(report.added),
    if (report.duplicates > 0) l.importDuplicates(report.duplicates),
    if (report.failed.isNotEmpty) l.importFailed(report.failed.length),
  ];
  if (parts.isNotEmpty) {
    messenger.showSnackBar(SnackBar(content: Text(parts.join(' · '))));
  }
}

class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  void _go(int i) {
    Haptics.selection();
    shell.goBranch(i, initialLocation: i == shell.currentIndex);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wide = MediaQuery.sizeOf(context).width >= 900;
    if (wide) {
      return CanvasBackground(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: Row(
            children: [
              _SideNav(current: shell.currentIndex, onSelect: _go, onAdd: () => runImport(context, ref)),
              Expanded(child: shell),
            ],
          ),
        ),
      );
    }
    final visible = ref.watch(chromeVisibleProvider);
    final t = context.tokens;
    final m = context.motion;
    // The nav is the Scaffold's bottom bar with extendBody, so content runs
    // underneath it and floating snackbars sit above it automatically.
    return CanvasBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        extendBody: true,
        body: shell,
        bottomNavigationBar: SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.only(bottom: t.space.md),
            child: AnimatedSlide(
              duration: visible ? m.medium : m.exitOf(m.medium),
              curve: visible ? m.emphasized : m.exit,
              offset: visible ? Offset.zero : const Offset(0, 1.8),
              child: Center(
                heightFactor: 1,
                child: _BottomNav(current: shell.currentIndex, onSelect: _go, onAdd: () => runImport(context, ref)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BottomNav extends StatelessWidget {
  const _BottomNav({required this.current, required this.onSelect, required this.onAdd});

  final int current;
  final ValueChanged<int> onSelect;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = t.colors;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Glass(
          padding: EdgeInsets.all(t.space.xs + 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < _dests.length; i++)
                _NavItem(dest: _dests[i], active: i == current, onTap: () => onSelect(i)),
            ],
          ),
        ),
        SizedBox(width: t.space.sm),
        Glass(
          padding: EdgeInsets.all(t.space.xs + 2),
          child: IconBtn(icon: LucideIcons.plus, label: context.l10n.importTitle, color: c.onChrome, onTap: onAdd),
        ),
      ],
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({required this.dest, required this.active, required this.onTap});

  final _Dest dest;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = t.colors;
    final m = context.motion;
    final fg = active ? c.onChrome : c.onChromeMuted;
    final label = dest.label(context.l10n);
    return Pressable(
      onTap: onTap,
      semanticLabel: label,
      radius: t.shape.chipRadius,
      pressedScale: 0.92,
      child: AnimatedContainer(
        duration: m.medium,
        curve: m.emphasized,
        height: t.space.hitTarget,
        padding: EdgeInsets.symmetric(horizontal: active ? t.space.lg : t.space.md),
        decoration: BoxDecoration(
          color: active ? c.onChrome.withValues(alpha: 0.14) : c.onChrome.withValues(alpha: 0),
          borderRadius: t.shape.chipRadius,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(dest.icon, size: 22, color: fg),
            AnimatedSize(
              duration: m.medium,
              curve: m.emphasized,
              child: active
                  ? Padding(
                      padding: EdgeInsets.only(left: t.space.sm),
                      child: Text(label, style: t.text.label.copyWith(color: fg)),
                    )
                  : const SizedBox(height: 0),
            ),
          ],
        ),
      ),
    );
  }
}

class _SideNav extends StatelessWidget {
  const _SideNav({required this.current, required this.onSelect, required this.onAdd});

  final int current;
  final ValueChanged<int> onSelect;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = t.colors;
    final m = context.motion;
    final l = context.l10n;
    return SafeArea(
      right: false,
      child: Padding(
        padding: EdgeInsets.all(t.space.lg),
        child: Glass(
          radius: t.shape.cardRadius,
          padding: EdgeInsets.symmetric(vertical: t.space.lg, horizontal: t.space.sm),
          child: SizedBox(
            width: 196,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(t.space.md, 0, t.space.md, t.space.xl),
                  child: Text('readr', style: t.text.display.copyWith(color: c.onChrome)),
                ),
                for (var i = 0; i < _dests.length; i++)
                  Padding(
                    padding: EdgeInsets.only(bottom: t.space.xs),
                    child: Pressable(
                      onTap: () => onSelect(i),
                      semanticLabel: _dests[i].label(l),
                      radius: t.shape.controlRadius,
                      pressedScale: 0.97,
                      child: AnimatedContainer(
                        duration: m.medium,
                        curve: m.standard,
                        padding: EdgeInsets.symmetric(horizontal: t.space.md, vertical: t.space.md),
                        decoration: BoxDecoration(
                          color: i == current ? c.onChrome.withValues(alpha: 0.14) : c.onChrome.withValues(alpha: 0),
                          borderRadius: t.shape.controlRadius,
                        ),
                        child: Row(
                          children: [
                            Icon(_dests[i].icon, size: 22, color: i == current ? c.onChrome : c.onChromeMuted),
                            SizedBox(width: t.space.md),
                            Text(
                              _dests[i].label(l),
                              style: t.text.label.copyWith(color: i == current ? c.onChrome : c.onChromeMuted),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                const Spacer(),
                Pressable(
                  onTap: onAdd,
                  semanticLabel: l.commonAdd,
                  radius: t.shape.controlRadius,
                  child: Container(
                    padding: EdgeInsets.symmetric(horizontal: t.space.md, vertical: t.space.md),
                    decoration: BoxDecoration(color: c.onChrome, borderRadius: t.shape.controlRadius),
                    child: Row(
                      children: [
                        Icon(LucideIcons.plus, size: 22, color: c.chrome.withValues(alpha: 1)),
                        SizedBox(width: t.space.md),
                        Text(l.commonAdd, style: t.text.label.copyWith(color: c.chrome.withValues(alpha: 1))),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

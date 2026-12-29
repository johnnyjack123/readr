import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/tokens.dart';
import '../../core/util/haptics.dart';

/// Holds the tabs' navigators. On phones the tabs lie side by side and a
/// horizontal swipe moves to the next one, like the bottom bar does; on wide
/// layouts with the side bar they stack as before.
class BranchPager extends StatefulWidget {
  const BranchPager({super.key, required this.shell, required this.children});

  final StatefulNavigationShell shell;
  final List<Widget> children;

  /// Width from which the side bar replaces the bottom bar (see `AppShell`).
  static const wideFrom = 900.0;

  @override
  State<BranchPager> createState() => _BranchPagerState();
}

class _BranchPagerState extends State<BranchPager> {
  late final _pages = PageController(initialPage: widget.shell.currentIndex);

  /// The page a tap on the bar is animating to; pages passed on the way
  /// there do not become the current tab.
  int? _target;

  /// The tab a swipe just made current; the pages are already there.
  int? _swiped;

  @override
  void didUpdateWidget(BranchPager old) {
    super.didUpdateWidget(old);
    final i = widget.shell.currentIndex;
    final swiped = i == _swiped;
    _swiped = null;
    if (i == old.shell.currentIndex || swiped || !_pages.hasClients) return;
    // The bar was tapped. That wins over a swipe still under way or settling:
    // moving the pages ends the drag, so the page shown and the tab marked in
    // the bar never disagree.
    final page = _pages.page ?? i.toDouble();
    if (page == i) return;
    // A neighbour slides in; a tab further away appears at once rather than
    // sweeping past the ones between.
    if ((i - page).abs() <= 1 && !context.motion.reduced) {
      _target = i;
      final m = context.motion;
      unawaited(
        _pages.animateToPage(i, duration: m.medium, curve: m.standard).whenComplete(() {
          // A later tap may have started its own animation.
          if (_target == i) _target = null;
        }),
      );
    } else {
      _target = null;
      _pages.jumpToPage(i);
    }
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _changed(int i) {
    if (_target != null || i == widget.shell.currentIndex) return;
    Haptics.selection();
    _swiped = i;
    widget.shell.goBranch(i);
  }

  @override
  Widget build(BuildContext context) {
    final current = widget.shell.currentIndex;
    if (MediaQuery.sizeOf(context).width >= BranchPager.wideFrom) {
      return IndexedStack(
        index: current,
        children: [
          for (var i = 0; i < widget.children.length; i++)
            Offstage(
              offstage: i != current,
              child: TickerMode(enabled: i == current, child: widget.children[i]),
            ),
        ],
      );
    }
    // Fingers and pens swipe between tabs; a mouse drag on a narrow desktop
    // window does not. The tabs themselves keep the app's behaviour.
    final inner = ScrollConfiguration.of(context);
    return ScrollConfiguration(
      behavior: inner.copyWith(
        dragDevices: const {
          PointerDeviceKind.touch,
          PointerDeviceKind.stylus,
          PointerDeviceKind.invertedStylus,
          PointerDeviceKind.trackpad,
        },
        overscroll: false,
      ),
      child: PageView(
        controller: _pages,
        physics: const ClampingScrollPhysics(),
        onPageChanged: _changed,
        children: [
          for (var i = 0; i < widget.children.length; i++)
            ScrollConfiguration(
              behavior: inner,
              child: TickerMode(enabled: i == current, child: widget.children[i]),
            ),
        ],
      ),
    );
  }
}

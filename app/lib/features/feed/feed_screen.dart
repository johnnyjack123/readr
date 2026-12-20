import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/providers.dart';
import '../../core/design/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../data/models/models.dart';
import '../book/book_sheet.dart';
import '../shell/app_shell.dart';
import 'feed_card.dart';
import '../../core/util/haptics.dart';

class FeedTab {
  FeedTab(this.id, this.label, this.items);

  final String id;
  final String label;
  final List<LibraryItem> items;
}

int _byRecency(LibraryItem a, LibraryItem b) {
  final c = b.lastOpened.compareTo(a.lastOpened);
  return c != 0 ? c : b.book.addedAt.compareTo(a.book.addedAt);
}

/// Fixed tabs plus one per collection (docs: collections + suggestions).
List<FeedTab> buildFeedTabs(List<LibraryItem> items, List<Collection> collections) {
  final sorted = [...items]..sort(_byRecency);
  final reading = sorted.where((i) => i.isStarted && !i.isFinished).toList();
  final articles = sorted.where((i) => i.book.format == BookFormat.article).toList()
    ..sort((a, b) => b.book.addedAt.compareTo(a.book.addedAt));
  final favorites = sorted.where((i) => i.book.favorite).toList();
  return [
    if (reading.isNotEmpty) FeedTab('reading', 'Weiterlesen', reading),
    FeedTab('all', 'Alle', sorted),
    for (final c in collections)
      FeedTab(
        'col:${c.id}',
        c.emoji == null ? c.name : '${c.emoji} ${c.name}',
        sorted.where((i) => i.book.collectionIds.contains(c.id)).toList(),
      ),
    if (articles.isNotEmpty) FeedTab('articles', 'Artikel', articles),
    if (favorites.isNotEmpty) FeedTab('favorites', 'Gemerkt', favorites),
  ];
}

/// The reels-style home: swipe vertically through books, horizontally
/// through categories.
class FeedScreen extends ConsumerStatefulWidget {
  const FeedScreen({super.key});

  @override
  ConsumerState<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends ConsumerState<FeedScreen> {
  final _tabs = PageController();
  final _vertical = <String, PageController>{};
  String? _selectedId;
  int _selected = 0;
  Timer? _chromeTimer;

  PageController _controllerFor(String id) => _vertical.putIfAbsent(id, () => PageController(viewportFraction: 0.8));

  @override
  void dispose() {
    _chromeTimer?.cancel();
    _tabs.dispose();
    for (final c in _vertical.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _selectTab(int i, List<FeedTab> tabs) {
    setState(() {
      _selected = i;
      _selectedId = tabs[i].id;
    });
    final m = context.motion;
    _tabs.animateToPage(i, duration: m.page, curve: m.standard);
  }

  void _onScroll(ScrollNotification n) {
    if (n.depth != 1) return;
    final chrome = ref.read(chromeVisibleProvider.notifier);
    if (n is ScrollStartNotification && n.dragDetails != null) {
      _chromeTimer?.cancel();
      chrome.set(false);
    } else if (n is ScrollEndNotification) {
      _chromeTimer?.cancel();
      _chromeTimer = Timer(const Duration(milliseconds: 700), () => chrome.set(true));
    }
  }

  void _step(List<FeedTab> tabs, int dir) {
    if (tabs.isEmpty) return;
    final c = _controllerFor(tabs[_selected].id);
    if (!c.hasClients) return;
    final m = context.motion;
    final target = (c.page ?? 0).round() + dir;
    if (target < 0 || target >= tabs[_selected].items.length) return;
    c.animateToPage(target, duration: m.page, curve: m.standard);
  }

  void _open(LibraryItem item) => context.push('/read/${item.book.id}');

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = t.colors;
    final library = ref.watch(libraryProvider);
    final collections = ref.watch(collectionsProvider).value ?? const [];
    final items = library.value ?? const <LibraryItem>[];
    final tabs = buildFeedTabs(items, collections);

    // Keep the selected tab stable when tabs appear or disappear.
    if (tabs.isNotEmpty) {
      final idx = _selectedId == null ? 0 : tabs.indexWhere((x) => x.id == _selectedId);
      final fixed = idx < 0 ? 0 : idx;
      if (fixed != _selected || _selectedId == null) {
        _selected = fixed.clamp(0, tabs.length - 1);
        _selectedId = tabs[_selected].id;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_tabs.hasClients && (_tabs.page ?? 0).round() != _selected) _tabs.jumpToPage(_selected);
        });
      }
    }

    final header = Padding(
      padding: EdgeInsets.fromLTRB(t.space.sm, t.space.sm, t.space.sm, 0),
      child: Column(
        children: [
          Row(
            children: [
              IconBtn(icon: LucideIcons.settings, label: 'Einstellungen', onTap: () => context.push('/settings')),
              Expanded(
                child: SizedBox(
                  height: 64,
                  child: tabs.isEmpty
                      ? const SizedBox()
                      : PillTabs(
                          labels: [for (final x in tabs) x.label],
                          selected: _selected,
                          onSelect: (i) => _selectTab(i, tabs),
                        ),
                ),
              ),
              IconBtn(icon: LucideIcons.search, label: 'Suchen', onTap: () => context.push('/search')),
            ],
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: t.space.xxxl),
            child: Divider(color: c.divider, height: t.space.md),
          ),
        ],
      ),
    );

    Widget body;
    if (library.isLoading && items.isEmpty) {
      body = const SizedBox();
    } else if (items.isEmpty) {
      body = EmptyState(
        icon: LucideIcons.bookOpen,
        title: 'Dein Regal ist noch leer',
        message:
            'Füge PDFs, EPUBs, Comics oder Textdateien hinzu – '
            'oder speichere Artikel mit der Browser-Erweiterung.',
        action: FilledButton.icon(
          onPressed: () => runImport(context, ref),
          icon: const Icon(LucideIcons.plus),
          label: const Text('Dateien hinzufügen'),
        ),
      );
    } else {
      body = NotificationListener<ScrollNotification>(
        onNotification: (n) {
          _onScroll(n);
          return false;
        },
        child: PageView.builder(
          controller: _tabs,
          itemCount: tabs.length,
          onPageChanged: (i) {
            Haptics.selection();
            setState(() {
              _selected = i;
              _selectedId = tabs[i].id;
            });
          },
          itemBuilder: (context, i) => _TabFeed(
            tab: tabs[i],
            controller: _controllerFor(tabs[i].id),
            onOpen: _open,
            onDetails: (item) => showBookSheet(context, item.book.id),
          ),
        ),
      );
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowDown): () => _step(tabs, 1),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () => _step(tabs, -1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () {
          if (_selected < tabs.length - 1) _selectTab(_selected + 1, tabs);
        },
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () {
          if (_selected > 0) _selectTab(_selected - 1, tabs);
        },
      },
      child: Focus(
        autofocus: true,
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              header,
              Expanded(child: body),
            ],
          ),
        ),
      ),
    );
  }
}

class _TabFeed extends ConsumerStatefulWidget {
  const _TabFeed({required this.tab, required this.controller, required this.onOpen, required this.onDetails});

  final FeedTab tab;
  final PageController controller;
  final ValueChanged<LibraryItem> onOpen;
  final ValueChanged<LibraryItem> onDetails;

  @override
  ConsumerState<_TabFeed> createState() => _TabFeedState();
}

class _TabFeedState extends ConsumerState<_TabFeed> with AutomaticKeepAliveClientMixin {
  DateTime _lastWheel = DateTime(0);

  @override
  bool get wantKeepAlive => true;

  void _wheel(PointerSignalEvent e) {
    if (e is! PointerScrollEvent) return;
    GestureBinding.instance.pointerSignalResolver.register(e, (event) {
      final now = DateTime.now();
      if (now.difference(_lastWheel) < const Duration(milliseconds: 380)) return;
      final dy = (event as PointerScrollEvent).scrollDelta.dy;
      if (dy.abs() < 4) return;
      _lastWheel = now;
      final c = widget.controller;
      final target = ((c.page ?? 0).round() + dy.sign.toInt()).clamp(0, widget.tab.items.length - 1);
      final m = context.motion;
      c.animateToPage(target, duration: m.page, curve: m.standard);
    });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final t = context.tokens;
    final items = widget.tab.items;
    if (items.isEmpty) {
      return EmptyState(
        icon: LucideIcons.folderOpen,
        title: 'Noch nichts hier',
        message: 'Ordne Titel dieser Sammlung zu – lange auf ein Buch drücken öffnet die Details.',
      );
    }
    final haptics = ref.watch(settingsProvider.select((s) => s.haptics));
    return Listener(
      onPointerSignal: _wheel,
      child: Padding(
        padding: EdgeInsets.only(bottom: navReserve(context) - t.space.xl),
        child: LayoutBuilder(
          builder: (context, box) {
            final maxCardWidth = box.maxWidth.clamp(0.0, 560.0) - 2 * t.space.gutter;
            return PageView.builder(
              controller: widget.controller,
              scrollDirection: Axis.vertical,
              itemCount: items.length,
              padEnds: false,
              onPageChanged: (_) {
                if (haptics) Haptics.selection();
              },
              itemBuilder: (context, i) => AnimatedBuilder(
                animation: widget.controller,
                builder: (context, _) {
                  final c = widget.controller;
                  final page = c.hasClients && c.position.haveDimensions ? (c.page ?? 0) : c.initialPage.toDouble();
                  final delta = page - i;
                  final expansion = (1 - delta.abs()).clamp(0.0, 1.0);
                  return Align(
                    alignment: Alignment.topCenter,
                    child: Padding(
                      padding: EdgeInsets.only(top: t.space.md),
                      child: SizedBox(
                        width: maxCardWidth,
                        child: FeedCard(
                          item: items[i],
                          expansion: Curves.easeOut.transform(expansion),
                          parallax: delta.clamp(-1.0, 1.0),
                          slotHeight: box.maxHeight * 0.8 - t.space.md * 2,
                          onOpen: () => i == page.round()
                              ? widget.onOpen(items[i])
                              : c.animateToPage(i, duration: context.motion.page, curve: context.motion.standard),
                          onDetails: () => widget.onDetails(items[i]),
                        ),
                      ),
                    ),
                  );
                },
              ),
            );
          },
        ),
      ),
    );
  }
}

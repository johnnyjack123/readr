import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/providers.dart';
import '../../app/transitions.dart';
import '../../app/sync.dart';
import '../../core/design/tokens.dart';
import '../../core/util/format.dart';
import '../../core/widgets/widgets.dart';
import '../../data/models/models.dart';
import '../../import/importer.dart';
import '../../l10n/l10n.dart';
import '../book/book_sheet.dart';
import '../common/cover.dart';
import '../shell/add_sheet.dart';
import '../shell/app_shell.dart';
import 'library_tile_parts.dart';

enum _Sort { recent, added, title, author }

class _Filter {
  const _Filter(this.id, this.label, this.test);

  final String id;
  final String label;
  final bool Function(LibraryItem) test;
}

/// Classic explorer view: search, filter, sort, grid or list.
class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  String _query = '';
  String _filter = 'all';
  _Sort _sort = _Sort.recent;
  bool _grid = true;

  List<_Filter> _filters(AppLocalizations l, List<Collection> cols) => [
    _Filter('all', l.commonAll, (_) => true),
    _Filter('reading', l.libraryFilterReading, (i) => i.isStarted && !i.isFinished),
    _Filter('unread', l.libraryFilterUnread, (i) => !i.isStarted),
    _Filter('finished', l.libraryFilterFinished, (i) => i.isFinished),
    _Filter('fav', l.commonSaved, (i) => i.book.favorite),
    _Filter('pdf', 'PDF', (i) => i.book.format == BookFormat.pdf),
    _Filter(
      'epub',
      l.libraryFilterEbooks,
      (i) => const {BookFormat.epub, BookFormat.mobi, BookFormat.azw3}.contains(i.book.format),
    ),
    _Filter(
      'article',
      l.commonArticles,
      (i) => i.book.format == BookFormat.article || i.book.format == BookFormat.html,
    ),
    _Filter('comic', l.libraryFilterComics, (i) => i.book.format.isComic),
    _Filter('text', l.libraryFilterText, (i) => i.book.format == BookFormat.txt || i.book.format == BookFormat.md),
    for (final c in cols) _Filter('col:${c.id}', c.label, (i) => i.book.collectionIds.contains(c.id)),
  ];

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = t.colors;
    final items = ref.watch(libraryProvider).value ?? const <LibraryItem>[];
    final cols = ref.watch(collectionsProvider).value ?? const <Collection>[];
    final l = context.l10n;
    final filters = _filters(l, cols);
    final filter = filters.firstWhere((f) => f.id == _filter, orElse: () => filters.first);
    final q = _query.toLowerCase();
    final shown =
        items
            .where(filter.test)
            .where(
              (i) =>
                  q.isEmpty ||
                  i.book.title.toLowerCase().contains(q) ||
                  (i.book.author ?? '').toLowerCase().contains(q),
            )
            .toList()
          ..sort(
            (a, b) => switch (_sort) {
              _Sort.recent =>
                b.lastOpened != a.lastOpened
                    ? b.lastOpened.compareTo(a.lastOpened)
                    : b.book.addedAt.compareTo(a.book.addedAt),
              _Sort.added => b.book.addedAt.compareTo(a.book.addedAt),
              _Sort.title => a.book.title.toLowerCase().compareTo(b.book.title.toLowerCase()),
              _Sort.author => (a.book.author ?? '~').toLowerCase().compareTo((b.book.author ?? '~').toLowerCase()),
            },
          );
    // A badge for the collection being shown would sit on every tile.
    final showing = filter.id.startsWith('col:') ? filter.id.substring(4) : null;
    List<Collection> collectionsOf(Book b) => [
      for (final col in cols)
        if (col.id != showing && b.collectionIds.contains(col.id)) col,
    ];
    final suggestions = collectionSuggestions([for (final i in items) i.book], [for (final c in cols) c.name]);

    final signedIn = ref.watch(syncProvider.select((s) => s.signedIn));
    final sortLabels = {
      _Sort.recent: l.librarySortRecent,
      _Sort.added: l.librarySortAdded,
      _Sort.title: l.librarySortTitle,
      _Sort.author: l.librarySortAuthor,
    };
    final header = PageHeader(
      title: l.libraryTitle,
      actions: [
        IconBtn(
          icon: LucideIcons.folderCog,
          label: l.libraryManageCollections,
          onTap: () => showReadrSheet<void>(context, (_) => const CollectionsSheet()),
        ),
        MenuAnchor(
          alignmentOffset: Offset(0, t.space.xs),
          menuChildren: [
            for (final s in _Sort.values)
              MenuItemButton(
                leadingIcon: Icon(LucideIcons.check, size: 18, color: s == _sort ? c.onSurface : Colors.transparent),
                onPressed: () => setState(() => _sort = s),
                child: Text(sortLabels[s]!),
              ),
          ],
          builder: (context, menu, _) => IconBtn(
            icon: LucideIcons.arrowDownUp,
            label: l.librarySort,
            onTap: () => menu.isOpen ? menu.close() : menu.open(),
          ),
        ),
        IconBtn(
          icon: _grid ? LucideIcons.list : LucideIcons.layoutGrid,
          label: _grid ? l.libraryListView : l.libraryGridView,
          onTap: () => setState(() => _grid = !_grid),
        ),
      ],
      bottomBleeds: true,
      bottom: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: t.space.gutter),
            child: TextField(
              onChanged: (v) => setState(() => _query = v),
              onSubmitted: (v) {
                if (signedIn && v.trim().length >= 3) unawaited(context.push('/search', extra: v.trim()));
              },
              decoration: InputDecoration(
                hintText: l.librarySearchHint,
                prefixIcon: Icon(LucideIcons.search, color: c.onSurfaceMuted),
              ),
            ),
          ),
          if (signedIn && _query.trim().length >= 3)
            Padding(
              padding: EdgeInsets.fromLTRB(t.space.gutter, t.space.sm, t.space.gutter, 0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: c.onCanvas),
                  onPressed: () => context.push('/search', extra: _query.trim()),
                  icon: const Icon(LucideIcons.textSearch, size: 18),
                  label: Text(l.librarySearchFullText(_query.trim())),
                ),
              ),
            ),
          SizedBox(height: t.space.md),
          ChipBar(
            labels: [for (final f in filters) f.label],
            selected: filters.indexOf(filter),
            onSelect: (i) => setState(() => _filter = filters[i].id),
          ),
          if (suggestions.isNotEmpty)
            Padding(
              padding: EdgeInsets.fromLTRB(t.space.gutter, t.space.md, t.space.gutter, 0),
              child: _SuggestionBanner(suggestions: suggestions),
            ),
        ],
      ),
    );

    Widget body;
    if (items.isEmpty) {
      body = SliverFillRemaining(
        hasScrollBody: false,
        child: EmptyState(
          icon: LucideIcons.libraryBig,
          title: l.libraryEmptyTitle,
          message: l.libraryEmptyMessage,
          action: FilledButton.icon(
            onPressed: () => showAddSheet(context, ref),
            icon: const Icon(LucideIcons.plus),
            label: Text(l.commonAdd),
          ),
        ),
      );
    } else if (shown.isEmpty) {
      body = SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.only(top: t.space.xxl),
          child: Text(
            l.commonNoResults,
            textAlign: TextAlign.center,
            style: t.text.body.copyWith(color: c.onCanvasMuted),
          ),
        ),
      );
    } else if (_grid) {
      final menu = libraryMenuButtons;
      final info = BookTileInfo.extent(context, menu: menu);
      body = SliverLayoutBuilder(
        builder: (context, box) {
          // As many columns as SliverGridDelegateWithMaxCrossAxisExtent
          // would make; each row is as tall as a cover plus its text.
          final count = math.max(1, (box.crossAxisExtent / (_tileMaxWidth + t.space.md)).ceil());
          final width = (box.crossAxisExtent - t.space.md * (count - 1)) / count;
          return SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: count,
              mainAxisSpacing: t.space.lg,
              crossAxisSpacing: t.space.md,
              mainAxisExtent: width * 3 / 2 + info,
            ),
            itemCount: shown.length,
            itemBuilder: (context, i) =>
                _entrance(context, i, _GridItem(item: shown[i], collections: collectionsOf(shown[i].book), menu: menu)),
          );
        },
      );
    } else {
      body = SliverList.separated(
        itemCount: shown.length,
        separatorBuilder: (_, _) => SizedBox(height: t.space.sm),
        itemBuilder: (context, i) =>
            _entrance(context, i, _ListItem(item: shown[i], collections: collectionsOf(shown[i].book))),
      );
    }

    return SafeArea(
      bottom: false,
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(child: header),
          SliverToBoxAdapter(child: SizedBox(height: t.space.lg)),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(t.space.gutter, 0, t.space.gutter, navReserve(context)),
            sliver: body,
          ),
        ],
      ),
    );
  }

  /// Staggered fade-up for the first screenful only.
  Widget _entrance(BuildContext context, int i, Widget child) {
    final m = context.motion;
    if (i > 18 || m.reduced) return child;
    return child
        .animate(key: ValueKey('$_filter$_sort$_grid$i'))
        .fadeIn(
          duration: m.medium,
          delay: Duration(milliseconds: 22 * i),
          curve: m.enter,
        )
        .slideY(
          begin: 0.08,
          end: 0,
          duration: m.medium,
          delay: Duration(milliseconds: 22 * i),
          curve: m.enter,
        );
  }
}

void _openItem(BuildContext context, LibraryItem item) => context.push('/read/${item.book.id}');

/// Widest grid tile; the grid adds columns rather than grow tiles past it.
const double _tileMaxWidth = 168;

class _GridItem extends StatelessWidget {
  const _GridItem({required this.item, required this.collections, required this.menu});

  final LibraryItem item;
  final List<Collection> collections;

  /// Shows a menu button (see [libraryMenuButtons]).
  final bool menu;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = t.colors;
    final b = item.book;
    // The reader grows out of the cover.
    late BuildContext coverContext;
    return Pressable(
      onTap: () {
        ReaderLaunch.from(coverContext, radius: t.shape.cover);
        _openItem(context, item);
      },
      onLongPress: () => showBookSheet(context, b.id),
      onSecondaryTap: () => showBookSheet(context, b.id),
      radius: t.shape.coverRadius,
      semanticLabel: b.title,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Builder(
            builder: (context) {
              coverContext = context;
              return AspectRatio(
                aspectRatio: 2 / 3,
                child: DecoratedBox(
                  decoration: BoxDecoration(borderRadius: t.shape.coverRadius, boxShadow: t.depth.shadows(1)),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Cover(book: b),
                      if (collections.isNotEmpty)
                        Positioned(
                          left: t.space.xs,
                          right: t.space.xs,
                          bottom: t.space.xs,
                          child: CollectionBadges(collections: collections, onCover: true),
                        ),
                      if (item.isFinished)
                        Positioned(
                          right: t.space.xs,
                          top: t.space.xs,
                          child: CircleAvatar(
                            radius: 12,
                            backgroundColor: c.success,
                            child: Icon(LucideIcons.check, size: 14, color: c.onSuccess),
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
          BookTileInfo(item: item, onMenu: menu ? () => showBookSheet(context, b.id) : null),
        ],
      ),
    );
  }
}

class _ListItem extends StatelessWidget {
  const _ListItem({required this.item, required this.collections});

  final LibraryItem item;
  final List<Collection> collections;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = t.colors;
    final b = item.book;
    return Pressable(
      onTap: () {
        ReaderLaunch.from(context, radius: t.shape.card);
        _openItem(context, item);
      },
      onLongPress: () => showBookSheet(context, b.id),
      onSecondaryTap: () => showBookSheet(context, b.id),
      radius: t.shape.cardRadius,
      pressedScale: 0.99,
      semanticLabel: b.title,
      child: DecoratedBox(
        decoration: t.depth.decoration(color: c.surface, radius: t.shape.cardRadius, level: 1),
        child: Padding(
          padding: EdgeInsets.all(t.space.md),
          child: Row(
            children: [
              Cover(
                book: b,
                width: 56,
                height: 84,
                radius: BorderRadius.circular(ReadrShape.concentric(t.shape.card, t.space.md)),
              ),
              SizedBox(width: t.space.lg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FitWordsText(b.title, maxLines: 2, style: t.text.label.copyWith(color: c.onSurface)),
                    SizedBox(height: t.space.xxs),
                    Text(
                      [b.author ?? b.siteName, formatAndSize(b)].whereType<String>().join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.text.caption.copyWith(color: c.onSurfaceMuted),
                    ),
                    if (collections.isNotEmpty) ...[
                      SizedBox(height: t.space.xs),
                      CollectionBadges(collections: collections),
                    ],
                    SizedBox(height: t.space.sm),
                    Row(
                      children: [
                        Expanded(child: ProgressLine(value: item.percent, height: 3)),
                        SizedBox(width: t.space.sm),
                        Text(Fmt.percent(item.percent), style: t.text.caption.copyWith(color: c.onSurfaceMuted)),
                      ],
                    ),
                  ],
                ),
              ),
              IconBtn(
                icon: LucideIcons.ellipsis,
                label: context.l10n.commonDetails,
                color: c.onSurfaceMuted,
                onTap: () => showBookSheet(context, b.id),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SuggestionBanner extends ConsumerWidget {
  const _SuggestionBanner({required this.suggestions});

  final Map<String, List<String>> suggestions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final c = t.colors;
    final entry = suggestions.entries.reduce((a, b) => b.value.length > a.value.length ? b : a);
    final l = context.l10n;
    return DecoratedBox(
      decoration: t.depth.decoration(color: c.card, radius: t.shape.cardRadius, level: 1),
      child: Padding(
        padding: EdgeInsets.all(t.space.lg),
        child: Row(
          children: [
            Icon(LucideIcons.sparkles, color: c.onCard),
            SizedBox(width: t.space.md),
            Expanded(
              child: Text(
                l.librarySuggestion(entry.value.length, entry.key),
                style: t.text.label.copyWith(color: c.onCard),
              ),
            ),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: c.onCard),
              onPressed: () {
                final repo = ref.read(libraryRepoProvider);
                final id = repo.createCollection(entry.key);
                for (final b in entry.value) {
                  repo.setInCollection(b, id, true);
                }
                toast(context, l.libraryCollectionCreated(entry.key));
              },
              child: Text(l.commonCreate),
            ),
          ],
        ),
      ),
    );
  }
}

/// Create, rename, reorder-free list and delete collections.
class CollectionsSheet extends ConsumerWidget {
  const CollectionsSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final c = t.colors;
    final cols = ref.watch(collectionsProvider).value ?? const <Collection>[];
    final items = ref.watch(libraryProvider).value ?? const <LibraryItem>[];
    final repo = ref.read(libraryRepoProvider);
    final l = context.l10n;
    return ListView(
      shrinkWrap: true,
      padding: EdgeInsets.fromLTRB(t.space.lg, 0, t.space.lg, t.space.xxl),
      children: [
        Text(l.collectionsTitle, style: t.text.headline.copyWith(color: c.onSurface)),
        SizedBox(height: t.space.sm),
        Text(l.collectionsHint, style: t.text.caption.copyWith(color: c.onSurfaceMuted)),
        SizedBox(height: t.space.lg),
        SettingsGroup(
          children: [
            for (final col in cols)
              SettingsTile(
                icon: LucideIcons.folder,
                title: col.label,
                subtitle: l.commonTitleCount(items.where((i) => i.book.collectionIds.contains(col.id)).length),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconBtn(
                      icon: LucideIcons.pencil,
                      label: l.collectionsRename,
                      color: c.onSurfaceMuted,
                      onTap: () async {
                        final name = await promptText(context, title: l.collectionsRename, initial: col.name);
                        if (name != null && name.trim().isNotEmpty) {
                          repo.updateCollection(col.id, {'name': name.trim()});
                        }
                      },
                    ),
                    IconBtn(
                      icon: LucideIcons.trash2,
                      label: l.commonDelete,
                      color: c.danger,
                      onTap: () async {
                        final ok = await confirm(
                          context,
                          title: l.collectionsDeleteTitle,
                          message: l.collectionsDeleteMessage,
                          action: l.commonDelete,
                        );
                        if (ok) repo.deleteCollection(col.id);
                      },
                    ),
                  ],
                ),
              ),
            SettingsTile(
              icon: LucideIcons.folderPlus,
              title: l.collectionsNew,
              onTap: () async {
                final name = await promptText(context, title: l.collectionsNew, hint: l.collectionsNewHint);
                if (name != null && name.trim().isNotEmpty) repo.createCollection(name);
              },
            ),
          ],
        ),
      ],
    );
  }
}

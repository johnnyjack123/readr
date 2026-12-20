import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/providers.dart';
import '../../core/design/tokens.dart';
import '../../core/util/format.dart';
import '../../core/widgets/widgets.dart';
import '../../data/models/models.dart';
import '../../import/importer.dart';
import '../book/book_sheet.dart';
import '../common/cover.dart';
import '../shell/app_shell.dart';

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

  List<_Filter> _filters(List<Collection> cols) => [
    _Filter('all', 'Alle', (_) => true),
    _Filter('reading', 'Weiterlesen', (i) => i.isStarted && !i.isFinished),
    _Filter('unread', 'Ungelesen', (i) => !i.isStarted),
    _Filter('finished', 'Gelesen', (i) => i.isFinished),
    _Filter('fav', 'Gemerkt', (i) => i.book.favorite),
    _Filter('pdf', 'PDF', (i) => i.book.format == BookFormat.pdf),
    _Filter(
      'epub',
      'E-Books',
      (i) => const {BookFormat.epub, BookFormat.mobi, BookFormat.azw3}.contains(i.book.format),
    ),
    _Filter('article', 'Artikel', (i) => i.book.format == BookFormat.article || i.book.format == BookFormat.html),
    _Filter('comic', 'Comics', (i) => i.book.format.isComic),
    _Filter('text', 'Text', (i) => i.book.format == BookFormat.txt || i.book.format == BookFormat.md),
    for (final c in cols)
      _Filter(
        'col:${c.id}',
        c.emoji == null ? c.name : '${c.emoji} ${c.name}',
        (i) => i.book.collectionIds.contains(c.id),
      ),
  ];

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = t.colors;
    final items = ref.watch(libraryProvider).value ?? const <LibraryItem>[];
    final cols = ref.watch(collectionsProvider).value ?? const <Collection>[];
    final filters = _filters(cols);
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
    final suggestions = collectionSuggestions([for (final i in items) i.book], [for (final c in cols) c.name]);

    final header = [
      Row(
        children: [
          Expanded(
            child: Text('Bibliothek', style: t.text.display.copyWith(color: c.onCanvas)),
          ),
          IconBtn(
            icon: LucideIcons.folderCog,
            label: 'Sammlungen verwalten',
            onTap: () => showReadrSheet(context, (_) => const CollectionsSheet()),
          ),
          PopupMenuButton<_Sort>(
            tooltip: 'Sortieren',
            initialValue: _sort,
            icon: Icon(LucideIcons.arrowDownUp, color: c.onCanvas),
            onSelected: (s) => setState(() => _sort = s),
            itemBuilder: (_) => const [
              PopupMenuItem(value: _Sort.recent, child: Text('Zuletzt gelesen')),
              PopupMenuItem(value: _Sort.added, child: Text('Zuletzt hinzugefügt')),
              PopupMenuItem(value: _Sort.title, child: Text('Titel')),
              PopupMenuItem(value: _Sort.author, child: Text('Autor*in')),
            ],
          ),
          IconBtn(
            icon: _grid ? LucideIcons.list : LucideIcons.layoutGrid,
            label: _grid ? 'Listenansicht' : 'Rasteransicht',
            onTap: () => setState(() => _grid = !_grid),
          ),
        ],
      ),
      SizedBox(height: t.space.md),
      TextField(
        onChanged: (v) => setState(() => _query = v),
        decoration: InputDecoration(
          hintText: 'Titel oder Autor*in suchen',
          prefixIcon: Icon(LucideIcons.search, color: c.onSurfaceMuted),
        ),
      ),
      SizedBox(height: t.space.md),
      SizedBox(
        height: t.space.hitTarget,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: filters.length,
          separatorBuilder: (_, _) => SizedBox(width: t.space.sm),
          itemBuilder: (context, i) {
            final f = filters[i];
            final sel = f.id == filter.id;
            return Pressable(
              onTap: () => setState(() => _filter = f.id),
              radius: t.shape.chipRadius,
              semanticLabel: f.label,
              child: AnimatedContainer(
                duration: context.motion.medium,
                curve: context.motion.standard,
                padding: EdgeInsets.symmetric(horizontal: t.space.lg),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: sel ? c.chipSelected : c.chip,
                  borderRadius: t.shape.chipRadius,
                  border: sel ? null : Border.all(color: c.outline),
                ),
                child: Text(f.label, style: t.text.label.copyWith(color: sel ? c.onChipSelected : c.onCanvas)),
              ),
            );
          },
        ),
      ),
      if (suggestions.isNotEmpty) ...[SizedBox(height: t.space.md), _SuggestionBanner(suggestions: suggestions)],
      SizedBox(height: t.space.lg),
    ];

    Widget body;
    if (items.isEmpty) {
      body = SliverFillRemaining(
        hasScrollBody: false,
        child: EmptyState(
          icon: LucideIcons.libraryBig,
          title: 'Noch keine Titel',
          message: 'Tippe auf + um Dateien hinzuzufügen.',
          action: FilledButton.icon(
            onPressed: () => runImport(context, ref),
            icon: const Icon(LucideIcons.plus),
            label: const Text('Hinzufügen'),
          ),
        ),
      );
    } else if (shown.isEmpty) {
      body = SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.only(top: t.space.xxl),
          child: Text(
            'Keine Treffer',
            textAlign: TextAlign.center,
            style: t.text.body.copyWith(color: c.onCanvasMuted),
          ),
        ),
      );
    } else if (_grid) {
      body = SliverGrid.builder(
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 168,
          mainAxisSpacing: t.space.lg,
          crossAxisSpacing: t.space.md,
          childAspectRatio: 0.48,
        ),
        itemCount: shown.length,
        itemBuilder: (context, i) => _entrance(context, i, _GridItem(item: shown[i])),
      );
    } else {
      body = SliverList.separated(
        itemCount: shown.length,
        separatorBuilder: (_, _) => SizedBox(height: t.space.sm),
        itemBuilder: (context, i) => _entrance(context, i, _ListItem(item: shown[i])),
      );
    }

    return SafeArea(
      bottom: false,
      child: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(t.space.gutter, t.space.lg, t.space.gutter, 0),
            sliver: SliverList.list(children: header),
          ),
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

class _GridItem extends StatelessWidget {
  const _GridItem({required this.item});

  final LibraryItem item;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = t.colors;
    final b = item.book;
    return Pressable(
      onTap: () => _openItem(context, item),
      onLongPress: () => showBookSheet(context, b.id),
      radius: t.shape.coverRadius,
      semanticLabel: b.title,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 2 / 3,
            child: DecoratedBox(
              decoration: BoxDecoration(borderRadius: t.shape.coverRadius, boxShadow: t.depth.shadows(1)),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Cover(book: b),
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
          ),
          SizedBox(height: t.space.sm),
          ProgressLine(value: item.percent, height: 3, track: c.onCanvas.withValues(alpha: 0.12), color: c.onCanvas),
          SizedBox(height: t.space.sm),
          FitWordsText(b.title, maxLines: 2, style: t.text.label.copyWith(color: c.onCanvas)),
          if (b.author != null || b.siteName != null)
            Text(
              b.author ?? b.siteName!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.text.caption.copyWith(color: c.onCanvasMuted),
            ),
        ],
      ),
    );
  }
}

class _ListItem extends StatelessWidget {
  const _ListItem({required this.item});

  final LibraryItem item;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = t.colors;
    final b = item.book;
    return Pressable(
      onTap: () => _openItem(context, item),
      onLongPress: () => showBookSheet(context, b.id),
      radius: t.shape.cardRadius,
      pressedScale: 0.99,
      semanticLabel: b.title,
      child: DecoratedBox(
        decoration: t.depth.decoration(color: c.surface, radius: t.shape.cardRadius, level: 1),
        child: Padding(
          padding: EdgeInsets.all(t.space.md),
          child: Row(
            children: [
              Cover(book: b, width: 56, height: 84),
              SizedBox(width: t.space.lg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FitWordsText(b.title, maxLines: 2, style: t.text.label.copyWith(color: c.onSurface)),
                    SizedBox(height: t.space.xxs),
                    Text(
                      [b.author ?? b.siteName, b.format.label].whereType<String>().join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.text.caption.copyWith(color: c.onSurfaceMuted),
                    ),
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
                label: 'Details',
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
                'Sammlung „${entry.key}“ mit ${entry.value.length} Titeln anlegen?',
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
                toast(context, 'Sammlung „${entry.key}“ angelegt');
              },
              child: const Text('Anlegen'),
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
    return ListView(
      shrinkWrap: true,
      padding: EdgeInsets.fromLTRB(t.space.lg, 0, t.space.lg, t.space.xxl),
      children: [
        Text('Sammlungen', style: t.text.headline.copyWith(color: c.onSurface)),
        SizedBox(height: t.space.sm),
        Text('Sammlungen erscheinen als Reiter im Feed.', style: t.text.caption.copyWith(color: c.onSurfaceMuted)),
        SizedBox(height: t.space.lg),
        SettingsGroup(
          children: [
            for (final col in cols)
              SettingsTile(
                icon: LucideIcons.folder,
                title: col.emoji == null ? col.name : '${col.emoji} ${col.name}',
                subtitle: '${items.where((i) => i.book.collectionIds.contains(col.id)).length} Titel',
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconBtn(
                      icon: LucideIcons.pencil,
                      label: 'Umbenennen',
                      color: c.onSurfaceMuted,
                      onTap: () async {
                        final name = await promptText(context, title: 'Umbenennen', initial: col.name);
                        if (name != null && name.trim().isNotEmpty) {
                          repo.updateCollection(col.id, {'name': name.trim()});
                        }
                      },
                    ),
                    IconBtn(
                      icon: LucideIcons.trash2,
                      label: 'Löschen',
                      color: c.danger,
                      onTap: () async {
                        final ok = await confirm(
                          context,
                          title: 'Sammlung löschen?',
                          message: 'Die Titel bleiben in deiner Bibliothek.',
                          action: 'Löschen',
                        );
                        if (ok) repo.deleteCollection(col.id);
                      },
                    ),
                  ],
                ),
              ),
            SettingsTile(
              icon: LucideIcons.folderPlus,
              title: 'Neue Sammlung',
              onTap: () async {
                final name = await promptText(context, title: 'Neue Sammlung', hint: 'z. B. Sci-Fi');
                if (name != null && name.trim().isNotEmpty) repo.createCollection(name);
              },
            ),
          ],
        ),
      ],
    );
  }
}

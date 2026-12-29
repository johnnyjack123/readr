import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/providers.dart';
import '../../app/sync.dart';
import '../../core/design/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../data/models/models.dart';
import '../../data/sync/api.dart';
import '../../l10n/l10n.dart';
import '../common/cover.dart';

/// Searches titles, authors and descriptions locally and – when connected –
/// the full text of every book on the server (including OCR'd scans).
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key, this.initialQuery});

  /// Prefills the field and runs the search right away, e.g. from the
  /// library's "search the full text" entry.
  final String? initialQuery;

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _ctrl = TextEditingController();
  Timer? _debounce;
  String _query = '';
  List<SearchHit>? _hits;
  bool _loading = false;
  bool _offline = false;

  @override
  void initState() {
    super.initState();
    final q = widget.initialQuery;
    if (q != null && q.isNotEmpty) {
      _ctrl.text = q;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _changed(q);
      });
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  void _changed(String v) {
    setState(() => _query = v.trim());
    _debounce?.cancel();
    if (_query.length < 3) {
      setState(() => _hits = null);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 350), () async {
      final q = _query;
      setState(() => _loading = true);
      try {
        final hits = await ref.read(syncProvider.notifier).search(q);
        if (mounted && q == _query) {
          setState(() {
            _hits = hits;
            _offline = false;
          });
        }
      } on ApiException {
        if (mounted) setState(() => _offline = true);
      } finally {
        if (mounted) setState(() => _loading = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = t.colors;
    final items = ref.watch(libraryProvider).value ?? const <LibraryItem>[];
    final signedIn = ref.watch(syncProvider.select((s) => s.signedIn));
    final l = context.l10n;
    final q = _query.toLowerCase();
    final byId = {for (final i in items) i.book.id: i};
    final titleHits = q.isEmpty
        ? const <LibraryItem>[]
        : items.where((i) {
            final b = i.book;
            return b.title.toLowerCase().contains(q) ||
                (b.author ?? '').toLowerCase().contains(q) ||
                (b.siteName ?? '').toLowerCase().contains(q) ||
                b.subjects.any((s) => s.toLowerCase().contains(q)) ||
                (b.description ?? '').toLowerCase().contains(q);
          }).toList();
    final textHits = [
      for (final h in _hits ?? const <SearchHit>[])
        if (byId.containsKey(h.bookId)) h,
    ];

    Widget header(String text) => Padding(
      padding: EdgeInsets.fromLTRB(0, t.space.xl, 0, t.space.sm),
      child: Text(text.toUpperCase(), style: t.text.overline.copyWith(color: c.onCanvasMuted)),
    );

    return Scaffold(
      backgroundColor: c.canvasBottom,
      body: CanvasBackground(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(t.space.sm, t.space.sm, t.space.gutter, 0),
                child: Row(
                  children: [
                    IconBtn(
                      icon: LucideIcons.chevronLeft,
                      label: l.commonBack,
                      onTap: () => context.canPop() ? context.pop() : context.go('/'),
                    ),
                    SizedBox(width: t.space.xs),
                    Expanded(
                      child: Hero(
                        tag: 'search',
                        child: Material(
                          type: MaterialType.transparency,
                          child: TextField(
                            controller: _ctrl,
                            autofocus: true,
                            onChanged: _changed,
                            textInputAction: TextInputAction.search,
                            decoration: InputDecoration(
                              hintText: signedIn ? l.searchHintFullText : l.searchHint,
                              prefixIcon: Icon(LucideIcons.search, color: c.onSurfaceMuted),
                              suffixIcon: _loading
                                  ? Padding(
                                      padding: EdgeInsets.all(t.space.md),
                                      child: SizedBox.square(
                                        dimension: 16,
                                        child: CircularProgressIndicator(strokeWidth: 2, color: c.onSurfaceMuted),
                                      ),
                                    )
                                  : null,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: q.isEmpty
                    ? EmptyState(
                        icon: LucideIcons.search,
                        title: l.commonSearch,
                        message: signedIn ? l.searchIntroFullText : l.searchIntro,
                      )
                    : ListView(
                        padding: EdgeInsets.symmetric(horizontal: t.space.gutter, vertical: t.space.sm),
                        children: [
                          if (titleHits.isNotEmpty) header(l.searchTitles),
                          for (final i in titleHits) _TitleRow(item: i),
                          if (textHits.isNotEmpty) header(l.searchInText),
                          for (final h in textHits) _TextHitRow(hit: h, item: byId[h.bookId]!),
                          if (_offline)
                            Padding(
                              padding: EdgeInsets.only(top: t.space.xl),
                              child: Text(l.searchOffline, style: t.text.caption.copyWith(color: c.onCanvasMuted)),
                            ),
                          if (titleHits.isEmpty && textHits.isEmpty && !_loading)
                            Padding(
                              padding: EdgeInsets.only(top: t.space.xxl),
                              child: Text(
                                l.commonNoResults,
                                textAlign: TextAlign.center,
                                style: t.text.body.copyWith(color: c.onCanvasMuted),
                              ),
                            ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TitleRow extends StatelessWidget {
  const _TitleRow({required this.item});

  final LibraryItem item;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = t.colors;
    final b = item.book;
    return Pressable(
      onTap: () => context.push('/read/${b.id}'),
      radius: t.shape.controlRadius,
      semanticLabel: b.title,
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: t.space.sm),
        child: Row(
          children: [
            Cover(book: b, width: 40, height: 60),
            SizedBox(width: t.space.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    b.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: t.text.label.copyWith(color: c.onCanvas),
                  ),
                  if (b.author != null)
                    Text(
                      b.author!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.text.caption.copyWith(color: c.onCanvasMuted),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TextHitRow extends StatelessWidget {
  const _TextHitRow({required this.hit, required this.item});

  final SearchHit hit;
  final LibraryItem item;

  /// Renders `[[match]]` markers as emphasised spans.
  List<TextSpan> _spans(String snippet, TextStyle base, TextStyle match) {
    final out = <TextSpan>[];
    final re = RegExp(r'\[\[(.*?)\]\]');
    var last = 0;
    for (final m in re.allMatches(snippet)) {
      if (m.start > last) out.add(TextSpan(text: snippet.substring(last, m.start), style: base));
      out.add(TextSpan(text: m.group(1), style: match));
      last = m.end;
    }
    if (last < snippet.length) out.add(TextSpan(text: snippet.substring(last), style: base));
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = t.colors;
    final b = item.book;
    final l = context.l10n;
    final where = hit.page != null
        ? l.commonPage(hit.page!)
        : (hit.section != null && b.format != BookFormat.txt ? l.searchSection(hit.section! + 1) : null);
    return Pressable(
      onTap: () {
        final loc = hit.page != null ? Locator(page: hit.page) : Locator(section: hit.section ?? 0, offset: 0);
        unawaited(context.push('/read/${b.id}', extra: loc));
      },
      radius: t.shape.cardRadius,
      semanticLabel: [b.title, ?where].join(', '),
      child: Container(
        margin: EdgeInsets.only(bottom: t.space.sm),
        padding: EdgeInsets.all(t.space.lg),
        decoration: t.depth.decoration(color: c.surface, radius: t.shape.cardRadius, level: 1),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              [b.title, ?where].join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.text.caption.copyWith(color: c.onSurfaceMuted),
            ),
            SizedBox(height: t.space.xs),
            Text.rich(
              TextSpan(
                children: _spans(
                  hit.snippet,
                  t.text.body.copyWith(color: c.onSurface),
                  t.text.bodyStrong.copyWith(color: c.onSurface, backgroundColor: c.selection),
                ),
              ),
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}

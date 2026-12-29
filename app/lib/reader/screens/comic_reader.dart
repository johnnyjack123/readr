import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/providers.dart';
import '../../app/repositories.dart';
import '../../core/design/tokens.dart';
import '../../core/util/format.dart';
import '../../core/widgets/widgets.dart';
import '../../data/models/models.dart';
import '../../l10n/l10n.dart';
import '../document/zip_access.dart';
import '../widgets/reader_chrome.dart';
import 'reading_session.dart';

/// Image-based reader for CBZ comics with zoom, manga (right-to-left) mode
/// and two-page spreads on wide screens.
class ComicReader extends ConsumerStatefulWidget {
  const ComicReader({
    super.key,
    required this.book,
    required this.zip,
    required this.pages,
    required this.initialPage,
    required this.onClose,
  });

  final Book book;
  final ZipAccess zip;
  final List<String> pages;
  final int initialPage;
  final VoidCallback onClose;

  @override
  ConsumerState<ComicReader> createState() => _ComicReaderState();
}

class _ComicReaderState extends ConsumerState<ComicReader> {
  late int _page = widget.initialPage.clamp(1, widget.pages.length);
  late final PageController _pc;
  late final SessionTracker _session;
  // Shown on open so the way back and the tools are visible; the first page
  // turn tucks it away.
  bool _chrome = true;
  bool _autoHide = true;
  bool _rtl = false;
  bool _spread = false;
  Timer? _save;

  int get _count => widget.pages.length;
  double get _percent => _count <= 1 ? 1 : (_page - 1) / (_count - 1);

  /// Read once up front: saving on dispose must not touch `ref`, which
  /// Riverpod forbids once the widget is unmounting.
  late final ReadingRepo _repo;

  @override
  void initState() {
    super.initState();
    _repo = ref.read(readingRepoProvider);
    final hash = widget.book.readableHash!;
    _rtl = ref.read(servicesProvider).db.cacheGet(hash, 'comic.rtl') == '1';
    _pc = PageController(initialPage: _page - 1);
    _session = SessionTracker(_repo, widget.book.id, () => _percent);
  }

  @override
  void dispose() {
    _save?.cancel();
    _saveProgress();
    _session.end(_percent);
    _pc.dispose();
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    super.dispose();
  }

  void _saveProgress() => _repo.saveProgress(
    widget.book.id,
    Locator(page: _page),
    percent: _percent,
    page: _page,
    pageCount: _count,
  );

  int _indexToPage(int i) => _spread ? i * 2 + 1 : i + 1;
  int _pageToIndex(int p) => _spread ? (p - 1) ~/ 2 : p - 1;

  void _setChrome(bool v) {
    setState(() => _chrome = v);
    unawaited(SystemChrome.setEnabledSystemUIMode(v ? SystemUiMode.edgeToEdge : SystemUiMode.immersiveSticky));
  }

  void _onIndex(int i) {
    _page = _indexToPage(i).clamp(1, _count);
    if (_autoHide) {
      _autoHide = false;
      if (_chrome) _setChrome(false);
    }
    _session.pageTurned();
    _save?.cancel();
    _save = Timer(const Duration(seconds: 1), _saveProgress);
    setState(() {});
  }

  void _turn(int dir) {
    final m = context.motion;
    unawaited(_pc.animateToPage((_pc.page ?? 0).round() + dir, duration: m.page, curve: m.standard));
  }

  Widget _image(int pageNo, BoxFit fit) {
    if (pageNo < 1 || pageNo > _count) return const SizedBox();
    return _ComicImage(key: ValueKey(pageNo), zip: widget.zip, name: widget.pages[pageNo - 1], fit: fit);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = t.colors;
    final l = context.l10n;
    final size = MediaQuery.sizeOf(context);
    final spread = size.width > size.height * 1.2 && size.width > 800;
    if (spread != _spread) {
      final keep = _page;
      _spread = spread;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_pc.hasClients) _pc.jumpToPage(_pageToIndex(keep));
      });
    }
    final itemCount = _spread ? (_count + 1) ~/ 2 : _count;
    final marks = ref.watch(bookmarksProvider(widget.book.id)).value ?? const [];
    final here = marks.where((m) => m.locator.page == _page).firstOrNull;
    final pinned = ReaderChrome.pinnedFor(context);
    final inset = pinned ? ReaderChrome.reserve(context) : 0.0;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => _turn(_rtl ? -1 : 1),
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _turn(_rtl ? 1 : -1),
        const SingleActivator(LogicalKeyboardKey.escape): widget.onClose,
      },
      child: Focus(
        autofocus: true,
        child: GlassStage(
          child: Stack(
            children: [
              Positioned.fill(
                child: GlassBackdrop(
                  child: ColoredBox(
                    color: c.canvasBottom,
                    child: Padding(
                      padding: EdgeInsets.only(top: inset),
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapUp: (d) {
                          final x = d.localPosition.dx / size.width;
                          if (x < 0.25) {
                            _turn(_rtl ? 1 : -1);
                          } else if (x > 0.75) {
                            _turn(_rtl ? -1 : 1);
                          } else {
                            _setChrome(!_chrome);
                          }
                        },
                        child: PageView.builder(
                          controller: _pc,
                          reverse: _rtl,
                          itemCount: itemCount,
                          onPageChanged: _onIndex,
                          itemBuilder: (context, i) {
                            final first = _indexToPage(i);
                            final child = _spread
                                ? Row(
                                    textDirection: _rtl ? TextDirection.rtl : TextDirection.ltr,
                                    children: [
                                      Expanded(
                                        child: Align(
                                          alignment: _rtl ? Alignment.centerLeft : Alignment.centerRight,
                                          child: _image(first, BoxFit.contain),
                                        ),
                                      ),
                                      Expanded(
                                        child: Align(
                                          alignment: _rtl ? Alignment.centerRight : Alignment.centerLeft,
                                          child: _image(first + 1, BoxFit.contain),
                                        ),
                                      ),
                                    ],
                                  )
                                : _image(first, BoxFit.contain);
                            return InteractiveViewer(maxScale: 4, child: Center(child: child));
                          },
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              ReaderChrome(
                visible: _chrome,
                pinned: pinned,
                title: widget.book.title,
                subtitle: l.commonPageOf(_page, _count),
                onBack: widget.onClose,
                actions: [
                  IconBtn(
                    icon: _rtl ? LucideIcons.arrowLeftToLine : LucideIcons.arrowRightToLine,
                    label: _rtl ? l.readerDirectionRtl : l.readerDirectionLtr,
                    color: c.onChrome,
                    onTap: () {
                      setState(() => _rtl = !_rtl);
                      ref.read(servicesProvider).db.cacheSet(widget.book.readableHash!, 'comic.rtl', _rtl ? '1' : '0');
                    },
                  ),
                  IconBtn(
                    icon: here != null ? LucideIcons.bookmarkCheck : LucideIcons.bookmark,
                    label: l.readerBookmark,
                    color: c.onChrome,
                    active: here != null,
                    activeColor: c.onChrome,
                    onTap: () {
                      final repo = _repo;
                      if (here != null) {
                        repo.removeBookmark(here.id);
                      } else {
                        repo.addBookmark(
                          widget.book.id,
                          Locator(page: _page),
                          percent: _percent,
                          page: _page,
                        );
                      }
                    },
                  ),
                ],
                bottom: ReaderScrubber(
                  percent: _percent,
                  label: '${l.commonPageOf(_page, _count)} · ${Fmt.percent(_percent)}',
                  preview: (v) => l.commonPage((v * (_count - 1)).round() + 1),
                  onSeek: (v) => _pc.jumpToPage(_pageToIndex((v * (_count - 1)).round() + 1)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ComicImage extends StatefulWidget {
  const _ComicImage({super.key, required this.zip, required this.name, required this.fit});

  final ZipAccess zip;
  final String name;
  final BoxFit fit;

  @override
  State<_ComicImage> createState() => _ComicImageState();
}

class _ComicImageState extends State<_ComicImage> {
  Uint8List? _bytes;

  @override
  void initState() {
    super.initState();
    // Decompress after the first frame so swiping stays smooth.
    Future<void>.delayed(Duration.zero, () {
      if (!mounted) return;
      setState(() => _bytes = widget.zip.read(widget.name));
    });
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    if (bytes == null) return const SizedBox.expand();
    final size = MediaQuery.sizeOf(context);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return Image.memory(
      bytes,
      fit: widget.fit,
      // Decode at roughly 2x screen height: sharp when zoomed, far below
      // the full scan resolution in memory.
      cacheHeight: (size.height * dpr * 2).round(),
      gaplessPlayback: true,
      filterQuality: FilterQuality.medium,
    );
  }
}

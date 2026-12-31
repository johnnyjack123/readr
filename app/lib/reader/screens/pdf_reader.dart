import 'dart:async';
import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart' show cupertinoTextSelectionHandleControls;
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../app/providers.dart';
import '../../app/transitions.dart';
import '../../app/repositories.dart';
import '../../core/design/tokens.dart';
import '../../core/util/format.dart';
import '../../core/widgets/widgets.dart';
import '../../data/models/models.dart';
import '../../l10n/l10n.dart';
import '../annotate/annotation_tools.dart';
import '../annotate/page_text.dart';
import '../document/pdf_copy_text.dart';
import '../document/pdf_reflow.dart';
import '../engine/reader_style.dart';
import '../widgets/pdf_context_menu.dart';
import '../widgets/reader_chrome.dart';
import 'reading_session.dart';
import 'reflow_reader.dart';
import '../../core/util/haptics.dart';

/// Inverts luminance but keeps hues (CSS `invert(1) hue-rotate(180deg)`), so
/// scanned pages turn dark without turning blue photos orange.
const _smartInvert = ColorFilter.matrix([
  0.574, -1.43, -0.144, 0, 255, //
  -0.426, -0.43, -0.144, 0, 255,
  -0.426, -1.43, 0.856, 0, 255,
  0, 0, 0, 1, 0,
]);

/// [_smartInvert] is its own inverse, so a colour put through it once shows
/// as itself inside the inverted viewer.
Color _throughSmartInvert(Color c) {
  final r = c.r * 255;
  final g = c.g * 255;
  final b = c.b * 255;
  double ch(double v) => (v / 255).clamp(0.0, 1.0);
  return Color.from(
    alpha: c.a,
    red: ch(0.574 * r - 1.43 * g - 0.144 * b + 255),
    green: ch(-0.426 * r - 0.43 * g - 0.144 * b + 255),
    blue: ch(-0.426 * r - 1.43 * g + 0.856 * b + 255),
  );
}

/// A text selection handle as the platform draws it, in a finger-sized box
/// whose corner touching the text is the handle's tip: top right for the
/// start, top left for the end.
class _SelectionHandle extends StatelessWidget {
  const _SelectionHandle({required this.start, required this.lineHeight, required this.color});

  final bool start;
  final double lineHeight;
  final Color color;

  static const extent = kMinInteractiveDimension;

  @override
  Widget build(BuildContext context) {
    final controls = switch (Theme.of(context).platform) {
      TargetPlatform.iOS || TargetPlatform.macOS => cupertinoTextSelectionHandleControls,
      _ => materialTextSelectionHandleControls,
    };
    final type = start ? TextSelectionHandleType.left : TextSelectionHandleType.right;
    final size = controls.getHandleSize(lineHeight);
    final anchor = controls.getHandleAnchor(type, lineHeight);
    // The tip (the anchor) goes to the box's corner at the text.
    final tip = start ? const Offset(extent, 0) : Offset.zero;
    // The whole box takes the touch, not just the drawn drop.
    return SizedBox.square(
      dimension: extent,
      child: ColoredBox(
        color: const Color(0x00000000),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: tip.dx - anchor.dx,
              top: tip.dy - anchor.dy,
              width: size.width,
              height: size.height,
              child: TextSelectionTheme(
                data: TextSelectionTheme.of(context).copyWith(selectionHandleColor: color),
                child: controls.buildHandle(context, type, lineHeight),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A PDF page as a bookmark preview, on the page's own white paper.
Widget pdfPagePreview(PdfDocument doc, int page) => PdfPageView(
  document: doc,
  pageNumber: page.clamp(1, doc.pages.length),
  maximumDpi: 96,
  decoration: const BoxDecoration(color: Colors.white),
);

/// PDF reader with original-layout and reflow views of the same document.
class PdfReaderScreen extends ConsumerStatefulWidget {
  const PdfReaderScreen({
    super.key,
    required this.book,
    required this.document,
    required this.initialPage,
    required this.onClose,
    this.textLayer,
  });

  final Book book;
  final PdfDocument document;
  final int initialPage;
  final VoidCallback onClose;
  final TextLayer? textLayer;

  @override
  ConsumerState<PdfReaderScreen> createState() => _PdfReaderScreenState();
}

class _PdfReaderScreenState extends ConsumerState<PdfReaderScreen> {
  final _ctrl = PdfViewerController();
  late final PdfDocumentRef _ref = PdfDocumentRefDirect(widget.document, autoDispose: false);
  late int _page = widget.initialPage.clamp(1, widget.document.pages.length);
  bool _reflow = false;
  bool _decided = false;
  PdfReflowSource? _reflowSource;
  // Shown on open so the way back and the tools are visible; the first page
  // turn tucks it away.
  bool _chrome = true;
  bool _autoHide = true;
  SessionTracker? _session;
  Timer? _save;

  // Annotation mode.
  InkTool? _tool;
  final _toolColors = <InkTool, Color>{};
  final _live = ValueNotifier<LiveStroke?>(null);
  final _pageTexts = <int, Future<PageText>>{};

  /// Read once up front: saving on dispose must not touch `ref`, which
  /// Riverpod forbids once the widget is unmounting.
  late final ReadingRepo _repo;
  late final _history = AnnotationHistory(_repo);
  List<Annotation> _annotations = const [];
  int? _activePointer;
  final _resolved = <String, List<Rect>>{};

  // Find in document; the searcher needs a ready viewer, so it comes later.
  PdfTextSearcher? _searcher;
  bool _searchOpen = false;
  final _searchText = TextEditingController();
  final _searchFocus = FocusNode();
  int _searchShown = -1;

  /// The reader's keys take focus back when the search closes.
  final _keys = FocusNode(debugLabel: 'pdf reader');

  List<Rect> _rectsOf(Annotation a) =>
      a.points.isNotEmpty ? AnnotationPainter.rectsOf(a) : (_resolved[a.id] ?? const []);

  String get _prefKey => 'pdf.reflow';

  static const _margin = 10.0;

  /// Width of the page layout in PDF points, which the viewer fits to the
  /// window when it opens.
  late final double _layoutWidth = widget.document.pages.fold(0.0, (w, p) => math.max(w, p.width)) + 2 * _margin;

  int get _count => widget.document.pages.length;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_decided) {
      _decided = true;
      _repo = ref.read(readingRepoProvider);
      unawaited(_decideReflow());
    }
  }

  Future<void> _decideReflow() async {
    final s = ref.read(servicesProvider);
    final hash = widget.book.readableHash!;
    final pref = s.db.cacheGet(hash, _prefKey);
    final narrow = MediaQuery.sizeOf(context).width < 640;
    var reflow = pref == '1';
    var auto = false;
    if (pref == null && narrow && ref.read(settingsProvider).pdfAutoReflow) {
      final a = await analysePdf(widget.document, layer: widget.textLayer);
      reflow = a.hasText && a.multiColumn;
      auto = reflow;
    }
    if (reflow) await _enterReflow(remember: false);
    if (!mounted) return;
    if (!reflow) {
      _session = SessionTracker(_repo, widget.book.id, () => _percent);
    }
    setState(() {});
    if (auto) {
      toast(
        context,
        context.l10n.readerReflowedNotice,
        action: context.l10n.readerOriginal,
        onAction: () => _leaveReflow(_page),
      );
    }
  }

  Future<void> _enterReflow({bool remember = true}) async {
    _closeSearch();
    _searcher?.dispose();
    _searcher = null;
    _session?.end(_percent);
    _session = null;
    _reflowSource ??= await PdfReflowSource.open(widget.document, textLayer: widget.textLayer);
    if (remember) ref.read(servicesProvider).db.cacheSet(widget.book.readableHash!, _prefKey, '1');
    if (mounted) setState(() => _reflow = true);
  }

  void _leaveReflow(int page) {
    ref.read(servicesProvider).db.cacheSet(widget.book.readableHash!, _prefKey, '0');
    _page = page;
    _session = SessionTracker(_repo, widget.book.id, () => _percent);
    setState(() => _reflow = false);
  }

  double get _percent => _count <= 1 ? 1 : (_page - 1) / (_count - 1);

  void _pageChanged(int page) {
    if (page == _page) return;
    _page = page;
    if (_autoHide) {
      _autoHide = false;
      if (_chrome) _setChrome(false);
    }
    _session?.pageTurned();
    _save?.cancel();
    _save = Timer(const Duration(milliseconds: 1000), _saveProgress);
    if (page == _count) {
      final repo = ref.read(libraryRepoProvider);
      if (repo.book(widget.book.id)?.finishedAt == null) repo.setFinished(widget.book.id, true);
    }
    setState(() {});
  }

  void _saveProgress() => _repo.saveProgress(
    widget.book.id,
    Locator(page: _page),
    percent: _percent,
    page: _page,
    pageCount: _count,
  );

  @override
  void dispose() {
    _searcher?.dispose();
    _searchText.dispose();
    _searchFocus.dispose();
    _keys.dispose();
    _live.dispose();
    _save?.cancel();
    if (!_reflow) {
      _saveProgress();
      _session?.end(_percent);
    }
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    super.dispose();
  }

  void _setChrome(bool v) {
    setState(() => _chrome = v);
    unawaited(SystemChrome.setEnabledSystemUIMode(v ? SystemUiMode.edgeToEdge : SystemUiMode.immersiveSticky));
  }

  Bookmark? _bookmarkHere(List<Bookmark> marks) => marks.where((m) => m.locator.page == _page).firstOrNull;

  void _toggleBookmark(List<Bookmark> marks) {
    Haptics.medium();
    final here = _bookmarkHere(marks);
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
  }

  // ------------------------------------------------------- selection

  /// The selection's ends after the last tick of a handle drag.
  (int, int, int, int)? _tickedAt;

  /// The page and character index of both selection ends.
  (int, int, int, int)? _selectionEnds() {
    final range = _ctrl.textSelectionDelegate.textSelectionPointRange;
    if (range == null) return null;
    return (range.start.text.pageNumber, range.start.index, range.end.text.pageNumber, range.end.index);
  }

  /// Ticks once for every character a handle drag moves the selection by,
  /// like the platform's own text handles; pdfrx reports every pointer move.
  void _handleMoved() {
    final at = _selectionEnds();
    if (at == null || at == _tickedAt) return;
    _tickedAt = at;
    Haptics.selection();
  }

  // ------------------------------------------------------------ copy

  /// Copies the selected text as running text (see [flowingText]); pdfrx
  /// would copy every line of the page as a line.
  Future<void> _copySelection({bool clear = false}) async {
    final selection = _ctrl.textSelectionDelegate;
    if (!selection.hasSelectedText || !selection.isCopyAllowed) return;
    final pages = widget.document.pages;
    final ranges = await selection.getSelectedTextRanges();
    final text = flowingText(ranges, pageOf: (n) => n >= 1 && n <= pages.length ? pages[n - 1] : null);
    await Clipboard.setData(ClipboardData(text: text));
    if (clear && mounted) await selection.clearTextSelection();
  }

  // ------------------------------------------------------------ find

  void _openSearch() {
    if (_reflow || !_ctrl.isReady) return;
    _searcher ??= PdfTextSearcher(_ctrl)..addListener(_searchUpdated);
    if (!_searchOpen) setState(() => _searchOpen = true);
    _searchText.selection = TextSelection(baseOffset: 0, extentOffset: _searchText.text.length);
    _searchFocus.requestFocus();
  }

  void _closeSearch() {
    if (!_searchOpen) return;
    _searcher?.resetTextSearch();
    _matchTarget = null;
    setState(() => _searchOpen = false);
    _keys.requestFocus();
  }

  void _searchChanged(String text) {
    final q = text.trim();
    _matchTarget = null;
    if (q.isEmpty) {
      _searcher?.resetTextSearch();
    } else {
      _searcher?.startTextSearch(q, goToFirstMatch: false);
    }
  }

  /// Shows the first match on or after the current page as soon as the
  /// search finds one, instead of jumping back to the start.
  void _searchUpdated() {
    final s = _searcher;
    if (s == null || !mounted) return;
    if (s.currentIndex == null && s.matches.isNotEmpty && _searchShown != s.searchSession) {
      final next = s.matches.indexWhere((m) => m.pageNumber >= _page);
      if (next >= 0 || !s.isSearching) {
        _searchShown = s.searchSession;
        unawaited(_goToMatch(math.max(0, next)));
      }
    }
    setState(() {});
  }

  void _stepHit(int dir) {
    final s = _searcher;
    if (s == null || s.matches.isEmpty) return;
    final from = _matchTarget ?? s.currentIndex ?? (dir > 0 ? -1 : 0);
    unawaited(_goToMatch((from + dir) % s.matches.length));
    setState(() {});
  }

  /// Shows match [i] clear of the bars. pdfrx alone keeps a match just 50 px
  /// inside the viewport, which the pages share with the bars, so it would
  /// stop under them; once the match is clear, pdfrx has nothing left to move.
  Future<void> _goToMatch(int i) async {
    final s = _searcher!;
    setState(() => _matchTarget = i);
    final m = s.matches[i];
    final zoom = _ctrl.currentZoom;
    final r = _ctrl.calcRectForRectInsidePage(pageNumber: m.pageNumber, rect: m.bounds);
    const side = 50.0;
    final above = ReaderChrome.reserve(context) + _searchBarRoom;
    final below = ReaderChrome.reserveBottom(context, visible: true);
    final clear = Rect.fromLTRB(
      r.left - side / zoom,
      r.top - above / zoom,
      r.right + side / zoom,
      r.bottom + below / zoom,
    );
    if (!_ctrl.visibleRect.containsRect(clear)) {
      await _ctrl.ensureVisible(clear);
      if (!mounted || _searcher != s || _matchTarget != i) return;
    }
    await s.goToMatchOfIndex(i);
    if (_matchTarget == i && mounted) setState(() => _matchTarget = null);
  }

  /// The match being scrolled to, which the searcher only takes as its
  /// current one once it is in view; a quick second step goes on from here.
  int? _matchTarget;

  /// Height of the search bar and its gap below the top bar.
  static const _searchBarRoom = 64.0;

  Future<void> _openToc() async {
    final source = _reflowSource ?? await PdfReflowSource.open(widget.document);
    if (!mounted) return;
    unawaited(
      showReadrSheet<void>(
        context,
        (_) => TocSheet(
          bookId: widget.book.id,
          toc: source.toc,
          currentSection: _page - 1,
          onToc: (e) {
            Navigator.pop(context);
            unawaited(_ctrl.goToPage(pageNumber: e.section + 1));
          },
          onBookmark: (b) {
            Navigator.pop(context);
            unawaited(_ctrl.goToPage(pageNumber: b.locator.page ?? 1));
          },
          preview: (b) => pdfPagePreview(widget.document, b.locator.page ?? b.page ?? 1),
        ),
      ),
    );
  }

  // ------------------------------------------------------------ annotations

  /// Page and normalised position (0..1, top-left) under a viewer-local
  /// point, or null between pages.
  (PdfPage, Offset)? _pageAt(Offset local, {bool document = false}) {
    final hit = _ctrl.getPdfPageHitTestResult(local, useDocumentLayoutCoordinates: document);
    if (hit == null) return null;
    final pg = hit.page;
    return (pg, Offset(hit.offset.x / pg.width, 1 - hit.offset.y / pg.height));
  }

  Future<PageText> _textOf(PdfPage page) => _pageTexts.putIfAbsent(page.pageNumber, () => PageText.load(page));

  Color _colorFor(InkTool tool) {
    return _toolColors[tool] ?? AnnotationToolbar.paletteFor(tool).first;
  }

  double _widthFor(InkTool tool) => tool == InkTool.marker ? 0.022 : 0.0035;

  void _pointerDown(PointerDownEvent e) {
    final tool = _tool;
    if (tool == null || _activePointer != null) return;
    final at = _pageAt(e.localPosition);
    if (at == null) return;
    _activePointer = e.pointer;
    final (page, p) = at;
    if (tool == InkTool.eraser) {
      _live.value = LiveStroke(page.pageNumber, tool, _colorFor(InkTool.pen), 0);
      _eraseAt(page.pageNumber, p);
      return;
    }
    if (tool == InkTool.textbox) return;
    _live.value = LiveStroke(page.pageNumber, tool, _colorFor(tool), _widthFor(tool))..points.add(p);
  }

  void _pointerMove(PointerMoveEvent e) {
    final l = _live.value;
    if (e.pointer != _activePointer || l == null) return;
    final at = _pageAt(e.localPosition);
    if (at == null || at.$1.pageNumber != l.page) return;
    if (l.tool == InkTool.eraser) {
      _eraseAt(l.page, at.$2);
      return;
    }
    l.points.add(at.$2);
    // Same object, new notification: repaint without a widget rebuild.
    _live.value = null;
    _live.value = l;
  }

  Future<void> _pointerUp(PointerUpEvent e) async {
    if (e.pointer != _activePointer) return;
    _activePointer = null;
    final tool = _tool;
    if (tool == InkTool.textbox) {
      final at = _pageAt(e.localPosition);
      if (at != null) await _textboxAt(at.$1, at.$2);
      return;
    }
    final l = _live.value;
    _live.value = null;
    if (l == null || l.tool == InkTool.eraser || l.points.isEmpty) return;
    final repo = _repo;
    final base = <String, Object?>{
      'locator': {'page': l.page},
      'page': l.page,
      'color': colorToHex(l.color),
    };
    if (l.tool == InkTool.marker) {
      final page = widget.document.pages[l.page - 1];
      final snapped = (await _textOf(page)).snap(l.points);
      if (snapped != null) {
        Haptics.light();
        _history.added(
          repo.addAnnotation(widget.book.id, {
            ...base,
            'kind': AnnotationKind.highlight.name,
            'tool': 'marker',
            'locator': {'page': l.page, 'quote': snapped.text},
            'points': [
              for (final r in snapped.rects) ...[r.left, r.top, r.width, r.height].map(_round),
            ],
          }),
        );
        return;
      }
    }
    _history.added(
      repo.addAnnotation(widget.book.id, {
        ...base,
        'kind': AnnotationKind.ink.name,
        'tool': l.tool == InkTool.marker ? 'marker' : 'pen',
        'width': l.width,
        'points': [
          for (final p in l.points) ...[_round(p.dx), _round(p.dy)],
        ],
      }),
    );
  }

  static double _round(double v) => (v * 10000).roundToDouble() / 10000;

  void _eraseAt(int page, Offset p) {
    final hit = hitAnnotation(_annotations.where((a) => a.page == page), p, rectsFor: _rectsOf);
    if (hit == null) return;
    Haptics.selection();
    _repo.deleteAnnotation(hit.id);
    _history.deleted(hit.id);
  }

  Future<void> _textboxAt(PdfPage page, Offset p) async {
    final existing = hitAnnotation(
      _annotations.where((a) => a.page == page.pageNumber && a.kind == AnnotationKind.textbox),
      p,
    );
    if (existing != null) return _editTextbox(existing);
    final text = await editTextbox(context);
    if (text == null || text.trim().isEmpty) return;
    _history.added(
      _repo.addAnnotation(widget.book.id, {
        'kind': AnnotationKind.textbox.name,
        'locator': {'page': page.pageNumber},
        'page': page.pageNumber,
        'color': colorToHex(_colorFor(InkTool.textbox)),
        'rect': [_round(p.dx), _round(p.dy), 0.3, 0.05],
        'fontSize': 0.022,
        'text': text.trim(),
      }),
    );
  }

  Future<void> _editTextbox(Annotation a) async {
    final text = await editTextbox(context, initial: a.text ?? '');
    if (text == null) return;
    final repo = _repo;
    if (text.trim().isEmpty) {
      repo.deleteAnnotation(a.id);
      _history.deleted(a.id);
    } else {
      repo.updateAnnotation(a.id, {'text': text.trim()});
    }
  }

  /// Taps on existing marks open their actions; anything else toggles chrome.
  bool _onTap(PdfViewerGeneralTapHandlerDetails details) {
    final at = _pageAt(details.documentPosition, document: true);
    if (at != null) {
      final hit = hitAnnotation(
        _annotations.where((a) => a.page == at.$1.pageNumber),
        at.$2,
        tolerance: 0.008,
        rectsFor: _rectsOf,
      );
      if (hit != null) {
        if (hit.kind == AnnotationKind.textbox) {
          unawaited(_editTextbox(hit));
        } else {
          unawaited(
            showHighlightActions(
              context,
              annotation: hit,
              repo: _repo,
              palette: DocumentInks.highlighters,
              history: _history,
            ),
          );
        }
        return true;
      }
    }
    _setChrome(!_chrome);
    return true;
  }

  // The bar stays as it is, so the pen in it shows that annotating is on.
  void _setTool(InkTool? tool) => setState(() => _tool = tool);

  List<Widget> _pageOverlay(BuildContext context, Rect pageRect, PdfPage page, bool dark) {
    final items = _annotations.where((a) => a.page == page.pageNumber).toList();
    final unresolved = [
      for (final a in items)
        if (a.kind == AnnotationKind.highlight && a.points.isEmpty && a.quote != null && !_resolved.containsKey(a.id))
          a,
    ];
    if (unresolved.isNotEmpty) {
      unawaited(
        _textOf(page).then((text) {
          if (!mounted) return;
          setState(() {
            for (final a in unresolved) {
              _resolved[a.id] = text.findQuote(a.quote!) ?? const [];
            }
          });
        }),
      );
    }
    final hasLive = _live.value?.page == page.pageNumber;
    if (items.isEmpty && !hasLive && _tool == null) return const [];
    final size = pageRect.size;
    Widget layer = Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: CustomPaint(
              painter: AnnotationPainter(items: items, live: _live, page: page.pageNumber, rectsFor: _rectsOf),
            ),
          ),
        ),
        for (final a in items)
          if (a.kind == AnnotationKind.textbox)
            TextboxView(
              annotation: a,
              pageSize: size,
              onTap: _tool == null || _tool == InkTool.textbox ? () => _editTextbox(a) : null,
            ),
      ],
    );
    // The whole viewer is inverted in night mode; inverting the marks again
    // keeps their colours (the matrix is its own inverse up to rounding).
    if (dark) layer = ColorFiltered(colorFilter: _smartInvert, child: layer);
    return [Positioned.fill(child: layer)];
  }

  @override
  Widget build(BuildContext context) {
    if (!_decided) return const SizedBox();
    final t = context.tokens;
    final c = t.colors;
    final settings = ref.watch(settingsProvider);
    final l = context.l10n;

    if (_reflow && _reflowSource != null) {
      return ReflowReader(
        key: const ValueKey('reflow'),
        book: widget.book,
        source: _reflowSource!,
        initial: Locator(page: _page),
        pageLocators: true,
        onClose: widget.onClose,
        onShowOriginal: _leaveReflow,
        bookmarkPreview: (b) => pdfPagePreview(widget.document, b.locator.page ?? b.page ?? 1),
        extraActions: [
          IconBtn(
            icon: LucideIcons.fileText,
            label: l.readerOriginalLayout,
            color: c.onChrome,
            onTap: () {
              final p = _repo.myProgress(widget.book.id)?.locator.page ?? _page;
              _leaveReflow(p);
            },
          ),
        ],
      );
    }

    final (paper, ink, _) = ReaderPalettes.of(settings.paper, c);
    final dark = ReaderPalettes.isDark(paper);
    final marks = ref.watch(bookmarksProvider(widget.book.id)).value ?? const [];
    final here = _bookmarkHere(marks) != null;
    _annotations = ref.watch(annotationsProvider(widget.book.id)).value ?? const [];
    final tool = _tool;

    final pinned = ReaderChrome.pinnedFor(context);
    final inset = pinned ? ReaderChrome.reserve(context) : 0.0;

    // A pinned top bar keeps its height free above the pages, but the pages
    // still scroll underneath it, so the glass has the page to refract. The
    // margin is in PDF points, converted at the fit-to-width zoom the viewer
    // opens with; page jumps keep it too.
    Widget viewerFor(double width) {
      Widget viewer = PdfViewer(
        _ref,
        controller: _ctrl,
        params: PdfViewerParams(
          backgroundColor: Color.lerp(paper, ink, 0.07)!,
          margin: _margin,
          boundaryMargin: inset > 0 && width > 0 ? EdgeInsets.only(top: inset * _layoutWidth / width) : null,
          pageDropShadow: dark ? null : BoxShadow(color: c.shadow, blurRadius: 10, offset: const Offset(0, 3)),
          // About six rendered pages at desktop size; pdfrx re-renders the
          // rest on demand.
          maxImageBytesCachedOnMemory: 24 * 1024 * 1024,
          // The platform's own selection handles instead of pdfrx's
          // triangles; both hang below the line like in a text field.
          textSelectionParams: PdfTextSelectionParams(
            buildSelectionHandle: (context, anchor, state) => _SelectionHandle(
              start: anchor.type == PdfTextSelectionAnchorType.a,
              lineHeight: anchor.rect.height * _ctrl.currentZoom,
              color: dark ? _throughSmartInvert(c.accent) : c.accent,
            ),
            calcSelectionHandleOffset: (context, anchor, state) => anchor.type == PdfTextSelectionAnchorType.a
                // pdfrx sets the start handle's bottom at the top of the line.
                ? Offset(0, anchor.rect.height * _ctrl.currentZoom + _SelectionHandle.extent)
                : Offset.zero,
            onSelectionHandlePanStart: (_) => _tickedAt = _selectionEnds(),
            onSelectionHandlePanUpdate: (_, _) => _handleMoved(),
          ),
          // The menu's copy button and Ctrl/Cmd+C copy running text, see
          // [_copySelection].
          buildContextMenu: (_, params) => pdfContextMenu(params, onCopy: () => unawaited(_copySelection(clear: true))),
          onKey: (params, key, isRealKeyPress) {
            final keys = HardwareKeyboard.instance;
            if (key != LogicalKeyboardKey.keyC || !(keys.isControlPressed || keys.isMetaPressed)) return null;
            unawaited(_copySelection());
            return true;
          },
          matchTextColor: c.accent.withValues(alpha: 0.22),
          activeMatchTextColor: c.accent.withValues(alpha: 0.5),
          pagePaintCallbacks: [if (_searchOpen && _searcher != null) _searcher!.pageTextMatchPaintCallback],
          calculateInitialPageNumber: (_, _) => _page,
          onPageChanged: (n) {
            if (n != null) _pageChanged(n);
          },
          onGeneralTap: (context, controller, details) {
            if (details.type == PdfViewerGeneralTapType.longPress &&
                _tool == null &&
                details.tapOn == PdfViewerPart.nonSelectedText) {
              // pdfrx selects the word under the finger next.
              Haptics.selection();
            }
            if (details.type != PdfViewerGeneralTapType.tap || _tool != null) return false;
            // Let the viewer clear a text selection; the tap does nothing else.
            if (controller.textSelectionDelegate.hasSelectedText) return false;
            return _onTap(details);
          },
          pageOverlaysBuilder: (context, rect, page) => _pageOverlay(context, rect, page, dark),
          loadingBannerBuilder: (context, done, total) => Center(child: CircularProgressIndicator(color: c.accent)),
        ),
      );
      if (dark) viewer = ColorFiltered(colorFilter: _smartInvert, child: viewer);
      return viewer;
    }

    // A swipe to the right goes back only while the page fits the width:
    // zoomed in, it pans; tools draw; a selection's handles drag.
    return SwipeBackGuard(
      allow: () =>
          _tool == null &&
          (!_ctrl.isReady ||
              (!_ctrl.textSelectionDelegate.hasSelectedText &&
                  _ctrl.documentSize.width * _ctrl.currentZoom <= _ctrl.viewSize.width + 2)),
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () {
            if (_searchOpen) {
              _closeSearch();
            } else if (_tool != null) {
              _setTool(null);
            } else {
              widget.onClose();
            }
          },
          const SingleActivator(LogicalKeyboardKey.keyF, control: true): _openSearch,
          const SingleActivator(LogicalKeyboardKey.keyF, meta: true): _openSearch,
          const SingleActivator(LogicalKeyboardKey.keyZ, control: true): () => setState(_history.undo),
          const SingleActivator(LogicalKeyboardKey.keyY, control: true): () => setState(_history.redo),
        },
        child: Focus(
          autofocus: true,
          focusNode: _keys,
          child: GlassStage(
            child: ColoredBox(
              color: paper,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: GlassBackdrop(
                      child: ColoredBox(
                        color: Color.lerp(paper, ink, 0.07)!,
                        child: LayoutBuilder(builder: (context, box) => viewerFor(box.maxWidth)),
                      ),
                    ),
                  ),
                  // While a tool is active, single-pointer input draws instead of
                  // scrolling; the wheel still turns pages.
                  if (tool != null)
                    Positioned.fill(
                      child: Listener(
                        behavior: HitTestBehavior.opaque,
                        onPointerDown: _pointerDown,
                        onPointerMove: _pointerMove,
                        onPointerUp: _pointerUp,
                        onPointerCancel: (_) {
                          _activePointer = null;
                          _live.value = null;
                        },
                        onPointerSignal: (e) {
                          if (e is PointerScrollEvent) {
                            unawaited(
                              _ctrl.goToPage(pageNumber: (_page + (e.scrollDelta.dy > 0 ? 1 : -1)).clamp(1, _count)),
                            );
                          }
                        },
                        child: MouseRegion(
                          cursor: tool == InkTool.textbox ? SystemMouseCursors.text : SystemMouseCursors.precise,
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
                      IconBtn(icon: LucideIcons.search, label: l.readerSearch, color: c.onChrome, onTap: _openSearch),
                      IconBtn(
                        icon: LucideIcons.penLine,
                        label: l.readerAnnotate,
                        color: c.onChrome,
                        active: tool != null,
                        activeColor: c.onAccent,
                        activeBackground: c.accent,
                        onTap: () => _setTool(tool == null ? InkTool.marker : null),
                      ),
                      IconBtn(
                        icon: LucideIcons.wrapText,
                        label: l.readerReflow,
                        color: c.onChrome,
                        onTap: () async {
                          final hasText = (await analysePdf(widget.document, layer: widget.textLayer)).hasText;
                          if (!context.mounted) return;
                          if (!hasText) {
                            toast(context, l.readerNoTextLayer);
                            return;
                          }
                          _saveProgress();
                          await _enterReflow();
                        },
                      ),
                      IconBtn(icon: LucideIcons.listTree, label: l.readerContents, color: c.onChrome, onTap: _openToc),
                      IconBtn(
                        icon: LucideIcons.sunMoon,
                        label: l.readerPaper,
                        color: c.onChrome,
                        onTap: () => showReadrSheet<void>(context, (_) => const ReaderSettingsSheet(reflowable: false)),
                      ),
                      IconBtn(
                        icon: here ? LucideIcons.bookmarkCheck : LucideIcons.bookmark,
                        label: here ? l.readerBookmarkRemove : l.readerBookmarkAdd,
                        color: c.onChrome,
                        active: here,
                        activeColor: c.onChrome,
                        onTap: () => _toggleBookmark(marks),
                      ),
                    ],
                    bottom: ReaderScrubber(
                      percent: _percent,
                      label: '${l.commonPageOf(_page, _count)} · ${Fmt.percent(_percent)}',
                      preview: (v) => l.commonPage((v * (_count - 1)).round() + 1),
                      onSeek: (v) => _ctrl.goToPage(pageNumber: (v * (_count - 1)).round() + 1),
                    ),
                  ),
                  Positioned.fill(
                    child: FloatingPanel(
                      visible: tool != null,
                      margin: EdgeInsets.fromLTRB(
                        t.space.md,
                        ReaderChrome.reserve(context),
                        t.space.md,
                        ReaderChrome.reserveBottom(context, visible: _chrome),
                      ),
                      builder: (context, grip) => FittedBox(
                        child: AnnotationToolbar(
                          grip: grip,
                          tool: tool ?? InkTool.marker,
                          color: _colorFor(tool ?? InkTool.marker),
                          onTool: _setTool,
                          onColor: (col) => setState(() => _toolColors[tool ?? InkTool.marker] = col),
                          onUndo: _history.canUndo ? () => setState(_history.undo) : null,
                          onRedo: _history.canRedo ? () => setState(_history.redo) : null,
                          onDone: () => _setTool(null),
                        ),
                      ),
                    ),
                  ),
                  if (_searchOpen)
                    Positioned(
                      top: pinned || _chrome
                          ? ReaderChrome.reserve(context)
                          : MediaQuery.paddingOf(context).top + t.space.sm,
                      left: t.space.md,
                      right: t.space.md,
                      child: Align(
                        alignment: Alignment.topRight,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 520),
                          child: ReaderSearchBar(
                            controller: _searchText,
                            focusNode: _searchFocus,
                            onChanged: _searchChanged,
                            onNext: () => _stepHit(1),
                            onPrevious: () => _stepHit(-1),
                            onClose: _closeSearch,
                            current: _matchTarget ?? _searcher?.currentIndex,
                            total: _searcher?.matches.length ?? 0,
                            searching: _searcher?.isSearching ?? false,
                          ),
                        ),
                      ),
                    ),
                  Positioned(
                    top: inset,
                    right: 24,
                    child: ClipRect(
                      child: IgnorePointer(
                        child: AnimatedSlide(
                          duration: context.motion.medium,
                          curve: context.motion.emphasized,
                          offset: here ? Offset.zero : const Offset(0, -1.2),
                          child: Icon(Icons.bookmark_rounded, size: 40, color: c.accent),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

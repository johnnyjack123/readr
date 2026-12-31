import 'dart:async';
import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart' show cupertinoTextSelectionHandleControls;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/providers.dart';
import '../../app/transitions.dart';
import '../../app/repositories.dart';
import '../../app/settings.dart';
import '../../core/design/tokens.dart';
import '../../core/util/format.dart';
import '../../core/widgets/widgets.dart';
import '../../data/models/models.dart';
import '../../l10n/l10n.dart';
import '../annotate/annotation_tools.dart';
import '../document/doc_model.dart';
import '../engine/layout.dart';
import '../engine/reader_style.dart';
import '../widgets/page_content.dart';
import '../widgets/reader_chrome.dart';
import 'reading_session.dart';
import '../../core/util/haptics.dart';

/// Reader for everything reflowable: EPUB, articles, HTML, TXT, Markdown and
/// the reflow view of PDFs.
///
/// Only a window of three sections is laid out at any time; crossing into a
/// new section re-centres the window, which keeps memory flat for books of
/// any length.
class ReflowReader extends ConsumerStatefulWidget {
  const ReflowReader({
    super.key,
    required this.book,
    required this.source,
    required this.initial,
    required this.onClose,
    this.pageLocators = false,
    this.onShowOriginal,
    this.extraActions = const [],
    this.bookmarkPreview,
  });

  final Book book;
  final ReflowSource source;
  final Locator initial;
  final VoidCallback onClose;

  /// Save positions as `{page}` (PDF reflow) instead of `{section, offset}`.
  final bool pageLocators;
  final ValueChanged<int>? onShowOriginal;
  final List<Widget> extraActions;

  /// Preview for a bookmark in place of the reflowed page (the original PDF
  /// page, say).
  final Widget Function(Bookmark)? bookmarkPreview;

  @override
  ConsumerState<ReflowReader> createState() => _ReflowReaderState();
}

class _Pos {
  const _Pos(this.section, this.offset);

  final int section;
  final int offset;
}

class _ReflowReaderState extends ConsumerState<ReflowReader> {
  late final SessionTracker _session;

  // Shown on open so the way back and the tools are visible; the reader's
  // first own page turn or scroll tucks it away.
  bool _chrome = true;
  bool _autoHide = true;

  // Shared layout state.
  ReaderStyle? _style;
  Size? _viewport;
  EdgeInsets _padding = EdgeInsets.zero;
  String? _layoutKey;
  final _sections = <int, DocSection>{};
  final _imageSizes = <String, Size>{};
  late _Pos _pos;

  // Paged mode. A screen shows one page slice, or (continuous sources) the
  // end of one section and the start of the next.
  final _pages = <int, List<PageSlice>>{};
  List<List<(int, int)>> _flat = const [];

  /// Continuous sources: where each section's first page begins (0 on a
  /// fresh page) and where its last page ends. The chain starts fresh at
  /// [_anchor], the section the layout was built from.
  final _startY = <int, double>{};
  final _ends = <int, double>{};
  int _anchor = 0;
  PageController? _pager;
  Key _pagerKey = UniqueKey();
  int _windowCenter = -1;
  bool _rebasing = false;

  // Scroll mode.
  final _heights = <int, List<double>>{};
  ScrollController? _scroll;
  int _scrollCenter = -1;
  final _centerKey = GlobalKey();
  final _scrollSections = <int>[];

  bool _ready = false;
  Timer? _saveTimer;

  // Highlights and the text selection being made (section offsets).
  List<Annotation> _annotations = const [];
  (int, int, int)? _sel;
  int _selFrom = 0;
  int _selTo = 0;
  final _quoteRanges = <String, (int, int)?>{};

  /// The span the selecting drag covered (reader-local), which the selection
  /// bar keeps clear of while a finished selection waits for an action.
  Rect? _barAt;
  Offset _dragFrom = Offset.zero;
  Offset _dragAt = Offset.zero;

  /// The selection was made by touch, so it gets the platform's handles to
  /// widen or narrow it.
  bool _selByTouch = false;

  /// The handle being dragged, and how far the touch sits from the text
  /// position it moves (the handle hangs below the line).
  bool? _dragsEnd;
  Offset _handleGrab = Offset.zero;
  final _stackKey = GlobalKey();

  // Annotating: the marker turns drags into highlights, the eraser removes
  // highlights it touches. Null while reading.
  InkTool? _tool;
  Color _marker = DocumentInks.highlighters.first;

  /// Read once up front: saving on dispose must not touch `ref`, which
  /// Riverpod forbids once the widget is unmounting.
  late final ReadingRepo _repo;
  late final _history = AnnotationHistory(_repo);

  // Find in book: matches as (section, start, end), in reading order.
  bool _searchOpen = false;
  final _searchText = TextEditingController();
  final _searchFocus = FocusNode();

  /// The reader's own keys (page turns, shortcuts) take focus back when the
  /// search closes.
  final _keys = FocusNode(debugLabel: 'reader');

  /// Scroll mode: where the top of the view is in the book (0–1).
  final _scrollAt = ValueNotifier<double>(0);

  /// Scroll mode: room above the start of the book, so its title is clear
  /// of the top bar.
  double _startPad = 0;
  RegExp? _searchPattern;
  List<(int, int, int)> _hits = [];
  int? _hit;
  bool _searching = false;
  int _searchRun = 0;
  Timer? _searchDelay;

  /// Sections whose matches come from the text as shown, not from the
  /// quicker search text ([ReflowSource.searchSection]).
  final _hitsChecked = <int>{};

  ReaderMode get _mode => ref.read(settingsProvider).readerMode;

  @override
  void initState() {
    super.initState();
    _repo = ref.read(readingRepoProvider);
    final loc = widget.initial;
    if (widget.pageLocators && loc.page != null) {
      _pos = _Pos((loc.page! - 1).clamp(0, widget.source.sectionCount - 1), 0);
    } else {
      _pos = _Pos((loc.section ?? 0).clamp(0, math.max(0, widget.source.sectionCount - 1)), loc.offset ?? 0);
    }
    _session = SessionTracker(_repo, widget.book.id, () => _percent);
  }

  @override
  void dispose() {
    _searchRun++;
    _searchDelay?.cancel();
    _searchText.dispose();
    _searchFocus.dispose();
    _keys.dispose();
    _scrollAt.dispose();
    _saveTimer?.cancel();
    _saveProgress();
    _session.end(_percent);
    _pager?.dispose();
    _scroll?.dispose();
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    super.dispose();
  }

  double get _percent => widget.source.percentAt(_pos.section, _pos.offset);

  Locator get _locator =>
      widget.pageLocators ? Locator(page: _pos.section + 1) : Locator(section: _pos.section, offset: _pos.offset);

  void _saveProgress() {
    _repo.saveProgress(widget.book.id, _locator, percent: _percent, page: _pageNumber, pageCount: _pageTotal);
  }

  void _moved(_Pos p) {
    if (p.section == _pos.section && p.offset == _pos.offset) return;
    _pos = p;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 1200), _saveProgress);
    // Scrolling moves the position in every frame. Only what the bars show
    // needs a rebuild: rebuilding the text in every frame made scrolling
    // stutter, and counting every frame as a page turned skewed the stats.
    final shown = _shownPosition();
    if (shown == _shown) return;
    if (shown.page != _shown?.page || (shown.page == null && shown.percent != _shown?.percent)) {
      _session.pageTurned();
    }
    _shown = shown;
    if (mounted) setState(() {});
  }

  /// What the bars and the bookmark ribbon show of the position.
  ({int? page, int? total, String title, String percent, bool bookmarked}) _shownPosition() => (
    page: _pageNumber,
    total: _pageTotal,
    title: _sectionTitle,
    percent: Fmt.percent(_percent),
    bookmarked: _bookmarkHere(_marks) != null,
  );

  ({int? page, int? total, String title, String percent, bool bookmarked})? _shown;

  /// The book's bookmarks as of the last build.
  List<Bookmark> _marks = const [];

  // ---------------------------------------------------------------- layout

  Future<DocSection> _section(int i) async {
    final cached = _sections[i];
    if (cached != null) return cached;
    final s = await widget.source.section(i);
    _checkHits(i, s);
    for (final b in s.blocks) {
      if (b.kind == BlockKind.image && b.src != null && !_imageSizes.containsKey(b.src)) {
        final known = widget.source.imageSize(b.src!);
        if (known != null) {
          _imageSizes[b.src!] = known;
          continue;
        }
        final bytes = await widget.source.resource(b.src!);
        _imageSizes[b.src!] = (bytes == null ? null : imageHeaderSize(bytes)) ?? const Size(4, 3);
      }
    }
    _sections[i] = s;
    return s;
  }

  Size get _contentSize =>
      Size(math.max(50, _viewport!.width - _padding.horizontal), math.max(80, _viewport!.height - _padding.vertical));

  Future<List<PageSlice>> _paginate(int i) async {
    final cached = _pages[i];
    if (cached != null) return cached;
    final startY = await _runOnAt(i);
    final s = await _section(i);
    // A chapter, or the start of a PDF, begins below the floating bar, so
    // the bar shown on opening does not cover its title.
    final drop = i == 0 || !widget.source.continuous ? math.max(0.0, _startPad - _padding.top) : 0.0;
    final pages = Paginator(_style!, _contentSize, _imageSizes).paginate(s, startY: startY, drop: drop);
    _pages[i] = pages;
    _startY[i] = startY;
    _ends[i] = pages.last.bottom;
    return pages;
  }

  /// Where section [i] begins on its first page: below the end of section
  /// `i - 1` when the source runs on, so a PDF page's last lines do not get
  /// a page of their own. Sections before the anchor start fresh.
  Future<double> _runOnAt(int i) async {
    if (!widget.source.continuous || i <= _anchor) return 0;
    final end = _ends[i - 1] ?? (await _paginate(i - 1)).last.bottom;
    // Nearly full: the next section is better off on a fresh page.
    return end > _contentSize.height * 0.85 ? 0 : end;
  }

  void _resetPages(int anchor) {
    _pages.clear();
    _startY.clear();
    _ends.clear();
    _anchor = anchor;
  }

  Future<List<double>> _measure(int i) async {
    final cached = _heights[i];
    if (cached != null) return cached;
    final layout = _layoutKey;
    final s = await _section(i);
    final h = await Paginator(_style!, _contentSize, _imageSizes).measureSliced(s);
    // Heights from before a relayout (new size or style) are not kept.
    if (layout != _layoutKey) return h;
    return _heights[i] ??= h;
  }

  /// Rebuilds the layout from scratch at the current position (style,
  /// viewport or mode changed).
  Future<void> _relayout() async {
    _resetPages(_pos.section);
    _heights.clear();
    _windowCenter = -1;
    _scrollCenter = -1;
    if (_mode == ReaderMode.paged) {
      await _buildWindow(_pos.section, keepPos: true);
    } else {
      await _buildScroll(_pos.section);
    }
    if (mounted) setState(() => _ready = true);
  }

  // ------------------------------------------------------------ paged mode

  Future<void> _buildWindow(int center, {required bool keepPos}) async {
    final n = widget.source.sectionCount;
    final runs = widget.source.continuous;
    // A running source also lays out the section before the window, whose
    // last page the window's first section may share.
    final borrowed = runs && center >= 2;
    final from = math.max(0, center - (runs ? 2 : 1));
    var to = math.min(n - 1, center + 1);
    for (var s = from; s <= to; s++) {
      await _paginate(s);
    }
    var flat = _screens(from, to, borrowed: borrowed);
    // Short sections can all land on screens that begin in [center]. Turning
    // to a screen that begins later is what moves the window on, so there
    // must be such screens ahead.
    while (runs && to < n - 1 && to < center + 8 && flat.where((screen) => screen.first.$1 > center).length < 2) {
      await _paginate(++to);
      flat = _screens(from, to, borrowed: borrowed);
    }
    // Evict sections far from the window to bound memory.
    _pages.removeWhere((k, _) => k < from - 1 || k > to + 1);
    _sections.removeWhere((k, _) => k < from - 1 || k > to + 1);
    final sec = _pages.containsKey(_pos.section) ? _pos.section : center;
    var index = 0;
    for (var i = flat.length - 1; i >= 0 && index == 0; i--) {
      for (final (s, p) in flat[i]) {
        if (s == sec && (keepPos ? _pages[s]![p].startOffset <= _pos.offset : p == 0)) {
          index = i;
          break;
        }
      }
    }
    final old = _pager;
    _pager = PageController(initialPage: index);
    _pagerKey = UniqueKey();
    _flat = flat;
    _windowCenter = center;
    WidgetsBinding.instance.addPostFrameCallback((_) => old?.dispose());
  }

  /// Screens for sections [from]..[to]: a section that runs on shares its
  /// first page with the last page of the one before. With [borrowed],
  /// [from] is only there to lend its last page to such a shared screen.
  List<List<(int, int)>> _screens(int from, int to, {required bool borrowed}) {
    final flat = <List<(int, int)>>[];
    for (var s = from; s <= to; s++) {
      for (var p = 0; p < _pages[s]!.length; p++) {
        final sharesPage = p == 0 && (_startY[s] ?? 0) > 0 && flat.isNotEmpty && flat.last.last.$1 == s - 1;
        if (sharesPage) {
          flat.last.add((s, 0));
        } else {
          flat.add([(s, p)]);
        }
      }
    }
    if (borrowed) flat.removeWhere((screen) => screen.every((part) => part.$1 == from));
    return flat;
  }

  void _onPageChanged(int i) {
    if (_rebasing || i >= _flat.length) return;
    final (s, p) = _flat[i].first;
    final slice = _pages[s]![p];
    _moved(_Pos(s, slice.startOffset));
  }

  Future<void> _maybeRebase() async {
    if (_rebasing || _pos.section == _windowCenter) return;
    _rebasing = true;
    await _buildWindow(_pos.section, keepPos: true);
    _rebasing = false;
    if (mounted) setState(() {});
  }

  void _userMoved() {
    if (!_autoHide) return;
    _autoHide = false;
    if (_chrome) _setChrome(false);
  }

  void _turn(int dir) {
    final c = _pager;
    if (c == null || !c.hasClients) return;
    _userMoved();
    final m = context.motion;
    final target = (c.page ?? 0).round() + dir;
    if (target < 0 || target >= _flat.length) {
      // The last screen may begin in the section before the last.
      if (target >= _flat.length && _flat.isNotEmpty && _flat.last.last.$1 >= widget.source.sectionCount - 1) {
        _markFinished();
      }
      return;
    }
    unawaited(c.animateToPage(target, duration: m.page, curve: m.standard));
  }

  void _markFinished() {
    final repo = ref.read(libraryRepoProvider);
    if (repo.book(widget.book.id)?.finishedAt == null) {
      repo.setFinished(widget.book.id, true);
      toast(context, context.l10n.readerFinished(widget.book.title));
    }
  }

  // ----------------------------------------------------------- scroll mode

  /// [lead] keeps that much room above the position, so a match does not
  /// land right under the top bar.
  Future<void> _buildScroll(int center, {double lead = 0}) async {
    final heights = await _measure(center);
    final section = _sections[center]!;
    final block = section.blockAt(_pos.offset);
    var offset = 0.0;
    for (var i = 0; i < block && i < heights.length; i++) {
      offset += heights[i];
    }
    if (block < heights.length && section.blocks.isNotEmpty) {
      final b = section.blocks[block];
      final frac = b.length == 0 ? 0 : (_pos.offset - b.offset) / b.length;
      offset += heights[block] * frac.clamp(0, 1);
    }
    _scrollSections
      ..clear()
      ..add(center);
    _scrollCenter = center;
    if (center + 1 < widget.source.sectionCount) {
      await _measure(center + 1);
      _scrollSections.add(center + 1);
    }
    if (center > 0) {
      await _measure(center - 1);
      _scrollSections.insert(0, center - 1);
    }
    // At the very start the room above the title is in view too.
    if (center == 0 && _pos.offset == 0) offset = -_startPad;
    final old = _scroll;
    _scroll = ScrollController(initialScrollOffset: offset - lead)..addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) => old?.dispose());
  }

  double _total(int s) => (_heights[s] ?? const []).fold(0.0, (a, b) => a + b);

  bool _loadingMore = false;

  void _onScroll() {
    final c = _scroll;
    if (c == null || !c.hasClients) return;
    final top = _scrollPosAt(c.offset);
    if (top != null) _scrollAt.value = widget.source.percentAt(top.section, top.offset);
    final p = _scrollPosAt(c.offset + _contentSize.height * 0.1);
    if (p != null) _moved(p);
    // Extend the loaded range near the edges.
    if (_loadingMore) return;
    final pos = c.position;
    final last = _scrollSections.last;
    final first = _scrollSections.first;
    // Well ahead of the edge: a section takes a few frames to lay out, and a
    // fling should not run into the end of what is loaded.
    if (pos.extentAfter < _viewport!.height * 3 && last + 1 < widget.source.sectionCount) {
      _loadingMore = true;
      unawaited(
        _measure(last + 1).then((_) {
          _loadingMore = false;
          // The view may have been rebuilt elsewhere in the book meanwhile.
          if (mounted && _scrollSections.last == last && _heights.containsKey(last + 1)) {
            setState(() => _scrollSections.add(last + 1));
          }
        }),
      );
    } else if (pos.extentBefore < _viewport!.height * 3 && first > 0) {
      _loadingMore = true;
      unawaited(
        _measure(first - 1).then((_) {
          _loadingMore = false;
          if (mounted && _scrollSections.first == first && _heights.containsKey(first - 1)) {
            setState(() => _scrollSections.insert(0, first - 1));
          }
        }),
      );
    }
  }

  /// The (section, offset) at [px] in scroll coordinates.
  _Pos? _scrollPosAt(double px) {
    var s = _scrollCenter;
    if (px >= 0) {
      while (px > _total(s) && _heights.containsKey(s + 1) && _scrollSections.contains(s + 1)) {
        px -= _total(s);
        s++;
      }
    } else {
      while (px < 0 && _scrollSections.contains(s - 1)) {
        s--;
        px += _total(s);
      }
    }
    final hs = _heights[s];
    final section = _sections[s];
    if (hs != null && section != null && section.blocks.isNotEmpty) {
      var acc = 0.0;
      var bi = 0;
      while (bi < hs.length - 1 && acc + hs[bi] <= px) {
        acc += hs[bi];
        bi++;
      }
      final b = section.blocks[bi];
      final frac = hs[bi] == 0 ? 0.0 : ((px - acc) / hs[bi]).clamp(0.0, 1.0);
      return _Pos(s, b.offset + (b.length * frac).round());
    }
    return null;
  }

  /// Share of the book one screen shows, estimated from the sections laid
  /// out so far.
  double _viewShare() {
    var px = 0.0;
    var units = 0;
    for (final s in _scrollSections) {
      if (!_heights.containsKey(s) || s >= widget.source.sectionChars.length) continue;
      px += _total(s);
      units += widget.source.sectionChars[s];
    }
    final total = widget.source.totalChars;
    if (px <= 0 || units == 0 || total == 0) return 1;
    return ((_viewport?.height ?? 0) / (px / units * total)).clamp(0.0, 1.0);
  }

  // ------------------------------------------------------------ navigation

  Future<void> _jump(_Pos p, {double lead = 0}) async {
    _pos = p;
    _saveProgress();
    setState(() => _ready = false);
    if (_mode == ReaderMode.paged) {
      // The target starts a fresh chain, so it begins at the top of a page.
      _resetPages(p.section);
      await _buildWindow(p.section, keepPos: true);
    } else {
      _heights.removeWhere((k, _) => (k - p.section).abs() > 1);
      await _buildScroll(p.section, lead: lead);
    }
    if (mounted) setState(() => _ready = true);
  }

  Future<void> _seekPercent(double v) async {
    final (s, o) = widget.source.positionAt(v);
    await _jump(_Pos(s, o));
  }

  // -------------------------------------------------------------- numbers

  /// Estimated page number in the whole book for the current layout.
  int? get _pageNumber {
    if (widget.pageLocators) return _pos.section + 1;
    final pages = _pages[_pos.section];
    final s = _sections[_pos.section];
    if (pages == null || s == null || s.charCount == 0) return null;
    final perChar = pages.length / s.charCount;
    var before = 0;
    for (var i = 0; i < _pos.section; i++) {
      before += widget.source.sectionChars[i];
    }
    return (before * perChar).round() + pages.lastIndexWhere((p) => p.startOffset <= _pos.offset) + 1;
  }

  int? get _pageTotal {
    if (widget.pageLocators) return widget.source.fixedPageCount;
    final pages = _pages[_pos.section];
    final s = _sections[_pos.section];
    if (pages == null || s == null || s.charCount == 0) return null;
    return math.max(1, (widget.source.totalChars * pages.length / s.charCount).round());
  }

  String get _sectionTitle {
    final toc = widget.source.toc;
    final e = toc.lastWhere(
      (x) => x.section < _pos.section || (x.section == _pos.section && x.offset <= _pos.offset),
      orElse: () => const TocEntry(title: '', section: 0),
    );
    return e.title.isEmpty ? widget.book.title : e.title;
  }

  // ---------------------------------------------------------- find in book

  void _openSearch() {
    if (!_searchOpen) setState(() => _searchOpen = true);
    _searchText.selection = TextSelection(baseOffset: 0, extentOffset: _searchText.text.length);
    _searchFocus.requestFocus();
  }

  void _closeSearch() {
    _searchRun++;
    _searchDelay?.cancel();
    setState(() {
      _searchOpen = false;
      _searchPattern = null;
      _hits = [];
      _hit = null;
      _searching = false;
    });
    _keys.requestFocus();
  }

  void _searchChanged(String text) {
    _searchDelay?.cancel();
    _searchDelay = Timer(const Duration(milliseconds: 300), () => _search(text));
  }

  /// Goes through the book from the reading position to the end, then from
  /// the start, and shows the first match after the position as soon as it
  /// turns up.
  Future<void> _search(String text) async {
    final run = ++_searchRun;
    final words = text.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).map(RegExp.escape).toList();
    _hitsChecked.clear();
    if (words.isEmpty) {
      setState(() {
        _searchPattern = null;
        _hits = [];
        _hit = null;
        _searching = false;
      });
      return;
    }
    // Words may be split by a line's soft hyphen or any whitespace.
    final pattern = RegExp(words.join(r'[\s\u00AD]+'), caseSensitive: false, unicode: true);
    setState(() {
      _searchPattern = pattern;
      _hits = [];
      _hit = null;
      _searching = true;
    });
    final n = widget.source.sectionCount;
    final from = _pos.section;
    var shown = false;
    for (var k = 0; k < n; k++) {
      final s = (from + k) % n;
      final shownSection = _sections[s];
      final section = shownSection ?? await widget.source.searchSection(s);
      if (run != _searchRun || !mounted) return;
      if (shownSection != null) {
        _hitsChecked.add(s);
      } else {
        _hitsChecked.remove(s);
      }
      final found = _matchesIn(s, section, pattern);
      if (found.isNotEmpty) {
        // Sections after the wrap come first in reading order.
        final at = s < from ? _hits.indexWhere((h) => h.$1 >= from) : _hits.length;
        _hits.insertAll(at < 0 ? _hits.length : at, found);
        if (_hit != null && at >= 0 && at <= _hit!) _hit = _hit! + found.length;
      }
      if (!shown) {
        final next = _hits.indexWhere((h) => h.$1 > from || (h.$1 == from && h.$2 >= _pos.offset));
        if (next >= 0) {
          shown = true;
          unawaited(_showHit(next));
        }
      }
      if (k % 4 == 3 || k == n - 1) setState(() {});
      // Lets the reader paint between sections.
      await Future<void>.delayed(Duration.zero);
      if (_hits.length >= 5000) break;
    }
    if (run != _searchRun || !mounted) return;
    setState(() => _searching = false);
    if (!shown && _hits.isNotEmpty) unawaited(_showHit(0));
  }

  static List<(int, int, int)> _matchesIn(int s, DocSection section, RegExp pattern) => [
    for (final b in section.blocks)
      if (b.isText)
        for (final m in pattern.allMatches(b.text)) (s, b.offset + m.start, b.offset + m.end),
  ];

  /// Section [s] is about to be shown: take its matches from the text as
  /// shown, which can differ from the quicker search text.
  void _checkHits(int s, DocSection section) {
    final pattern = _searchPattern;
    if (pattern == null || !_hitsChecked.add(s)) return;
    final first = _hits.indexWhere((h) => h.$1 == s);
    if (first < 0) return;
    final count = _hits.lastIndexWhere((h) => h.$1 == s) - first + 1;
    final found = _matchesIn(s, section, pattern);
    _hits.replaceRange(first, first + count, found);
    final hit = _hit;
    if (hit != null && hit >= first) {
      _hit = hit < first + count
          ? first + math.min(hit - first, math.max(0, found.length - 1))
          : hit - count + found.length;
      if (_hits.isEmpty) _hit = null;
    }
  }

  void _stepHit(int dir) {
    if (_hits.isEmpty) return;
    unawaited(_showHit(((_hit ?? (dir > 0 ? -1 : 0)) + dir) % _hits.length));
  }

  Future<void> _showHit(int i) async {
    if (i < 0 || i >= _hits.length) return;
    setState(() => _hit = i);
    final s = _hits[i].$1;
    // Loading the section can correct the match, so read it again after.
    await _section(s);
    if (!mounted || _hit == null || _hit! >= _hits.length) return;
    final (hs, start, _) = _hits[_hit!];
    if (hs != s) return;
    await _reveal(s, start);
  }

  /// Brings ([s], [offset]) into view: within the laid-out pages or scroll
  /// range directly, anything further away through a fresh layout.
  Future<void> _reveal(int s, int offset) async {
    final lead = (_viewport?.height ?? 600) * 0.3;
    if (_mode == ReaderMode.paged) {
      final c = _pager;
      if (c != null && c.hasClients) {
        for (var i = 0; i < _flat.length; i++) {
          for (final (ps, p) in _flat[i]) {
            final slice = _pages[ps]?[p];
            if (ps == s && slice != null && offset >= slice.startOffset && offset < slice.endOffset) {
              if (i != (c.page ?? -1).round()) c.jumpToPage(i);
              setState(() {});
              return;
            }
          }
        }
      }
      await _jump(_Pos(s, offset));
      return;
    }
    final c = _scroll;
    final hs = _heights[s];
    final section = _sections[s];
    final loaded = [
      for (var k = math.min(s, _scrollCenter); k <= math.max(s, _scrollCenter); k++)
        _scrollSections.contains(k) && _heights.containsKey(k),
    ];
    if (c == null || !c.hasClients || hs == null || section == null || loaded.contains(false)) {
      await _jump(_Pos(s, offset), lead: lead);
      return;
    }
    var y = 0.0;
    if (s >= _scrollCenter) {
      for (var k = _scrollCenter; k < s; k++) {
        y += _total(k);
      }
    } else {
      for (var k = s; k < _scrollCenter; k++) {
        y -= _total(k);
      }
    }
    final bi = section.blockAt(offset);
    for (var k = 0; k < bi && k < hs.length; k++) {
      y += hs[k];
    }
    final b = section.blocks[bi];
    if (bi < hs.length && b.length > 0) y += hs[bi] * ((offset - b.offset) / b.length).clamp(0.0, 1.0);
    await c.animateTo(
      (y - lead).clamp(c.position.minScrollExtent, c.position.maxScrollExtent),
      duration: context.motion.medium,
      curve: context.motion.standard,
    );
  }

  // -------------------------------------------------------------- bookmarks

  Bookmark? _bookmarkHere(List<Bookmark> marks) {
    if (_mode == ReaderMode.paged && _pager != null && _pager!.hasClients) {
      if (_flat.isEmpty) return null;
      final i = (_pager!.page ?? 0).round().clamp(0, _flat.length - 1);
      for (final (s, p) in _flat[i]) {
        final slice = _pages[s]?[p];
        if (slice == null) continue;
        for (final m in marks) {
          final l = m.locator;
          final ms = widget.pageLocators ? (l.page ?? 0) - 1 : l.section;
          final mo = widget.pageLocators ? 0 : (l.offset ?? 0);
          if (ms == s && mo >= slice.startOffset && (mo < slice.endOffset || slice.endOffset == slice.startOffset)) {
            return m;
          }
        }
      }
      return null;
    }
    for (final m in marks) {
      final l = m.locator;
      final ms = widget.pageLocators ? (l.page ?? 0) - 1 : l.section;
      if (ms == _pos.section && ((l.offset ?? 0) - _pos.offset).abs() < 300) return m;
    }
    return null;
  }

  void _toggleBookmark(List<Bookmark> marks) {
    final here = _bookmarkHere(marks);
    final repo = _repo;
    Haptics.medium();
    if (here != null) {
      repo.removeBookmark(here.id);
    } else {
      repo.addBookmark(widget.book.id, _locator, percent: _percent, page: _pageNumber, label: _sectionTitle);
    }
  }

  void _openToc() {
    unawaited(
      showReadrSheet<void>(
        context,
        (_) => TocSheet(
          bookId: widget.book.id,
          toc: widget.source.toc,
          currentSection: _pos.section,
          onToc: (e) {
            Navigator.pop(context);
            unawaited(_jump(_Pos(e.section, e.offset)));
          },
          onBookmark: (b) {
            Navigator.pop(context);
            final l = b.locator;
            unawaited(_jump(widget.pageLocators ? _Pos((l.page ?? 1) - 1, 0) : _Pos(l.section ?? 0, l.offset ?? 0)));
          },
          preview: _previewOf,
        ),
      ),
    );
  }

  Widget _previewOf(Bookmark b) {
    final custom = widget.bookmarkPreview;
    final style = _style;
    if (custom != null) return custom(b);
    if (style == null || _viewport == null) return const SizedBox();
    final l = b.locator;
    final s = (l.section ?? 0).clamp(0, math.max(0, widget.source.sectionCount - 1)).toInt();
    return PagePreview(
      load: () => _sections[s] != null ? Future.value(_sections[s]!) : widget.source.section(s),
      offset: l.offset ?? 0,
      style: style,
      width: _contentSize.width,
    );
  }

  void _setChrome(bool v) {
    setState(() => _chrome = v);
    unawaited(SystemChrome.setEnabledSystemUIMode(v ? SystemUiMode.edgeToEdge : SystemUiMode.immersiveSticky));
  }

  // ----------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final style = ReaderStyle.from(context, settings);
    final marks = _marks = ref.watch(bookmarksProvider(widget.book.id)).value ?? const [];
    _annotations = ref.watch(annotationsProvider(widget.book.id)).value ?? const [];
    final t = context.tokens;
    final c = t.colors;
    final l = context.l10n;

    // The marker draws and a selection's handles drag sideways too.
    return SwipeBackGuard(
      allow: () => _tool == null && _sel == null,
      child: LayoutBuilder(
        builder: (context, box) {
          final viewport = box.biggest;
          final pinned = ReaderChrome.pinnedFor(context);
          var padding = style.pagePadding(viewport, MediaQuery.paddingOf(context));
          if (pinned) {
            padding = padding.copyWith(top: math.max(padding.top, ReaderChrome.reserve(context) + t.space.lg));
          }
          _startPad = math.max(padding.top, ReaderChrome.reserve(context) + t.space.md);
          final key =
              '${style.layoutKey}|${viewport.width.round()}x${viewport.height.round()}|${settings.readerMode.name}';
          if (key != _layoutKey) {
            _layoutKey = key;
            _style = style;
            _viewport = viewport;
            _padding = padding;
            _ready = false;
            WidgetsBinding.instance.addPostFrameCallback((_) => _relayout());
          } else {
            // Colour-only changes don't need a new layout.
            _style = style;
          }

          final Widget content;
          if (!_ready) {
            content = ColoredBox(
              color: style.paper,
              child: Center(child: CircularProgressIndicator(color: style.inkMuted)),
            );
          } else if (settings.readerMode == ReaderMode.paged) {
            content = _pagedView(style, settings.pageTurn);
          } else {
            content = _scrollView(style);
          }

          final here = _bookmarkHere(marks) != null;
          final total = _pageTotal;
          final page = _pageNumber;
          return CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.arrowRight): () => _turn(1),
              const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _turn(-1),
              const SingleActivator(LogicalKeyboardKey.pageDown): () => _turn(1),
              const SingleActivator(LogicalKeyboardKey.pageUp): () => _turn(-1),
              const SingleActivator(LogicalKeyboardKey.space): () => _turn(1),
              const SingleActivator(LogicalKeyboardKey.keyC, control: true): _copySelection,
              const SingleActivator(LogicalKeyboardKey.keyC, meta: true): _copySelection,
              const SingleActivator(LogicalKeyboardKey.keyZ, control: true): () => setState(_history.undo),
              const SingleActivator(LogicalKeyboardKey.keyY, control: true): () => setState(_history.redo),
              const SingleActivator(LogicalKeyboardKey.keyF, control: true): _openSearch,
              const SingleActivator(LogicalKeyboardKey.keyF, meta: true): _openSearch,
              const SingleActivator(LogicalKeyboardKey.escape): () {
                if (_searchOpen) {
                  _closeSearch();
                } else if (_sel != null) {
                  _clearSelection();
                } else if (_tool != null) {
                  setState(() => _tool = null);
                } else {
                  widget.onClose();
                }
              },
            },
            child: Focus(
              autofocus: true,
              focusNode: _keys,
              child: GlassStage(
                child: Stack(
                  key: _stackKey,
                  children: [
                    Positioned.fill(
                      child: GlassBackdrop(
                        child: ColoredBox(
                          color: style.paper,
                          child: NotificationListener<ScrollStartNotification>(
                            onNotification: (n) {
                              if (n.dragDetails != null) _userMoved();
                              return false;
                            },
                            child: AnimatedSwitcher(duration: context.motion.medium, child: content),
                          ),
                        ),
                      ),
                    ),
                    // Bookmark ribbon on the page corner.
                    Positioned(
                      top: pinned ? ReaderChrome.reserve(context) : 0,
                      right: padding.right * 0.4 + 8,
                      child: ClipRect(
                        child: IgnorePointer(
                          child: AnimatedSlide(
                            duration: context.motion.medium,
                            curve: context.motion.emphasized,
                            offset: here ? Offset.zero : const Offset(0, -1.2),
                            child: Icon(Icons.bookmark_rounded, size: 40, color: style.accent),
                          ),
                        ),
                      ),
                    ),
                    if (_sel != null && _selByTouch && _ready) Positioned.fill(child: _selectionHandles(style)),
                    if (_sel != null && _barAt != null)
                      Positioned.fill(
                        child: CustomSingleChildLayout(
                          delegate: _AnchorLayout(_barAt!, EdgeInsets.all(t.space.md)),
                          child: _SelectionBar(
                            onCopy: _copySelection,
                            onColor: (col) {
                              _highlight(_sel!, col);
                              _clearSelection();
                            },
                            onNote: _noteOnSelection,
                          ),
                        ),
                      ),
                    ReaderChrome(
                      visible: _chrome,
                      pinned: pinned,
                      title: widget.book.title,
                      subtitle: [
                        if (_sectionTitle != widget.book.title) _sectionTitle,
                        if (page != null) total != null ? l.commonPageOf(page, total) : l.commonPage(page),
                      ].join(' · '),
                      onBack: widget.onClose,
                      actions: [
                        IconBtn(icon: LucideIcons.search, label: l.readerSearch, color: c.onChrome, onTap: _openSearch),
                        IconBtn(
                          icon: LucideIcons.penLine,
                          label: l.readerAnnotate,
                          color: c.onChrome,
                          active: _tool != null,
                          activeColor: c.onAccent,
                          activeBackground: c.accent,
                          onTap: () => setState(() {
                            _tool = _tool == null ? InkTool.marker : null;
                            _sel = null;
                            _barAt = null;
                          }),
                        ),
                        ...widget.extraActions,
                        IconBtn(
                          icon: LucideIcons.listTree,
                          label: l.readerContents,
                          color: c.onChrome,
                          onTap: _openToc,
                        ),
                        IconBtn(
                          icon: LucideIcons.aLargeSmall,
                          label: l.readerAppearance,
                          color: c.onChrome,
                          onTap: () =>
                              showReadrSheet<void>(context, (_) => const ReaderSettingsSheet(), scrollable: true),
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
                        label: [
                          if (page != null) total != null ? l.commonPageOf(page, total) : l.commonPage(page),
                          Fmt.percent(_percent),
                        ].join(' · '),
                        preview: (v) => widget.pageLocators && total != null
                            ? l.commonPage((v * (total - 1)).round() + 1)
                            : Fmt.percent(v),
                        onSeek: _seekPercent,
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
                              current: _hit,
                              total: _hits.length,
                              searching: _searching,
                            ),
                          ),
                        ),
                      ),
                    // Reflowed text has no fixed page geometry, so only tools
                    // anchored to the text itself make sense here.
                    Positioned.fill(
                      child: FloatingPanel(
                        visible: _tool != null,
                        margin: EdgeInsets.fromLTRB(
                          t.space.md,
                          ReaderChrome.reserve(context),
                          t.space.md,
                          ReaderChrome.reserveBottom(context, visible: _chrome),
                        ),
                        builder: (context, grip) => FittedBox(
                          child: AnnotationToolbar(
                            grip: grip,
                            tools: const [InkTool.marker, InkTool.eraser],
                            tool: _tool ?? InkTool.marker,
                            color: _marker,
                            onTool: (k) => setState(() => _tool = k),
                            onColor: (col) => setState(() => _marker = col),
                            onUndo: _history.canUndo ? () => setState(_history.undo) : null,
                            onRedo: _history.canRedo ? () => setState(_history.redo) : null,
                            onDone: () => setState(() => _tool = null),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  /// Highlights and the live selection of [s], split per block.
  Map<int, List<(int, int, Color)>> _highlightsFor(int s) {
    final section = _sections[s];
    final style = _style;
    if (section == null || style == null) return const {};
    final ranges = <(int, int, Color)>[];
    for (final a in _annotations) {
      final r = _rangeOf(a, s, section);
      if (r == null) continue;
      final c = colorFromHex(a.color) ?? style.highlighters.first;
      // Dark paper needs a lighter wash to keep light ink readable.
      final fill = c.withValues(alpha: math.min(c.a, ReaderPalettes.isDark(style.paper) ? 0.3 : 0.45));
      ranges.add((r.$1, r.$2, fill));
    }
    if (_searchOpen) {
      for (var i = 0; i < _hits.length; i++) {
        final (hs, start, end) = _hits[i];
        if (hs == s) ranges.add((start, end, style.accent.withValues(alpha: i == _hit ? 0.45 : 0.16)));
      }
    }
    final sel = _sel;
    if (sel != null && sel.$1 == s) ranges.add((sel.$2, sel.$3, style.selection));
    if (ranges.isEmpty) return const {};
    final out = <int, List<(int, int, Color)>>{};
    for (var bi = 0; bi < section.blocks.length; bi++) {
      final b = section.blocks[bi];
      for (final (st, en, c) in ranges) {
        if (en > b.offset && st < b.offset + b.length) {
          (out[bi] ??= []).add(((st - b.offset).clamp(0, b.length), (en - b.offset).clamp(0, b.length), c));
        }
      }
    }
    return out;
  }

  /// Text range of highlight [a] in section [s], if it lies there.
  (int, int)? _rangeOf(Annotation a, int s, DocSection section) {
    if (a.kind != AnnotationKind.highlight) return null;
    if (a.start != null && a.end != null) return a.locator.section == s ? (a.start!, a.end!) : null;
    // Marked on the original page: find the quote in the reflowed text.
    if (widget.pageLocators && a.page == s + 1 && a.quote != null) {
      return _quoteRanges.putIfAbsent(a.id, () => _findQuote(section, a.quote!));
    }
    return null;
  }

  static (int, int)? _findQuote(DocSection section, String quote) {
    final words = quote.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).map(RegExp.escape).toList();
    if (words.isEmpty) return null;
    final text = section.blocks.map((b) => b.text).join();
    final m = RegExp(words.join(r'[\s\u00AD-]*')).firstMatch(text);
    return m == null ? null : (m.start, m.end);
  }

  /// Left edge of a block's text inside the content box (see BlockFrame).
  double _textLeft(DocBlock b, ReaderStyle style) =>
      style.indentFor(b) + (b.kind == BlockKind.quote ? 3 + style.fontSize * 0.6 : 0);

  /// Text position under [local] (reader coordinates), with its word.
  ({int section, int offset, int wordStart, int wordEnd})? _hitText(Offset local) =>
      _mode == ReaderMode.paged ? _hitPaged(local) : _hitScrolled(local);

  ({int section, int offset, int wordStart, int wordEnd})? _hitPaged(Offset local) {
    final c = _pager;
    final style = _style;
    if (c == null || !c.hasClients || _flat.isEmpty || style == null) return null;
    final lx = local.dx - _padding.left;
    final ly = local.dy - _padding.top;
    for (final (s, p) in _flat[(c.page ?? 0).round().clamp(0, _flat.length - 1)]) {
      final slice = _pages[s]?[p];
      final section = _sections[s];
      if (slice == null || section == null) continue;
      for (final item in slice.items) {
        final b = section.blocks[item.block];
        if (!b.isText || ly < item.top || ly > item.top + item.height) continue;
        return _hitBlock(s, b, item.start, Offset(lx, ly - item.top), style);
      }
    }
    return null;
  }

  /// Scroll mode: walks the measured block heights from the centre section,
  /// the same way [_onScroll] finds the reading position.
  ({int section, int offset, int wordStart, int wordEnd})? _hitScrolled(Offset local) {
    final c = _scroll;
    final style = _style;
    if (c == null || !c.hasClients || style == null) return null;
    var y = c.offset + local.dy;
    var s = _scrollCenter;
    if (y >= 0) {
      while (y > _total(s) && _scrollSections.contains(s + 1) && _heights.containsKey(s + 1)) {
        y -= _total(s);
        s++;
      }
    } else {
      while (y < 0 && _scrollSections.contains(s - 1) && _heights.containsKey(s - 1)) {
        s--;
        y += _total(s);
      }
      if (y < 0) return null;
    }
    final hs = _heights[s];
    final section = _sections[s];
    if (hs == null || section == null) return null;
    var top = 0.0;
    for (var i = 0; i < hs.length && i < section.blocks.length; i++) {
      if (y < top + hs[i]) {
        final b = section.blocks[i];
        if (!b.isText) return null;
        final spacing = style.spacingBefore(b, i == 0 ? null : section.blocks[i - 1]);
        return _hitBlock(s, b, 0, Offset(local.dx - _padding.left, y - top - spacing), style);
      }
      top += hs[i];
    }
    return null;
  }

  /// [at] is relative to the top-left of the block's content box.
  ({int section, int offset, int wordStart, int wordEnd}) _hitBlock(
    int s,
    DocBlock b,
    int start,
    Offset at,
    ReaderStyle style,
  ) {
    final left = _textLeft(b, style);
    final tp = TextPainter(
      text: style.span(b, start, b.text.length),
      textAlign: style.alignFor(b),
      textDirection: TextDirection.ltr,
      textScaler: TextScaler.noScaling,
    )..layout(maxWidth: math.max(10, _contentSize.width - left - (b.boxed ? style.boxPad : 0)));
    final pos = tp.getPositionForOffset(Offset(at.dx - left, at.dy));
    final word = tp.getWordBoundary(pos);
    tp.dispose();
    final base = b.offset + start;
    return (section: s, offset: base + pos.offset, wordStart: base + word.start, wordEnd: base + word.end);
  }

  String _textBetween(int s, int start, int end) {
    final section = _sections[s];
    if (section == null) return '';
    return [
      for (final b in section.blocks)
        if (b.isText && end > b.offset && start < b.offset + b.length)
          b.text.substring((start - b.offset).clamp(0, b.length), (end - b.offset).clamp(0, b.length)),
    ].join('\n').trim();
  }

  Annotation? _highlightAt(Offset local) {
    final h = _hitText(local);
    final section = h == null ? null : _sections[h.section];
    if (h == null || section == null) return null;
    for (final a in _annotations.reversed) {
      final r = _rangeOf(a, h.section, section);
      if (r != null && r.$1 <= h.offset && r.$2 > h.offset) return a;
    }
    return null;
  }

  void _selectStart(Offset local, {bool touch = false}) {
    _dragFrom = local;
    _dragAt = local;
    final h = _hitText(local);
    if (h == null || h.wordEnd <= h.wordStart) return;
    Haptics.selection();
    _selFrom = h.wordStart;
    _selTo = h.wordEnd;
    setState(() {
      _barAt = null;
      _selByTouch = touch;
      _sel = (h.section, h.wordStart, h.wordEnd);
    });
  }

  void _selectMove(Offset local) {
    _dragAt = local;
    final sel = _sel;
    final h = _hitText(local);
    if (sel == null || h == null || h.section != sel.$1) return;
    final next = h.wordStart < _selFrom
        ? (sel.$1, h.wordStart, _selTo)
        : (sel.$1, _selFrom, math.max(_selTo, h.wordEnd));
    if (next == sel) return;
    // A tick per word the finger takes in, as the handles tick per letter.
    if (_selByTouch) Haptics.selection();
    setState(() => _sel = next);
  }

  /// A finished drag: the marker highlights right away, otherwise the
  /// selection bar offers copy, colours and a note.
  void _selectEnd() {
    final sel = _sel;
    if (sel == null) return;
    if (_tool == InkTool.marker) {
      _highlight(sel, _marker);
      setState(() => _sel = null);
      return;
    }
    setState(() => _barAt = Rect.fromPoints(_dragFrom, _dragAt));
  }

  // ------------------------------------------------------ selection handles

  /// Where the selection's start (or end) sits: the bottom of the caret and
  /// the height of its line. In scroll mode in content coordinates (the
  /// scroll offset not taken off), in paged mode in reader coordinates.
  (Offset, double)? _selectionEnd(int s, int offset, {required bool start}) {
    final style = _style;
    final section = _sections[s];
    if (style == null || section == null) return null;
    bool inside(DocBlock b, int from) {
      final local = offset - b.offset;
      return b.isText && (start ? local >= from && local < b.length : local > from && local <= b.length);
    }

    if (_mode == ReaderMode.paged) {
      final c = _pager;
      if (c == null || !c.hasClients || _flat.isEmpty) return null;
      for (final (ps, p) in _flat[(c.page ?? 0).round().clamp(0, _flat.length - 1)]) {
        final slice = _pages[ps]?[p];
        if (ps != s || slice == null) continue;
        for (final item in slice.items) {
          final b = section.blocks[item.block];
          if (!inside(b, item.start)) continue;
          final (x, bottom, h) = _caret(b, item.start, offset - b.offset, start, style);
          // Past the page's end: the rest of the block is on the next page.
          if (bottom - h > item.height) continue;
          return (Offset(_padding.left + x, _padding.top + item.top + bottom), h);
        }
      }
      return null;
    }

    final hs = _heights[s];
    final sectionTop = _sectionTop(s);
    if (hs == null || sectionTop == null) return null;
    var top = sectionTop;
    for (var i = 0; i < hs.length && i < section.blocks.length; i++) {
      final b = section.blocks[i];
      if (inside(b, 0)) {
        final spacing = style.spacingBefore(b, i == 0 ? null : section.blocks[i - 1]);
        final (x, bottom, h) = _caret(b, 0, offset - b.offset, start, style);
        return (Offset(_padding.left + x, top + spacing + bottom), h);
      }
      top += hs[i];
    }
    return null;
  }

  /// Scroll mode: top of section [s] in scroll coordinates (the centre
  /// section starts at 0, the ones before it above).
  double? _sectionTop(int s) {
    if (!_heights.containsKey(s)) return null;
    var y = 0.0;
    for (var k = math.min(s, _scrollCenter); k < math.max(s, _scrollCenter); k++) {
      if (!_heights.containsKey(k) || !_scrollSections.contains(k)) return null;
      y += _total(k);
    }
    return s >= _scrollCenter ? y : -y;
  }

  /// Caret at [local] in [b] (laid out from [from], like [_hitBlock]):
  /// x and bottom relative to the block's content box, and the line height.
  (double, double, double) _caret(DocBlock b, int from, int local, bool start, ReaderStyle style) {
    final left = _textLeft(b, style);
    final tp = TextPainter(
      text: style.span(b, from, b.text.length),
      textAlign: style.alignFor(b),
      textDirection: TextDirection.ltr,
      textScaler: TextScaler.noScaling,
    )..layout(maxWidth: math.max(10, _contentSize.width - left - (b.boxed ? style.boxPad : 0)));
    final at = local - from;
    final boxes = tp.getBoxesForSelection(
      TextSelection(baseOffset: start ? at : math.max(0, at - 1), extentOffset: start ? at + 1 : at),
    );
    final double x;
    final double bottom;
    final double h;
    if (boxes.isEmpty) {
      final o = tp.getOffsetForCaret(TextPosition(offset: at), Rect.zero);
      h = tp.preferredLineHeight;
      x = o.dx;
      bottom = o.dy + h;
    } else {
      final box = start ? boxes.first : boxes.last;
      x = start ? box.left : box.right;
      bottom = box.bottom;
      h = box.bottom - box.top;
    }
    tp.dispose();
    return (left + x, bottom, h);
  }

  /// The platform's selection handles at both ends of a touch selection.
  /// In scroll mode they ride along with the text.
  Widget _selectionHandles(ReaderStyle style) {
    final sel = _sel!;
    final a = _selectionEnd(sel.$1, sel.$2, start: true);
    final b = _selectionEnd(sel.$1, sel.$3, start: false);
    final controls = switch (Theme.of(context).platform) {
      TargetPlatform.iOS || TargetPlatform.macOS => cupertinoTextSelectionHandleControls,
      _ => materialTextSelectionHandleControls,
    };
    final scroll = _mode == ReaderMode.scroll ? _scroll : null;
    final pager = _mode == ReaderMode.paged ? _pager : null;
    return TextSelectionTheme(
      data: TextSelectionTheme.of(context).copyWith(selectionHandleColor: style.accent),
      child: AnimatedBuilder(
        animation: Listenable.merge([?scroll, ?pager]),
        builder: (context, _) {
          // Mid page turn the handles would hang beside moving text.
          if (pager != null && pager.hasClients && ((pager.page ?? 0) - (pager.page ?? 0).round()).abs() > 0.01) {
            return const SizedBox.shrink();
          }
          final dy = scroll != null && scroll.hasClients ? -scroll.offset : 0.0;
          return Stack(
            children: [
              if (a != null) _handle(controls, TextSelectionHandleType.left, a.$1.translate(0, dy), a.$2, end: false),
              if (b != null) _handle(controls, TextSelectionHandleType.right, b.$1.translate(0, dy), b.$2, end: true),
            ],
          );
        },
      ),
    );
  }

  Widget _handle(
    TextSelectionControls controls,
    TextSelectionHandleType type,
    Offset at,
    double lineH, {
    required bool end,
  }) {
    final size = controls.getHandleSize(lineH);
    final anchor = controls.getHandleAnchor(type, lineH);
    final box = (at - anchor) & size;
    // A finger-sized target around the drawn handle.
    final hit = Rect.fromCenter(
      center: box.center,
      width: math.max(kMinInteractiveDimension, box.width),
      height: math.max(kMinInteractiveDimension, box.height),
    );
    return Positioned.fromRect(
      rect: hit,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        dragStartBehavior: DragStartBehavior.down,
        onPanStart: (d) => _handleStart(end: end, caret: at.translate(0, -lineH / 2), global: d.globalPosition),
        onPanUpdate: (d) => _handleMove(d.globalPosition),
        onPanEnd: (_) => _handleEnd(),
        onPanCancel: _handleEnd,
        child: Stack(
          children: [
            Positioned.fromRect(rect: box.shift(-hit.topLeft), child: controls.buildHandle(context, type, lineH)),
          ],
        ),
      ),
    );
  }

  Offset? _toLocal(Offset global) {
    final box = _stackKey.currentContext?.findRenderObject();
    return box is RenderBox && box.hasSize ? box.globalToLocal(global) : null;
  }

  void _handleStart({required bool end, required Offset caret, required Offset global}) {
    final local = _toLocal(global);
    if (local == null) return;
    _dragsEnd = end;
    // What moves is the text position the handle points at, a line up.
    _handleGrab = caret - local;
    setState(() => _barAt = null);
  }

  void _handleMove(Offset global) {
    final sel = _sel;
    final end = _dragsEnd;
    final local = _toLocal(global);
    if (sel == null || end == null || local == null) return;
    final h = _hitText(local + _handleGrab);
    if (h == null || h.section != sel.$1) return;
    final fixed = end ? sel.$2 : sel.$3;
    if (h.offset == fixed) return;
    // Dragged past the other end: the handles swap roles.
    final next = (sel.$1, math.min(fixed, h.offset), math.max(fixed, h.offset));
    if (h.offset < fixed && end || h.offset > fixed && !end) _dragsEnd = !end;
    if (next == sel) return;
    Haptics.selection();
    setState(() => _sel = next);
  }

  void _handleEnd() {
    if (_dragsEnd == null) return;
    _dragsEnd = null;
    final sel = _sel;
    if (sel == null) return;
    // The bar comes back beside the selection as it now is.
    final a = _selectionEnd(sel.$1, sel.$2, start: true);
    final b = _selectionEnd(sel.$1, sel.$3, start: false);
    if (a == null || b == null) return;
    final dy = _mode == ReaderMode.scroll && (_scroll?.hasClients ?? false) ? -_scroll!.offset : 0.0;
    setState(() => _barAt = Rect.fromPoints(a.$1.translate(0, dy - a.$2), b.$1.translate(0, dy)));
  }

  void _clearSelection() => setState(() {
    _sel = null;
    _barAt = null;
  });

  void _highlight((int, int, int) sel, Color color, {String? note}) {
    final (s, start, end) = sel;
    final quote = _textBetween(s, start, end);
    Haptics.light();
    final id = _repo.addAnnotation(widget.book.id, {
      'kind': AnnotationKind.highlight.name,
      'color': colorToHex(color),
      'locator': {'section': s, 'start': start, 'end': end, 'quote': quote, if (widget.pageLocators) 'page': s + 1},
      if (widget.pageLocators) 'page': s + 1,
      'note': ?note,
    });
    _history.added(id);
  }

  void _copySelection() {
    final sel = _sel;
    if (sel == null) return;
    unawaited(Clipboard.setData(ClipboardData(text: _textBetween(sel.$1, sel.$2, sel.$3))));
    _clearSelection();
    toast(context, context.l10n.commonCopied);
  }

  Future<void> _noteOnSelection() async {
    final sel = _sel;
    if (sel == null) return;
    _clearSelection();
    final note = await editTextbox(context);
    if (note != null && note.trim().isNotEmpty) _highlight(sel, DocumentInks.highlighters.first, note: note.trim());
  }

  void _tapUp(TapUpDetails d) {
    if (_sel != null) {
      _clearSelection();
      return;
    }
    final hit = _highlightAt(d.localPosition);
    if (_tool == InkTool.eraser) {
      if (hit != null) {
        Haptics.selection();
        _repo.deleteAnnotation(hit.id);
        _history.deleted(hit.id);
      }
      return;
    }
    if (hit != null && _tool == null) {
      unawaited(
        showHighlightActions(
          context,
          annotation: hit,
          repo: _repo,
          palette: DocumentInks.highlighters,
          history: _history,
        ),
      );
      return;
    }
    if (_mode == ReaderMode.paged) {
      final w = _viewport!.width;
      if (d.localPosition.dx < w * 0.28) {
        _turn(-1);
        return;
      }
      if (d.localPosition.dx > w * 0.72) {
        _turn(1);
        return;
      }
    }
    _setChrome(!_chrome);
  }

  /// Selection and annotation gestures around the page or scroll view.
  /// Long press selects on touch; a mouse drag selects directly; with the
  /// marker every drag highlights (the view does not scroll meanwhile).
  Widget _gestures(Widget child) {
    final selecting = _tool != InkTool.eraser;
    // The app lets a mouse drag pagers like a finger; here it selects text
    // instead, and pages turn by click, keys, wheel or trackpad. With the
    // marker every drag highlights, and only wheel and trackpad move the text.
    final behavior = ScrollConfiguration.of(context);
    final scrollBy = _tool == InkTool.marker
        ? behavior.dragDevices.intersection(const {PointerDeviceKind.trackpad})
        : ({...behavior.dragDevices}..remove(PointerDeviceKind.mouse));
    child = ScrollConfiguration(
      behavior: behavior.copyWith(dragDevices: scrollBy),
      child: child,
    );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPressStart: _tool == null ? (d) => _selectStart(d.localPosition, touch: true) : null,
      onLongPressMoveUpdate: _tool == null ? (d) => _selectMove(d.localPosition) : null,
      onLongPressEnd: _tool == null ? (_) => _selectEnd() : null,
      onTapUp: _tapUp,
      child: GestureDetector(
        supportedDevices: _tool == InkTool.marker ? null : const {PointerDeviceKind.mouse},
        dragStartBehavior: DragStartBehavior.down,
        onPanStart: selecting ? (d) => _selectStart(d.localPosition) : null,
        onPanUpdate: selecting ? (d) => _selectMove(d.localPosition) : null,
        onPanEnd: selecting ? (_) => _selectEnd() : null,
        child: child,
      ),
    );
  }

  Widget _pagedView(ReaderStyle style, PageTurn turn) {
    final controller = _pager!;
    final total = _pageTotal;
    return NotificationListener<ScrollEndNotification>(
      onNotification: (_) {
        unawaited(_maybeRebase());
        return false;
      },
      child: _gestures(
        PageView.builder(
          key: _pagerKey,
          controller: controller,
          itemCount: _flat.length,
          onPageChanged: _onPageChanged,
          itemBuilder: (context, i) {
            final parts = [
              for (final (s, p) in _flat[i])
                if (_sections[s] != null && p < (_pages[s]?.length ?? 0))
                  PagePart(slice: _pages[s]![p], section: _sections[s]!, highlights: _highlightsFor(s)),
            ];
            if (parts.isEmpty) return ColoredBox(color: style.paper);
            final (s, p) = _flat[i].first;
            final section = parts.first.section;
            final perChar = section.charCount == 0 ? 0 : _pages[s]!.length / section.charCount;
            var before = 0;
            for (var k = 0; k < s; k++) {
              before += widget.source.sectionChars[k];
            }
            final pageNo = widget.pageLocators ? s + 1 : (before * perChar).round() + p + 1;
            final page = RepaintBoundary(
              child: ReflowPage(
                parts: parts,
                style: style,
                source: widget.source,
                padding: _padding,
                header: section.title ?? widget.book.title,
                footer: total == null ? '$pageNo' : '$pageNo / $total',
                onPageMarker: widget.onShowOriginal,
              ),
            );
            return _PageTurnTransform(
              controller: controller,
              index: i,
              turn: turn,
              dim: context.tokens.colors.scrim,
              child: page,
            );
          },
        ),
      ),
    );
  }

  Widget _scrollView(ReaderStyle style) {
    final controller = _scroll!;
    final width = _contentSize.width;
    Widget sectionSliver(int s) {
      final section = _sections[s];
      final hs = _heights[s];
      if (section == null || hs == null) return const SliverToBoxAdapter();
      final marks = _highlightsFor(s);
      return SliverPadding(
        key: s == _scrollCenter ? _centerKey : ValueKey('sec$s'),
        padding: EdgeInsets.symmetric(horizontal: _padding.left),
        sliver: SliverVariedExtentList(
          itemExtentBuilder: (i, _) => i < hs.length ? hs[i] : null,
          delegate: SliverChildBuilderDelegate(childCount: section.blocks.length, (context, i) {
            final b = section.blocks[i];
            final spacing = style.spacingBefore(b, i == 0 ? null : section.blocks[i - 1]);
            final h = hs[i] - spacing;
            final Widget child = switch (b.kind) {
              BlockKind.image => Center(
                child: SourceImage(
                  source: widget.source,
                  src: b.src!,
                  size: Paginator(style, _contentSize, _imageSizes).imageDisplaySize(b, maxHeightFraction: 0.8),
                  alt: b.alt,
                ),
              ),
              BlockKind.divider || BlockKind.pageMarker => SizedBox(height: h),
              _ => FragmentText(block: b, start: 0, height: h, style: style, highlights: marks[i] ?? const []),
            };
            final framed = SizedBox(
              width: width,
              child: BlockFrame(
                block: b,
                style: style,
                firstFragment: true,
                onPageMarker: widget.onShowOriginal,
                child: child,
              ),
            );
            final prevBoxed = i > 0 && section.blocks[i - 1].boxed;
            final nextBoxed = i + 1 < section.blocks.length && section.blocks[i + 1].boxed;
            return Padding(
              padding: EdgeInsets.only(top: spacing),
              child: !b.boxed
                  ? framed
                  : BoxFill(
                      style: style,
                      above: prevBoxed ? spacing : style.boxPad,
                      below: nextBoxed ? 0 : style.boxPad,
                      first: !prevBoxed,
                      last: !nextBoxed,
                      child: framed,
                    ),
            );
          }),
        ),
      );
    }

    final share = _viewShare();
    return Stack(
      children: [
        Positioned.fill(
          child: _gestures(
            CustomScrollView(
              // A new controller comes with every jump; a reused scroll view
              // would carry its old offset over to it.
              key: ObjectKey(controller),
              controller: controller,
              center: _centerKey,
              // The scroll view only holds a few sections; its own bar would
              // measure those alone.
              scrollBehavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
              slivers: [
                for (final s in _scrollSections) ...[
                  if (s == 0) SliverToBoxAdapter(child: SizedBox(height: _startPad)),
                  sectionSliver(s),
                ],
                SliverToBoxAdapter(child: SizedBox(height: _padding.bottom + 40)),
              ],
            ),
          ),
        ),
        if (share < 0.98)
          Positioned(
            top: _padding.top,
            bottom: _padding.bottom,
            right: 0,
            width: 28,
            child: _BookScrollbar(
              at: _scrollAt,
              share: share,
              color: style.inkMuted,
              label: Fmt.percent,
              onSeek: _seekPercent,
            ),
          ),
      ],
    );
  }
}

/// Page-turn styles applied per page from the pager position.
class _PageTurnTransform extends StatelessWidget {
  const _PageTurnTransform({
    required this.controller,
    required this.index,
    required this.turn,
    required this.dim,
    required this.child,
  });

  final PageController controller;
  final int index;
  final PageTurn turn;

  /// Shade laid over the page that sinks away (theme scrim).
  final Color dim;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (turn == PageTurn.slide || context.motion.reduced) return child;
    return AnimatedBuilder(
      animation: controller,
      child: child,
      builder: (context, child) {
        final page = controller.hasClients && controller.position.haveDimensions
            ? controller.page ?? index.toDouble()
            : controller.initialPage.toDouble();
        final delta = page - index; // >0: this page is leaving to the left
        if (delta <= 0 || delta >= 1) {
          if (turn == PageTurn.fade && delta < 0 && delta > -1) {
            return Opacity(opacity: (1 + delta).clamp(0.0, 1.0), child: child);
          }
          return child!;
        }
        final w = MediaQuery.sizeOf(context).width;
        // The leaving page stays put (cancelling the scroll) and sinks back
        // while the next page slides over it.
        final Widget moved = Transform.translate(
          offset: Offset(w * delta, 0),
          child: turn == PageTurn.depth
              ? Transform.scale(
                  scale: 1 - 0.06 * delta,
                  child: Stack(
                    children: [
                      child!,
                      Positioned.fill(
                        child: IgnorePointer(
                          child: ColoredBox(color: dim.withValues(alpha: dim.a * 0.4 * delta)),
                        ),
                      ),
                    ],
                  ),
                )
              : Opacity(opacity: 1 - delta, child: child),
        );
        return moved;
      },
    );
  }
}

/// Places the selection bar above the selected span, or below it when there
/// is no room above, centred on it and kept on screen.
class _AnchorLayout extends SingleChildLayoutDelegate {
  _AnchorLayout(this.anchor, this.margin);

  /// From the drag's first to its last point; both sit mid-line.
  final Rect anchor;
  final EdgeInsets margin;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) => constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size child) {
    const gap = 24.0;
    var y = anchor.top - gap - child.height;
    if (y < margin.top) y = anchor.bottom + gap;
    final maxX = math.max(margin.left, size.width - child.width - margin.right);
    final maxY = math.max(margin.top, size.height - child.height - margin.bottom);
    return Offset((anchor.center.dx - child.width / 2).clamp(margin.left, maxX), y.clamp(margin.top, maxY));
  }

  @override
  bool shouldRelayout(_AnchorLayout old) => old.anchor != anchor || old.margin != margin;
}

/// Actions for selected text: copy, highlight in a colour, add a note.
class _SelectionBar extends StatelessWidget {
  const _SelectionBar({required this.onCopy, required this.onColor, required this.onNote});

  final VoidCallback onCopy;
  final ValueChanged<Color> onColor;
  final VoidCallback onNote;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = t.colors;
    final l = context.l10n;
    return Glass(
      radius: BorderRadius.circular(ReadrShape.enclosing(t.space.hitTarget / 2, t.space.xs)),
      padding: EdgeInsets.all(t.space.xs),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconBtn(icon: LucideIcons.copy, label: l.readerCopy, color: c.onChrome, onTap: onCopy),
          for (final col in DocumentInks.highlighters)
            Pressable(
              onTap: () => onColor(col),
              radius: BorderRadius.circular(99),
              pressedScale: 1.12,
              bulge: true,
              semanticLabel: l.readerHighlight,
              child: SizedBox.square(
                dimension: t.space.hitTarget,
                child: Center(
                  child: Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      color: col.withValues(alpha: 1),
                      shape: BoxShape.circle,
                      border: Border.all(color: c.onChrome.withValues(alpha: 0.3)),
                    ),
                  ),
                ),
              ),
            ),
          IconBtn(icon: LucideIcons.stickyNote, label: l.readerAddNote, color: c.onChrome, onTap: onNote),
        ],
      ),
    );
  }
}

/// Scroll mode's scrollbar for the whole book. Only a few sections are laid
/// out at a time, so the scroll view's own bar would measure those alone;
/// this one follows the position in the book and the estimated share of it
/// on screen. It shows while the text moves or the pointer is near; dragging
/// it shows where it will land and goes there on release.
class _BookScrollbar extends StatefulWidget {
  const _BookScrollbar({
    required this.at,
    required this.share,
    required this.color,
    required this.label,
    required this.onSeek,
  });

  /// Where the top of the view is in the book (0–1).
  final ValueListenable<double> at;

  /// Share of the book on screen.
  final double share;
  final Color color;
  final String Function(double) label;

  /// Goes to a fraction of the book.
  final ValueChanged<double> onSeek;

  @override
  State<_BookScrollbar> createState() => _BookScrollbarState();
}

class _BookScrollbarState extends State<_BookScrollbar> {
  bool _moving = false;
  bool _hover = false;
  double? _drag;
  Timer? _hide;

  @override
  void initState() {
    super.initState();
    widget.at.addListener(_moved);
  }

  @override
  void didUpdateWidget(_BookScrollbar old) {
    super.didUpdateWidget(old);
    if (old.at != widget.at) {
      old.at.removeListener(_moved);
      widget.at.addListener(_moved);
    }
  }

  @override
  void dispose() {
    widget.at.removeListener(_moved);
    _hide?.cancel();
    super.dispose();
  }

  void _moved() {
    if (!_moving) setState(() => _moving = true);
    _hide?.cancel();
    _hide = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) setState(() => _moving = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final m = context.motion;
    return LayoutBuilder(
      builder: (context, box) {
        final track = box.maxHeight;
        final thumb = (track * widget.share).clamp(math.min(40.0, track), track).toDouble();
        final travel = math.max(1.0, track - thumb);
        double fromY(double y) => ((y - thumb / 2) / travel).clamp(0.0, 1.0);
        // The thumb's travel covers the positions the top of the view can take.
        void seek(double t) => widget.onSeek(t * (1 - widget.share));
        final active = _drag != null || _hover;
        final shown = active || _moving;
        return MouseRegion(
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: IgnorePointer(
            ignoring: !shown,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragStart: (d) => setState(() => _drag = fromY(d.localPosition.dy)),
              onVerticalDragUpdate: (d) => setState(() => _drag = fromY(d.localPosition.dy)),
              onVerticalDragCancel: () => setState(() => _drag = null),
              onVerticalDragEnd: (_) {
                final t = _drag;
                setState(() => _drag = null);
                if (t != null) seek(t);
              },
              onTapUp: (d) => seek(fromY(d.localPosition.dy)),
              child: ValueListenableBuilder(
                valueListenable: widget.at,
                builder: (context, at, _) {
                  final t = _drag ?? (at / math.max(1e-6, 1 - widget.share)).clamp(0.0, 1.0);
                  return AnimatedOpacity(
                    opacity: shown ? 1 : 0,
                    duration: shown ? m.fast : m.medium,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned(
                          right: 4,
                          top: t * travel,
                          child: AnimatedContainer(
                            duration: m.fast,
                            width: active ? 8.0 : 5.0,
                            height: thumb,
                            decoration: BoxDecoration(
                              color: widget.color.withValues(alpha: active ? 0.7 : 0.45),
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ),
                        if (_drag != null)
                          Positioned(
                            right: 20,
                            top: t * travel + thumb / 2 - 14,
                            child: Badge(
                              label: Text(widget.label(t * (1 - widget.share))),
                              largeSize: 28,
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}

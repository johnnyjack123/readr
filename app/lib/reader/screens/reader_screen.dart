import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../app/providers.dart';
import '../../app/sync.dart';
import '../../core/design/tokens.dart';
import '../../core/util/format.dart';
import '../../core/widgets/widgets.dart';
import '../../data/models/models.dart';
import '../../features/common/cover.dart';
import '../../import/importer.dart';
import '../../l10n/l10n.dart';
import '../document/doc_model.dart';
import '../document/epub.dart';
import '../document/ocr_pages.dart';
import '../document/pdf_reflow.dart';
import '../document/pdfium.dart';
import '../document/text_sources.dart';
import '../document/zip_access.dart';
import 'comic_reader.dart';
import 'pdf_reader.dart';
import 'reflow_reader.dart';

enum _OpenError { gone, needsConversion, noFile, notLocal, download, unsupported, failed }

/// Opens a book with the reader that fits its format.
class ReaderScreen extends ConsumerStatefulWidget {
  const ReaderScreen({super.key, required this.bookId, this.jumpTo});

  final String bookId;

  /// Opens at this position instead of the saved progress (search results).
  final Locator? jumpTo;

  @override
  ConsumerState<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends ConsumerState<ReaderScreen> {
  Book? _book;
  Locator _initial = const Locator();
  Widget? _reader;
  _OpenError? _error;
  double? _progress;
  int _generation = 0;

  // Owned resources, released on close.
  PdfDocument? _pdf;
  ZipAccess? _zip;
  ReflowSource? _source;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _open());
  }

  ScaffoldMessengerState? _messenger;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _messenger = ScaffoldMessenger.maybeOf(context);
  }

  @override
  void dispose() {
    // Reader hints ("opened as reflow", "continue from other device") must
    // not linger over the screen we return to.
    _messenger?.clearSnackBars();
    _source?.dispose();
    _zip?.close();
    unawaited(_pdf?.dispose());
    super.dispose();
  }

  void _close() => context.canPop() ? context.pop() : context.go('/');

  /// The book's OCR text layer. A scan recognised after this device last
  /// synced brings it along now; without one (or offline) the PDF keeps
  /// only its own text.
  Future<TextLayer?> _textLayer(Book book) async {
    final hash = book.textLayerHash;
    if (hash == null) return null;
    final s = ref.read(servicesProvider);
    if (!s.blobs.isLocal(hash) && ref.read(syncProvider).signedIn) {
      if (mounted) setState(() => _progress = 0);
      await ref
          .read(syncProvider.notifier)
          .download(
            hash,
            onProgress: (p) {
              if (mounted) setState(() => _progress = p);
            },
          );
      _progress = null;
    }
    if (!s.blobs.isLocal(hash)) return null;
    return TextLayer.load(await s.blobs.read(hash));
  }

  Future<void> _open() async {
    final s = ref.read(servicesProvider);
    final book = ref.read(libraryRepoProvider).book(widget.bookId);
    if (book == null) {
      setState(() => _error = _OpenError.gone);
      return;
    }
    _book = book;
    final mine = ref.read(readingRepoProvider).myProgress(book.id);
    _initial = widget.jumpTo ?? mine?.locator ?? const Locator();
    final hash = book.readableHash;
    final format = book.readableFormat;

    if (format.needsConversion && book.convertedHash == null) {
      setState(() => _error = _OpenError.needsConversion);
      return;
    }
    if (hash == null) {
      setState(() => _error = _OpenError.noFile);
      return;
    }
    if (!s.blobs.isLocal(hash)) {
      final sync = ref.read(syncProvider.notifier);
      if (!ref.read(syncProvider).signedIn) {
        setState(() => _error = _OpenError.notLocal);
        return;
      }
      setState(() => _progress = 0);
      final ok = await sync.download(
        hash,
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
      );
      if (!mounted) return;
      if (!ok || !s.blobs.isLocal(hash)) {
        setState(() => _error = _OpenError.download);
        return;
      }
      _progress = null;
    }
    final path = kIsWeb ? null : s.blobs.pathOf(hash);
    Future<Uint8List> bytes() async => (await s.blobs.read(hash))!;

    try {
      switch (format) {
        case BookFormat.pdf:
          await ensurePdfium();
          _pdf = path != null
              ? await PdfDocument.openFile(path)
              : await PdfDocument.openData(await bytes(), sourceName: hash);
          unawaited(
            Importer(s, ref.read(libraryRepoProvider)).ensurePdfCover(book, _pdf!).catchError((Object e) {
              debugPrint('PDF cover failed: $e');
            }),
          );
          final layer = await _textLayer(book);
          // Search and selection in the page view find the recognised text.
          if (layer != null) _pdf!.useTextLayer(layer);
          _reader = PdfReaderScreen(
            book: book,
            document: _pdf!,
            initialPage: _initial.page ?? 1,
            onClose: _close,
            textLayer: layer,
          );
        case BookFormat.cbz:
          _zip = path != null ? ZipAccess.path(path) : ZipAccess.bytes(await bytes());
          _reader = ComicReader(
            book: book,
            zip: _zip!,
            pages: comicPages(_zip!),
            initialPage: _initial.page ?? 1,
            onClose: _close,
          );
        case BookFormat.epub || BookFormat.article:
          _zip = path != null ? ZipAccess.path(path) : ZipAccess.bytes(await bytes());
          final pkg = EpubPackage.open(_zip!);
          var layout = EpubLayout.fromJson(s.db.cacheGet(hash, 'epub.layout'));
          if (layout == null) {
            layout = await EpubLayout.build(
              pkg,
              onProgress: (p) {
                if (mounted) setState(() => _progress = p);
              },
            );
            s.db.cacheSet(hash, 'epub.layout', layout.toJson());
          }
          _source = EpubSource(pkg, layout);
          _reader = _reflow(book);
        case BookFormat.html:
          _source = BlocksSource.html(await bytes());
          _reader = _reflow(book);
        case BookFormat.md:
          _source = BlocksSource.markdown(await bytes());
          _reader = _reflow(book);
        case BookFormat.txt:
          _source = BlocksSource.plainText(await bytes());
          _reader = _reflow(book);
        default:
          _error = _OpenError.unsupported;
      }
    } on Object catch (e) {
      debugPrint('Open failed: $e');
      _error = _OpenError.failed;
    }
    if (!mounted) return;
    setState(() {});
    if (widget.jumpTo == null) _offerOtherDevice(book, mine);
  }

  Widget _reflow(Book book) => ReflowReader(
    key: ValueKey('reflow$_generation'),
    book: book,
    source: _source!,
    initial: _initial,
    onClose: _close,
  );

  /// Offers to jump when another device has read further more recently.
  void _offerOtherDevice(Book book, Progress? mine) {
    final item = ref.read(libraryItemProvider(book.id));
    final other = item?.aheadElsewhere;
    if (other == null || (mine != null && other.percent <= mine.percent + 0.002) || _reader == null) return;
    toast(
      context,
      context.l10n.readerOtherDevice(Fmt.percent(other.percent), other.deviceName),
      action: context.l10n.readerJump,
      onAction: () {
        if (!mounted) return;
        setState(() {
          _initial = other.locator;
          _generation++;
          final b = _book!;
          if (_source != null) {
            _reader = _reflow(b);
          } else if (_pdf != null) {
            _reader = PdfReaderScreen(
              key: ValueKey('pdf$_generation'),
              book: b,
              document: _pdf!,
              initialPage: other.locator.page ?? 1,
              onClose: _close,
            );
          } else if (_zip != null) {
            _reader = ComicReader(
              key: ValueKey('comic$_generation'),
              book: b,
              zip: _zip!,
              pages: comicPages(_zip!),
              initialPage: other.locator.page ?? 1,
              onClose: _close,
            );
          }
        });
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = t.colors;
    final m = context.motion;
    final l = context.l10n;
    final error = _error;
    final Widget body;
    if (error != null) {
      final message = switch (error) {
        _OpenError.gone => l.readerErrorGone,
        _OpenError.needsConversion => l.readerErrorNeedsConversion(_book?.readableFormat.label ?? ''),
        _OpenError.noFile => l.readerErrorNoFile,
        _OpenError.notLocal => l.readerErrorNotLocal,
        _OpenError.download => l.readerErrorDownload,
        _OpenError.unsupported => l.readerErrorUnsupported,
        _OpenError.failed => l.readerErrorFailed,
      };
      body = SafeArea(
        child: Stack(
          children: [
            EmptyState(icon: LucideIcons.bookX, title: l.readerErrorTitle, message: message),
            Positioned(
              left: t.space.sm,
              top: t.space.sm,
              child: IconBtn(icon: LucideIcons.chevronLeft, label: l.commonBack, onTap: _close),
            ),
          ],
        ),
      );
    } else if (_reader == null) {
      final book = _book;
      body = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (book != null)
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0.85, end: 1),
                duration: m.slow,
                curve: m.emphasized,
                builder: (context, v, child) => Transform.scale(scale: v, child: child),
                child: Cover(book: book, width: 140, height: 205),
              ),
            SizedBox(height: t.space.xl),
            SizedBox(
              width: 160,
              child: _progress == null ? const Skeleton(height: 4) : ProgressLine(value: _progress!),
            ),
            if (_progress != null) ...[
              SizedBox(height: t.space.sm),
              Text(
                _book != null && !ref.read(servicesProvider).blobs.isLocal(_book!.readableHash)
                    ? l.readerDownloading
                    : l.readerPreparing,
                style: t.text.caption.copyWith(color: c.onCanvasMuted),
              ),
            ],
          ],
        ),
      );
    } else {
      body = _reader!;
    }
    return Scaffold(
      backgroundColor: c.canvasBottom,
      body: CanvasBackground(
        child: AnimatedSwitcher(duration: m.medium, switchInCurve: m.enter, child: body),
      ),
    );
  }
}

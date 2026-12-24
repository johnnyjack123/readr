import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:pdfrx/pdfrx.dart';

import '../app/repositories.dart';
import '../app/services.dart';
import '../data/models/models.dart';
import '../reader/document/doc_model.dart';
import '../reader/document/epub.dart';
import '../reader/document/pdfium.dart';
import '../reader/document/text_sources.dart';
import '../reader/document/zip_access.dart';

class ImportReport {
  int added = 0;
  int duplicates = 0;

  /// Names of files that could not be imported.
  final failed = <String>[];
  String? lastBookId;
}

/// Natural sort ("page2" < "page10") for comic page names.
int naturalCompare(String a, String b) {
  final re = RegExp(r'(\d+)|(\D+)');
  final ma = re.allMatches(a.toLowerCase()).toList();
  final mb = re.allMatches(b.toLowerCase()).toList();
  for (var i = 0; i < ma.length && i < mb.length; i++) {
    final x = ma[i].group(0)!;
    final y = mb[i].group(0)!;
    final nx = int.tryParse(x);
    final ny = int.tryParse(y);
    final c = nx != null && ny != null ? nx.compareTo(ny) : x.compareTo(y);
    if (c != 0) return c;
  }
  return ma.length.compareTo(mb.length);
}

const _imageExt = {'jpg', 'jpeg', 'png', 'webp', 'gif', 'bmp', 'avif'};

/// Image entries of a comic archive in reading order.
List<String> comicPages(ZipAccess zip) =>
    zip.names.where((n) => !n.startsWith('__MACOSX') && _imageExt.contains(n.split('.').last.toLowerCase())).toList()
      ..sort(naturalCompare);

bool _isZip(Uint8List head) => head.length > 3 && head[0] == 0x50 && head[1] == 0x4B;

/// Re-encodes a cover to at most 600 px width JPEG – runs in an isolate.
Uint8List? shrinkCover(Uint8List bytes) {
  final image = img.decodeImage(bytes);
  if (image == null) return null;
  final resized = image.width > 600 ? img.copyResize(image, width: 600) : image;
  return img.encodeJpg(resized, quality: 84);
}

Uint8List _encodeBgra((Uint8List, int, int) raw) {
  final image = img.Image.fromBytes(
    width: raw.$2,
    height: raw.$3,
    bytes: raw.$1.buffer,
    numChannels: 4,
    order: img.ChannelOrder.bgra,
  );
  return img.encodeJpg(image, quality: 84);
}

String titleFromFileName(String name) {
  var base = name.contains('.') ? name.substring(0, name.lastIndexOf('.')) : name;
  base = base.replaceAll(RegExp(r'[_]+'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  return base.isEmpty ? name : base;
}

/// Brings files into the library: stores them content-addressed, extracts
/// metadata and a cover, and precomputes reader layouts so the first open is
/// instant.
/// Renders the first page of [doc] as a PNG cover, 600 px wide.
Future<Uint8List?> renderPdfCover(PdfDocument doc) async {
  if (doc.pages.isEmpty) return null;
  final page = doc.pages.first;
  const w = 600;
  final h = (w * page.height / page.width).round();
  final image = await page.render(
    fullWidth: w.toDouble(),
    fullHeight: h.toDouble(),
    width: w,
    height: h,
    backgroundColor: 0xFFFFFFFF,
  );
  if (image == null) return null;
  final raw = Uint8List.fromList(image.pixels);
  final width = image.width;
  final height = image.height;
  image.dispose();
  return compute(_encodeBgra, (raw, width, height));
}

class Importer {
  Importer(this.s, this.library);

  final AppServices s;
  final LibraryRepo library;

  Future<ImportReport> pickAndImport({
    String? dialogTitle,
    void Function(int done, int total, String name)? onProgress,
  }) async {
    final files = await FilePicker.pickFiles(
      dialogTitle: dialogTitle,
      type: FileType.custom,
      allowedExtensions: BookFormat.extensions,
    );
    final report = ImportReport();
    for (var i = 0; i < files.length; i++) {
      final f = files[i];
      onProgress?.call(i, files.length, f.name);
      await _guard(report, f.name, () async {
        final path = kIsWeb ? null : f.path;
        return importOne(
          f.name,
          path: path,
          // fsguard: allow(file_picker's bytes on the web, where there is no file system)
          bytes: path == null ? await f.readAsBytes() : null,
          size: await f.length() ?? 0,
        );
      });
    }
    onProgress?.call(files.length, files.length, '');
    return report;
  }

  /// Imports dropped or shared files (desktop drag & drop, share intents).
  Future<ImportReport> importPaths(List<(String name, String? path, Uint8List? bytes)> items) async {
    final report = ImportReport();
    for (final (name, path, bytes) in items) {
      await _guard(report, name, () => importOne(name, path: path, bytes: bytes, size: bytes?.length ?? 0));
    }
    return report;
  }

  Future<void> _guard(ImportReport report, String name, Future<(String, bool)> Function() run) async {
    try {
      final (id, dup) = await run();
      report.lastBookId = id;
      if (dup) {
        report.duplicates++;
      } else {
        report.added++;
      }
    } on Object catch (e, st) {
      debugPrint('Import of $name failed: $e\n$st');
      report.failed.add(name);
    }
  }

  /// Returns (book id, wasDuplicate).
  Future<(String, bool)> importOne(String name, {String? path, Uint8List? bytes, int size = 0}) async {
    final format = BookFormat.fromFileName(name);
    if (format == null) throw const FormatException('Unsupported file format');
    final hash = path != null ? await s.blobs.putPath(path, size) : await s.blobs.putBytes(bytes!);
    final existing = library.findByHash(hash);
    if (existing != null) return (existing.id, true);
    // Metadata comes from the stored copy: the picked file was readable only
    // for the copy (see FileStore.putPath).
    path = path == null ? null : s.blobs.pathOf(hash);

    final fields = <String, Object?>{
      'title': titleFromFileName(name),
      'format': format.name,
      'fileHash': hash,
      'fileName': name,
      'fileSize': size == 0 ? (bytes?.length ?? 0) : size,
      'mime': _mime(format),
    };

    Uint8List? cover;
    switch (format) {
      case BookFormat.pdf:
        cover = await _pdfMeta(hash, path, bytes, fields);
      case BookFormat.epub || BookFormat.article:
        cover = await _epubMeta(hash, path, bytes, fields);
      case BookFormat.html || BookFormat.txt || BookFormat.md:
        final data = bytes ?? await s.blobs.read(hash);
        final source = switch (format) {
          BookFormat.html => BlocksSource.html(data!),
          BookFormat.md => BlocksSource.markdown(data!),
          _ => BlocksSource.plainText(data!),
        };
        final firstHeading = source.toc.firstOrNull?.title;
        if (format != BookFormat.txt && firstHeading != null && firstHeading.length < 120) {
          fields['title'] = firstHeading;
        }
        _textStats(fields, source.totalChars);
      case BookFormat.cbz || BookFormat.cbr:
        cover = await _comicMeta(hash, path, bytes, fields);
      case BookFormat.mobi || BookFormat.azw3:
        // Readable after server conversion; nothing to extract locally.
        break;
    }
    if (cover != null) {
      final small = await compute(shrinkCover, cover);
      if (small != null) fields['coverHash'] = await s.blobs.putBytes(small);
    }
    return (library.addBook(fields), false);
  }

  void _textStats(Map<String, Object?> fields, int chars) {
    fields['charCount'] = chars;
    fields['wordCount'] = (chars / 6.2).round();
    fields['pageCount'] = (chars / 1800).ceil().clamp(1, 100000);
  }

  Future<Uint8List?> _pdfMeta(String hash, String? path, Uint8List? bytes, Map<String, Object?> fields) async {
    await ensurePdfium();
    final doc = path != null
        ? await PdfDocument.openFile(path)
        : await PdfDocument.openData(bytes ?? (await s.blobs.read(hash))!, sourceName: hash);
    try {
      fields['pageCount'] = doc.pages.length;
      return await renderPdfCover(doc);
    } finally {
      await doc.dispose();
    }
  }

  /// Gives a PDF that arrived without a cover (uploaded elsewhere, via the
  /// server) its title page as cover; the record syncs to other devices.
  Future<void> ensurePdfCover(Book book, PdfDocument doc) async {
    if (book.coverHash != null) return;
    final png = await renderPdfCover(doc);
    if (png == null) return;
    final small = await compute(shrinkCover, png);
    if (small == null) return;
    library.update(book.id, {'coverHash': await s.blobs.putBytes(small)});
  }

  Future<Uint8List?> _epubMeta(String hash, String? path, Uint8List? bytes, Map<String, Object?> fields) async {
    final zip = path != null ? ZipAccess.path(path) : ZipAccess.bytes(bytes ?? (await s.blobs.read(hash))!);
    try {
      final pkg = EpubPackage.open(zip);
      final m = pkg.meta;
      if (m.title != null) fields['title'] = m.title;
      if (m.authors.isNotEmpty) fields['author'] = m.authors.join(', ');
      if (m.date != null) fields['publishedDate'] = m.date!.length >= 10 ? m.date!.substring(0, 10) : m.date;
      fields['publisher'] = m.publisher;
      fields['language'] = m.language;
      fields['description'] = m.description;
      fields['subjects'] = m.subjects;
      if (m.isbn != null) fields['isbn'] = m.isbn;
      final layout = await EpubLayout.build(pkg);
      s.db.cacheSet(hash, 'epub.layout', layout.toJson());
      _textStats(fields, layout.sections.fold(0, (a, b) => a + b.$4));
      return pkg.coverBytes();
    } finally {
      zip.close();
    }
  }

  Future<Uint8List?> _comicMeta(String hash, String? path, Uint8List? bytes, Map<String, Object?> fields) async {
    final data = bytes ?? (path == null ? await s.blobs.read(hash) : null);
    if (data != null && !_isZip(data)) return null;
    final zip = path != null ? ZipAccess.path(path) : ZipAccess.bytes(data!);
    try {
      final pages = comicPages(zip);
      fields['pageCount'] = pages.length;
      // A .cbr that is really a zip can be read directly.
      if (fields['format'] == BookFormat.cbr.name) fields['format'] = BookFormat.cbz.name;
      return pages.isEmpty ? null : zip.read(pages.first);
    } on FormatException {
      return null;
    } finally {
      zip.close();
    }
  }

  static String _mime(BookFormat f) => switch (f) {
    BookFormat.pdf => 'application/pdf',
    BookFormat.epub || BookFormat.article => 'application/epub+zip',
    BookFormat.html => 'text/html',
    BookFormat.txt => 'text/plain',
    BookFormat.md => 'text/markdown',
    BookFormat.cbz => 'application/vnd.comicbook+zip',
    BookFormat.cbr => 'application/vnd.comicbook-rar',
    BookFormat.mobi => 'application/x-mobipocket-ebook',
    BookFormat.azw3 => 'application/vnd.amazon.ebook',
  };
}

/// Suggested collections from EPUB subjects: subject → book ids, only for
/// subjects shared by at least two books and not yet a collection.
Map<String, List<String>> collectionSuggestions(List<Book> books, List<String> existingNames) {
  final lower = existingNames.map((n) => n.toLowerCase()).toSet();
  final map = <String, List<String>>{};
  for (final b in books) {
    for (final raw in b.subjects) {
      final subject = raw.split(RegExp(r'[/>;,]')).last.trim();
      if (subject.length < 3 || subject.length > 32 || lower.contains(subject.toLowerCase())) continue;
      final key = subject[0].toUpperCase() + subject.substring(1);
      map.putIfAbsent(key, () => []).add(b.id);
    }
  }
  map.removeWhere((_, ids) => ids.length < 2);
  return map;
}

/// Section count helper kept here so the importer and readers agree.
int estimatePages(ReflowSource source) => (source.totalChars / 1800).ceil();

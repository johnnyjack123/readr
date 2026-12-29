import '../../l10n/l10n.dart';
import '../sync/record_store.dart';

/// Record type names (docs/SYNC.md §4).
abstract final class RecordTypes {
  static const book = 'book';
  static const collection = 'collection';
  static const bookmark = 'bookmark';
  static const annotation = 'annotation';
  static const progress = 'progress';
  static const session = 'session';
  static const conflict = 'conflict';
}

enum BookFormat {
  pdf('PDF'),
  epub('EPUB'),
  html('HTML'),
  article(null),
  txt(null),
  md('Markdown'),
  cbz(null),
  cbr(null),
  mobi('MOBI'),
  azw3('Kindle');

  const BookFormat(this._name);

  /// Product name of the format; generic kinds are translated instead.
  final String? _name;

  String get label =>
      _name ??
      switch (this) {
        article => L10n.current.formatArticle,
        txt => L10n.current.formatText,
        _ => L10n.current.formatComic,
      };

  static BookFormat? parse(String? s) => BookFormat.values.where((f) => f.name == s).firstOrNull;

  /// Guesses the format from a file name.
  static BookFormat? fromFileName(String name) {
    final ext = name.split('.').last.toLowerCase();
    return switch (ext) {
      'pdf' => pdf,
      'epub' => epub,
      'html' || 'htm' || 'xhtml' => html,
      'txt' => txt,
      'md' || 'markdown' => md,
      'cbz' => cbz,
      'cbr' => cbr,
      'mobi' || 'prc' => mobi,
      'azw3' || 'azw' => azw3,
      _ => null,
    };
  }

  static const extensions = [
    'pdf', 'epub', 'html', 'htm', 'xhtml', 'txt', 'md', 'markdown', 'cbz', 'cbr', //
    'mobi', 'prc', 'azw3', 'azw',
  ];

  /// Pages are fixed rectangles (no reflow of the original layout).
  bool get isFixedLayout => this == pdf || this == cbz || this == cbr;

  bool get isComic => this == cbz || this == cbr;

  /// Readable only after server-side conversion (unless it is a disguised zip).
  bool get needsConversion => this == mobi || this == azw3 || this == cbr;
}

/// A position in a document (docs/SYNC.md §5).
class Locator {
  const Locator({this.page, this.section, this.offset, this.y});

  factory Locator.fromJson(Map<String, Object?>? json) {
    if (json == null) return const Locator();
    int? i(String k) => (json[k] as num?)?.toInt();
    return Locator(page: i('page'), section: i('section'), offset: i('offset'), y: (json['y'] as num?)?.toDouble());
  }

  /// 1-based page for fixed-layout documents.
  final int? page;

  /// Reading section and plain-text offset for reflowable documents.
  final int? section;
  final int? offset;

  /// Vertical fraction within a page.
  final double? y;

  bool get isEmpty => page == null && section == null;

  Map<String, Object?> toJson() => {
    if (page != null) 'page': page,
    if (section != null) 'section': section,
    if (offset != null) 'offset': offset,
    if (y != null) 'y': double.parse(y!.toStringAsFixed(4)),
  };
}

class Book {
  Book(this.r);

  final SyncRecord r;

  String get id => r.id;
  String get title => r.str('title') ?? L10n.current.bookUntitled;
  String? get author => r.str('author');
  BookFormat get format => BookFormat.parse(r.str('format')) ?? BookFormat.pdf;
  String? get fileHash => r.str('fileHash');
  String get fileName => r.str('fileName') ?? title;
  int get fileSize => r.integer('fileSize') ?? 0;
  String? get coverHash => r.str('coverHash');
  int? get pageCount => r.integer('pageCount');
  int? get charCount => r.integer('charCount');
  int? get wordCount => r.integer('wordCount');
  String? get publishedDate => r.str('publishedDate');
  String? get publisher => r.str('publisher');
  String? get language => r.str('language');
  String? get description => r.str('description');

  /// From the book's metadata, digits only; used to find a cover online.
  String? get isbn => r.str('isbn');
  List<String> get subjects => r.list<String>('subjects');
  String? get sourceUrl => r.str('sourceUrl');
  String? get siteName => r.str('siteName');
  int get addedAt => r.integer('addedAt') ?? 0;
  bool get favorite => r.flag('favorite');
  int? get finishedAt => r.integer('finishedAt');
  String? get convertedHash => r.str('convertedHash');
  BookFormat? get convertedFormat => BookFormat.parse(r.str('convertedFormat'));
  String? get textLayerHash => r.str('textLayerHash');

  /// File and format the readers should open (the conversion if present).
  String? get readableHash => convertedHash ?? fileHash;
  BookFormat get readableFormat => convertedFormat ?? format;

  Set<String> get collectionIds => {
    for (final e in r.fields.entries)
      if (e.key.startsWith('col.') && e.value == true) e.key.substring(4),
  };

  /// Estimated minutes for the whole book at ~250 words per minute.
  int? get estimatedMinutes {
    final words = wordCount ?? (charCount != null ? charCount! ~/ 6 : null);
    if (words != null) return (words / 250).ceil();
    final pages = pageCount;
    return pages == null ? null : pages * 2;
  }
}

class Collection {
  Collection(this.r);

  final SyncRecord r;

  String get id => r.id;
  String get name => r.str('name') ?? L10n.current.collectionUnnamed;
  String? get color => r.str('color');
  String? get emoji => r.str('emoji');

  /// Name with its emoji, as tabs, filters and badges show it.
  String get label => emoji == null ? name : '$emoji $name';
  double get sort => (r.number('sort') ?? 0).toDouble();
}

class Bookmark {
  Bookmark(this.r);

  final SyncRecord r;

  String get id => r.id;
  String get bookId => r.str('bookId') ?? '';
  Locator get locator => Locator.fromJson(r.map('locator'));
  double get percent => (r.number('percent') ?? 0).toDouble();
  int? get page => r.integer('page');
  String? get label => r.str('label');
  int get createdAt => r.integer('createdAt') ?? 0;
}

enum AnnotationKind { ink, highlight, textbox, note }

class Annotation {
  Annotation(this.r);

  final SyncRecord r;

  String get id => r.id;
  String get bookId => r.str('bookId') ?? '';
  AnnotationKind get kind =>
      AnnotationKind.values.where((k) => k.name == r.str('kind')).firstOrNull ?? AnnotationKind.ink;
  Locator get locator => Locator.fromJson(r.map('locator'));
  int? get page => r.integer('page');
  String? get color => r.str('color');
  double get width => (r.number('width') ?? 0.004).toDouble();
  String get tool => r.str('tool') ?? 'pen';
  List<double> get points => r.list<num>('points').map((n) => n.toDouble()).toList();
  List<double> get rect => r.list<num>('rect').map((n) => n.toDouble()).toList();
  String? get text => r.str('text');
  double get fontSize => (r.number('fontSize') ?? 0.025).toDouble();
  String? get note => r.str('note');
  int get createdAt => r.integer('createdAt') ?? 0;

  /// Text range for reflowable highlights.
  int? get start => (r.map('locator')?['start'] as num?)?.toInt();
  int? get end => (r.map('locator')?['end'] as num?)?.toInt();
  String? get quote => r.map('locator')?['quote'] as String?;
}

class Progress {
  Progress(this.r);

  final SyncRecord r;

  String get bookId => r.str('bookId') ?? '';
  String get device => r.str('device') ?? '';
  String get deviceName => r.str('deviceName') ?? L10n.current.progressOtherDevice;
  Locator get locator => Locator.fromJson(r.map('locator'));
  double get percent => (r.number('percent') ?? 0).toDouble().clamp(0, 1);
  int? get page => r.integer('page');
  int? get pageCount => r.integer('pageCount');
  int get updatedAt => r.integer('updatedAt') ?? 0;

  static String idFor(String bookId, String device) => '$bookId:$device';
}

class ReadingSession {
  ReadingSession(this.r);

  final SyncRecord r;

  String get bookId => r.str('bookId') ?? '';
  int get start => r.integer('start') ?? 0;
  int get end => r.integer('end') ?? start;
  int get seconds => r.integer('seconds') ?? 0;
  int get pagesTurned => r.integer('pagesTurned') ?? 0;
  double get endPercent => (r.number('endPercent') ?? 0).toDouble();
}

import 'package:uuid/uuid.dart';

import '../data/models/models.dart';
import 'services.dart';

const _uuid = Uuid();

int _now() => DateTime.now().millisecondsSinceEpoch;

/// Books and collections.
class LibraryRepo {
  LibraryRepo(this.s);

  final AppServices s;

  Book? book(String id) {
    final r = s.records.get(RecordTypes.book, id);
    return r == null || r.deleted ? null : Book(r);
  }

  Book? findByHash(String hash) {
    for (final r in s.records.list(RecordTypes.book)) {
      if (r.str('fileHash') == hash) return Book(r);
    }
    return null;
  }

  String addBook(Map<String, Object?> fields) {
    final id = _uuid.v4();
    s.records.put(RecordTypes.book, id, {'addedAt': _now(), 'favorite': false, ...fields});
    return id;
  }

  void update(String id, Map<String, Object?> changes) => s.records.put(RecordTypes.book, id, changes);

  void toggleFavorite(Book b) => update(b.id, {'favorite': !b.favorite});

  void setFinished(String id, bool finished) => update(id, {'finishedAt': finished ? _now() : null});

  void delete(String id) => s.records.delete(RecordTypes.book, id);

  void setInCollection(String bookId, String collectionId, bool member) =>
      update(bookId, {'col.$collectionId': member});

  String createCollection(String name, {String? emoji, double? sort}) {
    final id = _uuid.v4();
    s.records.put(RecordTypes.collection, id, {
      'name': name.trim(),
      'emoji': emoji,
      'color': null,
      'sort': sort ?? _now().toDouble(),
      'createdAt': _now(),
    });
    return id;
  }

  void updateCollection(String id, Map<String, Object?> changes) => s.records.put(RecordTypes.collection, id, changes);

  void deleteCollection(String id) => s.records.delete(RecordTypes.collection, id);
}

/// Progress, bookmarks, annotations and reading sessions.
class ReadingRepo {
  ReadingRepo(this.s);

  final AppServices s;

  Progress? myProgress(String bookId) {
    final r = s.records.get(RecordTypes.progress, Progress.idFor(bookId, s.device));
    return r == null ? null : Progress(r);
  }

  void saveProgress(String bookId, Locator locator, {required double percent, int? page, int? pageCount}) {
    s.records.put(RecordTypes.progress, Progress.idFor(bookId, s.device), {
      'bookId': bookId,
      'device': s.device,
      'deviceName': s.deviceName,
      'locator': locator.toJson(),
      'percent': double.parse(percent.clamp(0, 1).toStringAsFixed(5)),
      'page': page,
      'pageCount': pageCount,
      'updatedAt': _now(),
    });
  }

  String addBookmark(String bookId, Locator locator, {required double percent, int? page, String? label}) {
    final id = _uuid.v4();
    s.records.put(RecordTypes.bookmark, id, {
      'bookId': bookId,
      'locator': locator.toJson(),
      'percent': percent,
      'page': page,
      'label': label,
      'createdAt': _now(),
    });
    return id;
  }

  void removeBookmark(String id) => s.records.delete(RecordTypes.bookmark, id);

  String addAnnotation(String bookId, Map<String, Object?> fields) {
    final id = _uuid.v4();
    s.records.put(RecordTypes.annotation, id, {'bookId': bookId, 'createdAt': _now(), ...fields});
    return id;
  }

  void updateAnnotation(String id, Map<String, Object?> changes) => s.records.put(RecordTypes.annotation, id, changes);

  void deleteAnnotation(String id) => s.records.delete(RecordTypes.annotation, id);

  void restoreAnnotation(String id) => s.records.put(RecordTypes.annotation, id, {'deleted': false});

  /// Records a finished reading session; sessions shorter than 5 s are noise.
  void logSession({
    required String bookId,
    required DateTime start,
    required DateTime end,
    required int pagesTurned,
    required double startPercent,
    required double endPercent,
  }) {
    final seconds = end.difference(start).inSeconds;
    if (seconds < 5) return;
    s.records.put(RecordTypes.session, _uuid.v4(), {
      'bookId': bookId,
      'device': s.device,
      'start': start.millisecondsSinceEpoch,
      'end': end.millisecondsSinceEpoch,
      'seconds': seconds,
      'pagesTurned': pagesTurned,
      'startPercent': startPercent,
      'endPercent': endPercent,
    });
  }
}

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models/models.dart';
import 'repositories.dart';
import 'services.dart';
import 'settings.dart';

/// Overridden in `main()` with the initialised services.
final servicesProvider = Provider<AppServices>((ref) => throw UnimplementedError());

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(SettingsNotifier.new);

class SettingsNotifier extends Notifier<AppSettings> {
  static const _key = 'settings';

  @override
  AppSettings build() => AppSettings.fromJson(ref.read(servicesProvider).readJson(_key));

  void update(AppSettings Function(AppSettings s) change) {
    state = change(state);
    ref.read(servicesProvider).writeJson(_key, state.toJson());
  }
}

final libraryRepoProvider = Provider((ref) => LibraryRepo(ref.watch(servicesProvider)));
final readingRepoProvider = Provider((ref) => ReadingRepo(ref.watch(servicesProvider)));

final booksProvider = StreamProvider<List<Book>>((ref) {
  final store = ref.watch(servicesProvider).records;
  return store.watch(RecordTypes.book).map((rs) => rs.map(Book.new).toList());
});

final collectionsProvider = StreamProvider<List<Collection>>((ref) {
  final store = ref.watch(servicesProvider).records;
  return store
      .watch(RecordTypes.collection)
      .map((rs) => rs.map(Collection.new).toList()..sort((a, b) => a.sort.compareTo(b.sort)));
});

final progressListProvider = StreamProvider<List<Progress>>((ref) {
  final store = ref.watch(servicesProvider).records;
  return store.watch(RecordTypes.progress).map((rs) => rs.map(Progress.new).toList());
});

final sessionsProvider = StreamProvider<List<ReadingSession>>((ref) {
  final store = ref.watch(servicesProvider).records;
  return store.watch(RecordTypes.session).map((rs) => rs.map(ReadingSession.new).toList());
});

final localHashesProvider = StreamProvider<Set<String>>((ref) async* {
  final blobs = ref.watch(servicesProvider).blobs;
  yield blobs.localHashes();
  await for (final _ in blobs.changes) {
    yield blobs.localHashes();
  }
});

final bookmarksProvider = StreamProvider.family<List<Bookmark>, String>((ref, bookId) {
  final store = ref.watch(servicesProvider).records;
  return store
      .watch(RecordTypes.bookmark, bookId: bookId)
      .map((rs) => rs.map(Bookmark.new).toList()..sort((a, b) => a.percent.compareTo(b.percent)));
});

final annotationsProvider = StreamProvider.family<List<Annotation>, String>((ref, bookId) {
  final store = ref.watch(servicesProvider).records;
  return store
      .watch(RecordTypes.annotation, bookId: bookId)
      .map((rs) => rs.map(Annotation.new).toList()..sort((a, b) => a.createdAt.compareTo(b.createdAt)));
});

/// A book joined with everything the library and feed display about it.
class LibraryItem {
  LibraryItem({
    required this.book,
    required this.mine,
    required this.others,
    required this.readingSeconds,
    required this.isLocal,
  });

  final Book book;

  /// This device's progress.
  final Progress? mine;

  /// Progress of other devices, newest first.
  final List<Progress> others;
  final int readingSeconds;
  final bool isLocal;

  /// Furthest known progress across devices (what the user perceives).
  double get percent {
    var p = mine?.percent ?? 0;
    for (final o in others) {
      if (o.percent > p) p = o.percent;
    }
    return p;
  }

  bool get isFinished => book.finishedAt != null || percent >= 0.995;
  bool get isStarted => percent > 0.001 || readingSeconds > 0;

  int get lastOpened {
    var t = mine?.updatedAt ?? 0;
    for (final o in others) {
      if (o.updatedAt > t) t = o.updatedAt;
    }
    return t;
  }

  /// Another device is noticeably further and more recent than this one.
  Progress? get aheadElsewhere {
    final m = mine;
    for (final o in others) {
      if (m == null || (o.updatedAt > m.updatedAt && (o.percent - m.percent).abs() > 0.005)) {
        return o;
      }
    }
    return null;
  }
}

final libraryProvider = Provider<AsyncValue<List<LibraryItem>>>((ref) {
  final services = ref.watch(servicesProvider);
  final books = ref.watch(booksProvider);
  final progress = ref.watch(progressListProvider).value ?? const [];
  final sessions = ref.watch(sessionsProvider).value ?? const [];
  final local = ref.watch(localHashesProvider).value ?? const {};
  return books.whenData((books) {
    final seconds = <String, int>{};
    for (final s in sessions) {
      seconds[s.bookId] = (seconds[s.bookId] ?? 0) + s.seconds;
    }
    final byBook = <String, List<Progress>>{};
    for (final p in progress) {
      byBook.putIfAbsent(p.bookId, () => []).add(p);
    }
    return [
      for (final b in books)
        () {
          final ps = byBook[b.id] ?? const <Progress>[];
          final mine = ps.where((p) => p.device == services.device).firstOrNull;
          final others = ps.where((p) => p.device != services.device).toList()
            ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
          return LibraryItem(
            book: b,
            mine: mine,
            others: others,
            readingSeconds: seconds[b.id] ?? 0,
            isLocal: local.contains(b.readableHash),
          );
        }(),
    ];
  });
});

final libraryItemProvider = Provider.family<LibraryItem?, String>((ref, id) {
  final items = ref.watch(libraryProvider).value;
  return items?.where((i) => i.book.id == id).firstOrNull;
});

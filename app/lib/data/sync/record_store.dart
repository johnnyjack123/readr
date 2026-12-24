import 'dart:async';
import 'dart:convert';

import 'package:collection/collection.dart';

import '../db/database.dart';
import 'hlc.dart';

const _deepEq = DeepCollectionEquality();

/// One syncable record: a last-writer-wins map with a clock per field
/// (docs/SYNC.md §3).
class SyncRecord {
  SyncRecord({
    required this.type,
    required this.id,
    Map<String, Object?>? fields,
    Map<String, String>? clocks,
    Map<String, String?>? pending,
  }) : fields = fields ?? {},
       clocks = clocks ?? {},
       pending = pending ?? {};

  final String type;
  final String id;
  final Map<String, Object?> fields;
  final Map<String, String> clocks;

  /// Locally changed fields not yet acknowledged by the server, mapped to the
  /// clock they were edited from (the conflict-detection base).
  final Map<String, String?> pending;

  bool get deleted => fields['deleted'] == true;

  String? str(String key) {
    final v = fields[key];
    return v is String && v.isNotEmpty ? v : null;
  }

  num? number(String key) {
    final v = fields[key];
    return v is num ? v : null;
  }

  int? integer(String key) => number(key)?.toInt();

  bool flag(String key) => fields[key] == true;

  Map<String, Object?>? map(String key) {
    final v = fields[key];
    return v is Map ? v.cast<String, Object?>() : null;
  }

  List<T> list<T>(String key) {
    final v = fields[key];
    return v is List ? v.whereType<T>().toList() : <T>[];
  }

  /// Most recent clock of any field.
  String get updated => clocks.values.fold('', (a, b) => b.compareTo(a) > 0 ? b : a);

  Map<String, Object?> toWire() => {'type': type, 'id': id, 'fields': fields, 'clocks': clocks};

  static SyncRecord fromWire(Map<String, Object?> json) => SyncRecord(
    type: json['type']! as String,
    id: json['id']! as String,
    fields: (json['fields'] as Map? ?? {}).cast<String, Object?>(),
    clocks: (json['clocks'] as Map? ?? {}).cast<String, String>(),
  );
}

/// A pending local change ready to be pushed.
class PendingChange {
  PendingChange(this.type, this.id, this.fields, this.clocks, this.base);

  final String type;
  final String id;
  final Map<String, Object?> fields;
  final Map<String, String> clocks;
  final Map<String, String?> base;

  Map<String, Object?> toWire() => {'type': type, 'id': id, 'fields': fields, 'clocks': clocks, 'base': base};
}

/// Local source of truth for all synced data.
///
/// Every mutation goes through [put] (local edit) or [mergeRemote] (server
/// data); both are field-wise LWW merges, so applying the same data twice or
/// in any order converges to the same state.
class RecordStore {
  RecordStore(this.db, this.hlc);

  final ReadrDb db;
  final Hlc hlc;
  final _changes = StreamController<Set<String>>.broadcast(sync: false);

  /// Emits the set of record types touched by each committed change.
  Stream<Set<String>> get changes => _changes.stream;

  final _localWrites = StreamController<void>.broadcast();

  /// Emits after every local edit; the sync engine debounces on it.
  Stream<void> get localWrites => _localWrites.stream;

  SyncRecord? get(String type, String id) {
    final rows = db.raw.select('SELECT fields, clocks, pending FROM records WHERE type = ? AND id = ?', [type, id]);
    if (rows.isEmpty) return null;
    final r = rows.first;
    return _decode(type, id, r['fields'] as String, r['clocks'] as String, r['pending'] as String);
  }

  List<SyncRecord> list(String type, {String? bookId, bool includeDeleted = false}) {
    final where = StringBuffer('type = ?');
    final args = <Object?>[type];
    if (bookId != null) {
      where.write(' AND book_id = ?');
      args.add(bookId);
    }
    if (!includeDeleted) where.write(' AND deleted = 0');
    final rows = db.raw.select('SELECT id, fields, clocks, pending FROM records WHERE $where', args);
    return [
      for (final r in rows)
        _decode(type, r['id'] as String, r['fields'] as String, r['clocks'] as String, r['pending'] as String),
    ];
  }

  /// Live query that re-emits whenever records of [type] change.
  Stream<List<SyncRecord>> watch(String type, {String? bookId}) async* {
    yield list(type, bookId: bookId);
    await for (final types in changes) {
      if (types.contains(type)) yield list(type, bookId: bookId);
    }
  }

  /// Applies a local edit. Unchanged values are ignored so no-op writes never
  /// create sync traffic.
  SyncRecord put(String type, String id, Map<String, Object?> changes) {
    final rec = db.transaction(() {
      final existing = get(type, id);
      final rec = existing ?? SyncRecord(type: type, id: id);
      final values = {...changes};
      if (existing == null) values.putIfAbsent('deleted', () => false);
      var touched = false;
      for (final e in values.entries) {
        final had = rec.clocks.containsKey(e.key);
        if (had && _deepEq.equals(rec.fields[e.key], e.value)) continue;
        if (!rec.pending.containsKey(e.key)) rec.pending[e.key] = rec.clocks[e.key];
        rec.fields[e.key] = e.value;
        rec.clocks[e.key] = hlc.now();
        touched = true;
      }
      if (touched) {
        _write(rec);
        db.kvSet('hlc', hlc.last);
      }
      return touched ? rec : null;
    });
    if (rec != null) {
      _changes.add({type});
      _localWrites.add(null);
    }
    return rec ?? get(type, id)!;
  }

  void delete(String type, String id) => put(type, id, {'deleted': true});

  /// Merges records received from the server. Returns the touched types.
  Set<String> mergeRemote(Iterable<SyncRecord> remote) {
    final touched = <String>{};
    db.transaction(() {
      for (final r in remote) {
        for (final c in r.clocks.values) {
          hlc.receive(c);
        }
        final local = get(r.type, r.id) ?? SyncRecord(type: r.type, id: r.id);
        var changed = false;
        for (final key in r.clocks.keys) {
          final rc = r.clocks[key]!;
          final lc = local.clocks[key] ?? '';
          if (rc.compareTo(lc) > 0) {
            local.fields[key] = r.fields[key];
            local.clocks[key] = rc;
            // The server already holds something newer than our edit.
            local.pending.remove(key);
            changed = true;
          }
        }
        if (changed) {
          _write(local);
          touched.add(r.type);
        }
      }
      db.kvSet('hlc', hlc.last);
    });
    if (touched.isNotEmpty) _changes.add(touched);
    return touched;
  }

  List<PendingChange> pendingChanges({int limit = 500}) {
    final rows = db.raw.select("SELECT type, id, fields, clocks, pending FROM records WHERE pending != '{}' LIMIT ?", [
      limit,
    ]);
    return [
      for (final r in rows)
        () {
          final rec = _decode(
            r['type'] as String,
            r['id'] as String,
            r['fields'] as String,
            r['clocks'] as String,
            r['pending'] as String,
          );
          final keys = rec.pending.keys;
          return PendingChange(
            rec.type,
            rec.id,
            {for (final k in keys) k: rec.fields[k]},
            {for (final k in keys) k: rec.clocks[k]!},
            {...rec.pending},
          );
        }(),
    ];
  }

  /// Clears pending markers for fields whose clock still equals the pushed
  /// clock; fields edited again meanwhile stay pending.
  void acknowledge(List<PendingChange> sent) {
    db.transaction(() {
      for (final s in sent) {
        final rec = get(s.type, s.id);
        if (rec == null) continue;
        var changed = false;
        for (final e in s.clocks.entries) {
          if (rec.clocks[e.key] == e.value && rec.pending.containsKey(e.key)) {
            rec.pending.remove(e.key);
            changed = true;
          }
        }
        if (changed) _write(rec);
      }
    });
  }

  int get pendingCount => db.raw.select("SELECT COUNT(*) AS n FROM records WHERE pending != '{}'").first['n'] as int;

  void _write(SyncRecord r) {
    db.raw.execute(
      'INSERT INTO records(type, id, fields, clocks, pending, book_id, deleted, updated) '
      'VALUES(?, ?, ?, ?, ?, ?, ?, ?) '
      'ON CONFLICT(type, id) DO UPDATE SET fields = excluded.fields, clocks = excluded.clocks, '
      'pending = excluded.pending, book_id = excluded.book_id, deleted = excluded.deleted, '
      'updated = excluded.updated',
      [
        r.type,
        r.id,
        jsonEncode(r.fields),
        jsonEncode(r.clocks),
        jsonEncode(r.pending),
        r.fields['bookId'] as String?,
        r.deleted ? 1 : 0,
        r.updated,
      ],
    );
  }

  SyncRecord _decode(String type, String id, String fields, String clocks, String pending) => SyncRecord(
    type: type,
    id: id,
    fields: (jsonDecode(fields) as Map).cast<String, Object?>(),
    clocks: (jsonDecode(clocks) as Map).cast<String, String>(),
    pending: (jsonDecode(pending) as Map).cast<String, String?>(),
  );

  /// Sum of `session.seconds` per book, computed inside SQLite.
  Map<String, int> readingSecondsByBook() {
    final rows = db.raw.select(
      "SELECT book_id, SUM(json_extract(fields, '\$.seconds')) AS s FROM records "
      "WHERE type = 'session' AND deleted = 0 GROUP BY book_id",
    );
    return {
      for (final r in rows)
        if (r['book_id'] != null) r['book_id'] as String: (r['s'] as num? ?? 0).toInt(),
    };
  }

  /// Forgets every record, synced or not (signing out of the web app).
  void clear() {
    final types = {for (final r in db.raw.select('SELECT DISTINCT type FROM records')) r['type'] as String};
    db.raw.execute('DELETE FROM records');
    db.raw.execute('DELETE FROM doc_cache');
    if (types.isNotEmpty) _changes.add(types);
  }

  void dispose() {
    unawaited(_changes.close());
    unawaited(_localWrites.close());
  }
}

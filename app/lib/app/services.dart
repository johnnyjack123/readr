import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../data/db/database.dart';
import '../data/db/open_db.dart';
import '../data/files/file_store.dart';
import '../data/sync/hlc.dart';
import '../data/sync/record_store.dart';

/// Blob store plus an SQLite index of which blobs exist locally, so "is this
/// book offline?" is a cheap query instead of a file-system probe per book.
class Blobs {
  Blobs(this.db, this.store);

  final ReadrDb db;
  final FileStore store;
  final _changes = StreamController<void>.broadcast();

  Stream<void> get changes => _changes.stream;

  Set<String> localHashes() => {for (final r in db.raw.select('SELECT hash FROM local_files')) r['hash'] as String};

  bool isLocal(String? hash) =>
      hash != null && db.raw.select('SELECT 1 FROM local_files WHERE hash = ?', [hash]).isNotEmpty;

  Future<String> putBytes(Uint8List bytes) async {
    final hash = await store.putBytes(bytes);
    _index(hash, bytes.length);
    return hash;
  }

  Future<String> putPath(String path, int size) async {
    final hash = await store.putPath(path);
    _index(hash, size);
    return hash;
  }

  Future<Uint8List?> read(String hash) => store.read(hash);

  // fsguard: allow(FileStore.openRead, which reads through the app's guard)
  Future<Stream<List<int>>?> openRead(String hash) => store.openRead(hash);

  /// Stores a download; false when the data does not match [hash].
  Future<bool> putStream(Stream<List<int>> data, String hash) async {
    var size = 0;
    final ok = await store.putStream(
      data.map((c) {
        size += c.length;
        return c;
      }),
      hash,
    );
    if (ok) _index(hash, size);
    return ok;
  }

  int? sizeOf(String hash) {
    final rows = db.raw.select('SELECT size FROM local_files WHERE hash = ?', [hash]);
    return rows.isEmpty ? null : (rows.first['size'] as num).toInt();
  }

  String? pathOf(String hash) => store.pathOf(hash);

  Future<void> delete(String hash) async {
    await store.delete(hash);
    db.raw.execute('DELETE FROM local_files WHERE hash = ?', [hash]);
    _changes.add(null);
  }

  /// Removes every local blob and its index entry.
  Future<void> clear() async {
    await store.clear();
    db.raw.execute('DELETE FROM local_files');
    _changes.add(null);
  }

  int get indexedBytes =>
      (db.raw.select('SELECT COALESCE(SUM(size), 0) AS s FROM local_files').first['s'] as num).toInt();

  void _index(String hash, int size) {
    db.raw.execute('INSERT OR IGNORE INTO local_files(hash, size, added) VALUES(?, ?, ?)', [
      hash,
      size,
      DateTime.now().millisecondsSinceEpoch,
    ]);
    _changes.add(null);
  }
}

/// Long-lived singletons created once before the UI starts.
class AppServices {
  AppServices._(this.db, this.records, this.blobs, this.device, this.deviceName);

  final ReadrDb db;
  final RecordStore records;
  final Blobs blobs;

  /// 8-hex-char node id of this installation (HLC node, progress record id).
  final String device;
  final String deviceName;

  static Future<AppServices> init() async {
    final db = await openReadrDb();
    var device = db.kvGet('device');
    if (device == null) {
      final rnd = Random.secure();
      device = List.generate(8, (_) => rnd.nextInt(16).toRadixString(16)).join();
      db.kvSet('device', device);
    }
    final hlc = Hlc(device, last: db.kvGet('hlc'));
    final records = RecordStore(db, hlc);
    final files = await FileStore.open();
    return AppServices._(db, records, Blobs(db, files), device, _deviceName());
  }

  /// Stored with sessions and progress on the server, so it stays in English
  /// whatever the UI language is.
  static String _deviceName() {
    if (kIsWeb) return 'Browser';
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => 'Android',
      TargetPlatform.iOS => 'iPhone/iPad',
      TargetPlatform.windows => 'Windows PC',
      TargetPlatform.macOS => 'Mac',
      TargetPlatform.linux => 'Linux PC',
      TargetPlatform.fuchsia => 'Device',
    };
  }

  Map<String, Object?> readJson(String key) {
    final raw = db.kvGet(key);
    if (raw == null) return {};
    try {
      return (jsonDecode(raw) as Map).cast<String, Object?>();
    } on FormatException {
      return {};
    }
  }

  void writeJson(String key, Map<String, Object?> value) => db.kvSet(key, jsonEncode(value));
}

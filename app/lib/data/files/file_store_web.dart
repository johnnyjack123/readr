import 'dart:typed_data';

import 'package:idb_shim/idb_browser.dart';

import 'file_store.dart';

const _store = 'files';

Future<FileStore> openFileStore() async {
  final db = await idbFactoryBrowser.open(
    'readr_files',
    version: 1,
    onUpgradeNeeded: (e) {
      if (!e.database.objectStoreNames.contains(_store)) {
        e.database.createObjectStore(_store);
      }
    },
  );
  return _WebFileStore(db);
}

/// IndexedDB-backed blobs; browsers keep them out of the JS heap until read.
class _WebFileStore extends FileStore {
  _WebFileStore(this.db);

  final Database db;

  @override
  Future<bool> has(String hash) async {
    final txn = db.transaction(_store, idbModeReadOnly);
    final n = await txn.objectStore(_store).count(hash);
    await txn.completed;
    return n > 0;
  }

  @override
  String? pathOf(String hash) => null;

  @override
  Future<String> putBytes(Uint8List bytes) async {
    final hash = FileStore.hashBytes(bytes);
    if (await has(hash)) return hash;
    final txn = db.transaction(_store, idbModeReadWrite);
    await txn.objectStore(_store).put(bytes, hash);
    await txn.completed;
    return hash;
  }

  @override
  Future<String> putPath(String path) => throw UnsupportedError('No file system paths on the web');

  @override
  Future<Uint8List?> read(String hash) async {
    final txn = db.transaction(_store, idbModeReadOnly);
    final v = await txn.objectStore(_store).getObject(hash);
    await txn.completed;
    if (v is Uint8List) return v;
    if (v is List) return Uint8List.fromList(v.cast<int>());
    return null;
  }

  @override
  Future<Stream<List<int>>?> openRead(String hash) async {
    final bytes = await read(hash);
    return bytes == null ? null : Stream.value(bytes);
  }

  @override
  Future<bool> putStream(Stream<List<int>> data, String expectedHash) async {
    final builder = BytesBuilder(copy: false);
    await for (final chunk in data) {
      builder.add(chunk);
    }
    final bytes = builder.takeBytes();
    if (FileStore.hashBytes(bytes) != expectedHash) return false;
    await putBytes(bytes);
    return true;
  }

  @override
  Future<void> delete(String hash) async {
    final txn = db.transaction(_store, idbModeReadWrite);
    await txn.objectStore(_store).delete(hash);
    await txn.completed;
  }

  @override
  Future<void> clear() async {
    final txn = db.transaction(_store, idbModeReadWrite);
    await txn.objectStore(_store).clear();
    await txn.completed;
  }

  @override
  Future<int> totalBytes() async {
    final txn = db.transaction(_store, idbModeReadOnly);
    final keys = await txn.objectStore(_store).getAllKeys();
    await txn.completed;
    var total = 0;
    for (final k in keys) {
      total += (await read(k as String))?.length ?? 0;
    }
    return total;
  }
}

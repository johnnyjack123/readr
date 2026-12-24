import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:fsguard/fsguard.dart';
import 'package:path/path.dart' as p;

import '../data_dir.dart';
import 'app_guard.dart';
import 'file_store.dart';

Future<FileStore> openFileStore() async => openFileStoreIn(await appGuard(), await appDataDir());

/// The store in [dataDir], working through [guard] (built by `buildAppGuard`
/// for the same folder). Tests open one in a folder of their own.
@visibleForTesting
FileStore openFileStoreIn(Guard guard, String dataDir) => _NativeFileStore(guard, dataDir).._dropLeftovers();

/// Blobs live in `<data>/files/<first two hex digits>/<sha256>`. Every access
/// goes through the app's fsguard [Guard] (see `app_guard.dart`).
class _NativeFileStore extends FileStore {
  _NativeFileStore(this.guard, this.dataDir) : root = p.join(dataDir, filesFolder);

  final Guard guard;
  final String dataDir;
  final String root;

  static final _hash = RegExp(r'^[0-9a-f]{64}$');

  /// Files this size or larger are read in a background isolate.
  static const _bigFile = 4 * 1024 * 1024;

  /// Hashes come from records and from the server: anything but a sha256
  /// digest could point outside the store.
  String _path(String hash) {
    if (!_hash.hasMatch(hash)) throw ArgumentError.value(hash, 'hash', 'not a sha256 digest');
    return p.join(root, hash.substring(0, 2), hash);
  }

  /// Reading treats a malformed hash as a file that is not there.
  String? _readPath(String hash) => _hash.hasMatch(hash) ? _path(hash) : null;

  /// Removes partial files of downloads and imports that were interrupted.
  void _dropLeftovers() {
    for (final e in guard.listDir(root)) {
      if (e.kind == EntryKind.file && e.name.endsWith(_partSuffix)) guard.deleteFile(e.path);
    }
  }

  @override
  Future<bool> has(String hash) async {
    final path = _readPath(hash);
    return path != null && guard.exists(path);
  }

  @override
  String? pathOf(String hash) {
    final path = _readPath(hash);
    if (path == null || !guard.exists(path)) return null;
    // Readers (pdfium, archive) open the returned path themselves.
    guard.check('read', path);
    return path;
  }

  @override
  Future<String> putBytes(Uint8List bytes) async {
    final hash = FileStore.hashBytes(bytes);
    final target = _path(hash);
    if (!guard.exists(target)) {
      // Atomic: the guard writes a temporary sibling and renames it.
      guard.write(target, bytes, overwrite: false, createParents: true);
    }
    return hash;
  }

  @override
  Future<String> putPath(String path) => _copyInIsolate(dataDir, path);

  @override
  Future<Uint8List?> read(String hash) async {
    final path = _readPath(hash);
    if (path == null || !guard.exists(path)) return null;
    if (guard.metadata(path).size < _bigFile) return guard.read(path);
    return _readInIsolate(dataDir, path);
  }

  @override
  Future<Stream<List<int>>?> openRead(String hash) async {
    final path = _readPath(hash);
    if (path == null || !guard.exists(path)) return null;
    return _chunks(path);
  }

  Stream<List<int>> _chunks(String path) async* {
    final file = guard.open(path);
    try {
      while (true) {
        final chunk = file.read(_chunk);
        if (chunk.isEmpty) break;
        yield chunk;
      }
    } finally {
      file.close();
    }
  }

  @override
  Future<bool> putStream(Stream<List<int>> data, String expectedHash) async {
    final target = _path(expectedHash);
    if (guard.exists(target)) {
      await data.drain<void>();
      return true;
    }
    final tmp = _partPath(root);
    final file = guard.open(tmp, 'x');
    final digest = _DigestSink();
    final hasher = sha256.startChunkedConversion(digest);
    try {
      await for (final chunk in data) {
        file.write(chunk);
        hasher.add(chunk);
      }
    } catch (_) {
      file.close();
      guard.deleteFile(tmp);
      rethrow;
    } finally {
      hasher.close();
    }
    file.close();
    if (digest.value.toString() != expectedHash) {
      guard.deleteFile(tmp);
      return false;
    }
    _adopt(guard, tmp, target);
    return true;
  }

  @override
  Future<void> delete(String hash) async {
    final path = _path(hash);
    if (guard.exists(path)) guard.deleteFile(path);
  }

  /// Deletes file by file instead of a recursive delete: the store's folders
  /// hold only blobs, and nothing else can be swept away with them.
  @override
  Future<void> clear() async {
    for (final e in guard.listDir(root)) {
      if (e.kind == EntryKind.dir) {
        for (final f in guard.listDir(e.path)) {
          guard.deleteFile(f.path);
        }
        guard.deleteDir(e.path);
      } else {
        guard.deleteFile(e.path);
      }
    }
  }

  @override
  Future<int> totalBytes() => _totalBytesInIsolate(dataDir);
}

// Work that would stall the UI runs in an isolate with its own guard. These
// are top-level, so the closures sent to the isolate capture no store (and
// no guard, which cannot cross isolates).

/// Hashing and copying a large book.
Future<String> _copyInIsolate(String dataDir, String source) => Isolate.run(() => _copyIn(dataDir, source));

Future<Uint8List> _readInIsolate(String dataDir, String path) => Isolate.run(() {
  final guard = buildAppGuard(dataDir);
  try {
    return guard.read(path);
  } finally {
    guard.close();
  }
});

Future<int> _totalBytesInIsolate(String dataDir) => Isolate.run(() {
  final guard = buildAppGuard(dataDir);
  try {
    var total = 0;
    for (final e in guard.listDir(p.join(dataDir, filesFolder))) {
      if (e.kind != EntryKind.dir) continue;
      for (final f in guard.listDir(e.path)) {
        if (f.kind == EntryKind.file) total += guard.metadata(f.path).size;
      }
    }
    return total;
  } finally {
    guard.close();
  }
});

const _chunk = 256 * 1024;
const _partSuffix = '.part';

/// A fresh temporary name in the store's top folder.
String _partPath(String root) {
  final random = Random.secure();
  final id = base64Url.encode(List.generate(12, (_) => random.nextInt(256))).replaceAll('=', '');
  return p.join(root, 'incoming-$id$_partSuffix');
}

/// Moves a complete temporary file to its hash, or drops it when the blob is
/// already there.
void _adopt(Guard guard, String tmp, String target) {
  if (guard.exists(target)) {
    guard.deleteFile(tmp);
    return;
  }
  guard.createDir(p.dirname(target), existOk: true);
  guard.rename(tmp, target);
}

/// Copies a file the user picked into the store, hashing it on the way, and
/// returns the hash. Runs in an isolate with its own guard; the picked file
/// is readable only for this copy.
String _copyIn(String dataDir, String source) {
  final guard = buildAppGuard(dataDir);
  final grant = guard.grant(source);
  try {
    final root = p.join(dataDir, filesFolder);
    final tmp = _partPath(root);
    final digest = _DigestSink();
    final hasher = sha256.startChunkedConversion(digest);
    final from = guard.open(source);
    final to = guard.open(tmp, 'x');
    try {
      while (true) {
        final chunk = from.read(_chunk);
        if (chunk.isEmpty) break;
        to.write(chunk);
        hasher.add(chunk);
      }
    } catch (_) {
      to.close();
      guard.deleteFile(tmp);
      rethrow;
    } finally {
      from.close();
      hasher.close();
    }
    to.close();
    final hash = digest.value.toString();
    _adopt(guard, tmp, p.join(root, hash.substring(0, 2), hash));
    return hash;
  } finally {
    grant.revoke();
    guard.close();
  }
}

class _DigestSink implements Sink<Digest> {
  late Digest value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}

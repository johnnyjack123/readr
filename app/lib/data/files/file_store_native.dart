import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import '../data_dir.dart';
import 'file_store.dart';
import 'fs_guard.dart';

Future<FileStore> openFileStore() async {
  final base = await appDataDir();
  final root = p.join(base.path, 'files');
  await FsGuard.createDir(root);
  return _NativeFileStore(root);
}

class _NativeFileStore extends FileStore {
  _NativeFileStore(this.root);

  final String root;

  static final _hash = RegExp(r'^[0-9a-f]{64}$');

  /// Hashes come from records and from the server: anything but a sha256
  /// digest could point outside the store.
  String _path(String hash) {
    if (!_hash.hasMatch(hash)) throw ArgumentError.value(hash, 'hash', 'not a sha256 digest');
    return p.join(root, hash.substring(0, 2), hash);
  }

  /// Reading treats a malformed hash as a file that is not there.
  String? _readPath(String hash) => _hash.hasMatch(hash) ? _path(hash) : null;

  @override
  Future<bool> has(String hash) async {
    final path = _readPath(hash);
    return path != null && await File(path).exists();
  }

  @override
  String? pathOf(String hash) {
    final path = _readPath(hash);
    return path != null && File(path).existsSync() ? path : null;
  }

  @override
  Future<String> putBytes(Uint8List bytes) async {
    final hash = FileStore.hashBytes(bytes);
    final target = File(_path(hash));
    if (!await target.exists()) {
      await FsGuard.createDir(target.parent.path);
      final tmp = '${target.path}.part';
      await FsGuard.writeBytes(tmp, bytes, flush: true);
      await FsGuard.rename(tmp, target.path);
    }
    return hash;
  }

  @override
  Future<String> putPath(String path) async {
    final source = File(path);
    final hash = (await sha256.bind(source.openRead()).first).toString();
    final target = File(_path(hash));
    if (!await target.exists()) {
      await FsGuard.createDir(target.parent.path);
      final tmp = '${target.path}.part';
      await FsGuard.copy(source.path, tmp);
      await FsGuard.rename(tmp, target.path);
    }
    return hash;
  }

  @override
  Future<Uint8List?> read(String hash) async {
    final path = _readPath(hash);
    if (path == null) return null;
    final f = File(path);
    return await f.exists() ? f.readAsBytes() : null;
  }

  @override
  Future<Stream<List<int>>?> openRead(String hash) async {
    final path = _readPath(hash);
    if (path == null) return null;
    final f = File(path);
    return await f.exists() ? f.openRead() : null;
  }

  @override
  Future<bool> putStream(Stream<List<int>> data, String expectedHash) async {
    final target = File(_path(expectedHash));
    if (await target.exists()) {
      await data.drain<void>();
      return true;
    }
    await FsGuard.createDir(target.parent.path);
    final tmp = '${target.path}.part';
    final sink = FsGuard.openWrite(tmp);
    final digest = _DigestSink();
    final hasher = sha256.startChunkedConversion(digest);
    try {
      await for (final chunk in data) {
        sink.add(chunk);
        hasher.add(chunk);
      }
    } finally {
      await sink.close();
      hasher.close();
    }
    if (digest.value.toString() != expectedHash) {
      await FsGuard.delete(tmp);
      return false;
    }
    await FsGuard.rename(tmp, target.path);
    return true;
  }

  @override
  Future<void> delete(String hash) async {
    await FsGuard.delete(_path(hash));
  }

  @override
  Future<void> clear() async {
    await for (final e in Directory(root).list()) {
      await FsGuard.delete(e.path, recursive: true);
    }
  }

  @override
  Future<int> totalBytes() async {
    var total = 0;
    await for (final e in Directory(root).list(recursive: true)) {
      if (e is File) total += await e.length();
    }
    return total;
  }
}

class _DigestSink implements Sink<Digest> {
  late Digest value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}

import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import '../data_dir.dart';
import 'file_store.dart';

Future<FileStore> openFileStore() async {
  final base = await appDataDir();
  final root = Directory(p.join(base.path, 'files'));
  await root.create(recursive: true);
  return _NativeFileStore(root.path);
}

class _NativeFileStore extends FileStore {
  _NativeFileStore(this.root);

  final String root;

  String _path(String hash) => p.join(root, hash.substring(0, 2), hash);

  @override
  Future<bool> has(String hash) => File(_path(hash)).exists();

  @override
  String? pathOf(String hash) {
    final path = _path(hash);
    return File(path).existsSync() ? path : null;
  }

  @override
  Future<String> putBytes(Uint8List bytes) async {
    final hash = FileStore.hashBytes(bytes);
    final target = File(_path(hash));
    if (!await target.exists()) {
      await target.parent.create(recursive: true);
      final tmp = File('${target.path}.part');
      await tmp.writeAsBytes(bytes, flush: true);
      await tmp.rename(target.path);
    }
    return hash;
  }

  @override
  Future<String> putPath(String path) async {
    final source = File(path);
    final hash = (await sha256.bind(source.openRead()).first).toString();
    final target = File(_path(hash));
    if (!await target.exists()) {
      await target.parent.create(recursive: true);
      final tmp = File('${target.path}.part');
      await source.copy(tmp.path);
      await tmp.rename(target.path);
    }
    return hash;
  }

  @override
  Future<Uint8List?> read(String hash) async {
    final f = File(_path(hash));
    return await f.exists() ? f.readAsBytes() : null;
  }

  @override
  Future<Stream<List<int>>?> openRead(String hash) async {
    final f = File(_path(hash));
    return await f.exists() ? f.openRead() : null;
  }

  @override
  Future<bool> putStream(Stream<List<int>> data, String expectedHash) async {
    final target = File(_path(expectedHash));
    if (await target.exists()) {
      await data.drain<void>();
      return true;
    }
    await target.parent.create(recursive: true);
    final tmp = File('${target.path}.part');
    final sink = tmp.openWrite();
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
      await tmp.delete();
      return false;
    }
    await tmp.rename(target.path);
    return true;
  }

  @override
  Future<void> delete(String hash) async {
    final f = File(_path(hash));
    if (await f.exists()) await f.delete();
  }

  @override
  Future<void> clear() async {
    await for (final e in Directory(root).list()) {
      await e.delete(recursive: true);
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

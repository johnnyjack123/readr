import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'file_store_native.dart' if (dart.library.js_interop) 'file_store_web.dart' as impl;

/// Content-addressed blob storage (books, covers, text layers), keyed by the
/// sha256 of the content so identical files are stored once and sync is
/// idempotent.
abstract class FileStore {
  static Future<FileStore> open() => impl.openFileStore();

  Future<bool> has(String hash);

  /// Stores [bytes] and returns their hash.
  Future<String> putBytes(Uint8List bytes);

  /// Copies a file from the local file system (native only) without loading
  /// it into memory; returns its hash.
  Future<String> putPath(String path);

  Future<Uint8List?> read(String hash);

  /// Streams a stored blob in chunks (uploads of large books stay out of
  /// RAM on native platforms). Null when missing.
  Future<Stream<List<int>>?> openRead(String hash);

  /// Stores streamed data that must hash to [expectedHash]; anything else is
  /// discarded and reported as false (a truncated or corrupt download).
  Future<bool> putStream(Stream<List<int>> data, String expectedHash);

  /// Absolute path of a stored blob, or null on the web / when missing.
  /// Native readers open files by path so they can stream instead of
  /// loading whole books into RAM.
  String? pathOf(String hash);

  Future<void> delete(String hash);

  /// Removes every stored blob.
  Future<void> clear();

  Future<int> totalBytes();

  static String hashBytes(List<int> bytes) => sha256.convert(bytes).toString();
}

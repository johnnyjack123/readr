import 'dart:typed_data';

import 'package:archive/archive.dart';

/// Random access to entries of a zip (EPUB, CBZ, article packages).
///
/// On native platforms the archive is read from disk on demand and every
/// entry is decompressed into a fresh buffer that is released after use, so
/// opening a 300 MB comic does not put 300 MB into RAM.
class ZipAccess {
  ZipAccess._(this._archive, this._stream);

  /// Opens a zip from a file path (native) without reading it fully.
  factory ZipAccess.path(String path) {
    final stream = InputFileStream(path);
    return ZipAccess._(ZipDecoder().decodeStream(stream), stream);
  }

  /// Opens a zip held in memory (web).
  factory ZipAccess.bytes(Uint8List bytes) => ZipAccess._(ZipDecoder().decodeBytes(bytes), null);

  final Archive _archive;
  final InputFileStream? _stream;
  late final Map<String, ArchiveFile> _byLowerName = {
    for (final f in _archive.files)
      if (f.isFile) f.name.toLowerCase(): f,
  };

  Iterable<String> get names => _archive.files.where((f) => f.isFile).map((f) => f.name);

  bool contains(String name) => _byLowerName.containsKey(name.toLowerCase());

  /// Decompressed bytes of [name] (case-insensitive), or null.
  Uint8List? read(String name) {
    final f = _archive.findFile(name) ?? _byLowerName[name.toLowerCase()];
    if (f == null) return null;
    final out = OutputMemoryStream();
    f.writeContent(out);
    return out.getBytes();
  }

  void close() {
    _stream?.closeSync();
  }
}

import 'dart:io';

import 'package:path/path.dart' as p;

/// Thrown when code tries to change something outside readr's own folders.
class FsGuardViolation implements Exception {
  FsGuardViolation(this.path, this.action);

  final String path;
  final String action;

  @override
  String toString() => "FsGuardViolation: refused to $action outside readr's own folders: $path";
}

/// The one gate for every change the app makes on disk.
///
/// Writing, creating, renaming, copying onto and deleting are only allowed
/// inside the app's own folders (its data folder, registered by
/// `appDataDir`). Anything else – a bug that builds a wrong path, a file
/// hash from the server that climbs out with "..", a link pointing
/// elsewhere – fails with [FsGuardViolation] before it touches the disk.
///
/// Reading stays free: importing reads the files the user picked. Code that
/// imports `dart:io` changes files only through here; a test
/// (`test/fs_guard_test.dart`) checks that.
abstract final class FsGuard {
  static final _roots = <String>{};

  /// Creates [dir] (with its parents) and lets the app change files below it.
  static Future<void> createRoot(String dir) async {
    await Directory(dir).create(recursive: true);
    allow(dir);
  }

  /// Lets the app change files below [dir], which must exist.
  static void allow(String dir) => _roots.add(_canonical(dir));

  /// Returns [path] if it lies strictly inside a registered folder (the
  /// folder itself is never changed through here).
  static String check(String path, [String action = 'change']) {
    final target = _canonical(path);
    for (final root in _roots) {
      if (p.isWithin(root, target)) return path;
    }
    throw FsGuardViolation(path, action);
  }

  /// The absolute path with the links in its existing part resolved, so a
  /// link inside a root that points elsewhere is judged by where it leads.
  /// Case-insensitive file systems compare in lower case.
  static String _canonical(String path) {
    var at = p.normalize(p.absolute(path));
    final rest = <String>[];
    String resolved;
    while (true) {
      if (FileSystemEntity.typeSync(at, followLinks: false) != FileSystemEntityType.notFound) {
        try {
          resolved = p.joinAll([File(at).resolveSymbolicLinksSync(), ...rest.reversed]);
          break;
        } on FileSystemException {
          // Unreadable: judge the path as written.
        }
      }
      final parent = p.dirname(at);
      if (parent == at) {
        resolved = p.normalize(p.absolute(path));
        break;
      }
      rest.add(p.basename(at));
      at = parent;
    }
    return Platform.isWindows || Platform.isMacOS ? resolved.toLowerCase() : resolved;
  }

  // The async ones report a refusal as a failed future, like a disk error.

  static Future<void> writeBytes(String path, List<int> bytes, {bool flush = false}) async {
    await File(check(path, 'write')).writeAsBytes(bytes, flush: flush);
  }

  static IOSink openWrite(String path) => File(check(path, 'write')).openWrite();

  /// Copies [from] (read anywhere) onto [to] (inside).
  static Future<void> copy(String from, String to) async {
    await File(from).copy(check(to, 'write'));
  }

  /// Moves within the app's folders: both ends must be inside.
  static Future<void> rename(String from, String to) async {
    await File(check(from, 'move')).rename(check(to, 'move'));
  }

  static Future<void> createDir(String path) async {
    await Directory(check(path, 'create')).create(recursive: true);
  }

  static Future<void> delete(String path, {bool recursive = false}) async {
    final type = await FileSystemEntity.type(check(path, 'delete'), followLinks: false);
    switch (type) {
      case FileSystemEntityType.notFound:
        return;
      case FileSystemEntityType.directory:
        await Directory(path).delete(recursive: recursive);
      case FileSystemEntityType.link:
        await Link(path).delete();
      default:
        await File(path).delete();
    }
  }
}

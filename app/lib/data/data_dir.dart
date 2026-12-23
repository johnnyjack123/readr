import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'files/fs_guard.dart';

/// Directory for the database and book files on native platforms.
///
/// `READR_DATA_DIR` overrides it, so a second copy of the app (a test build,
/// a portable install) can run with its own library.
Future<Directory> appDataDir() async {
  final override = Platform.environment['READR_DATA_DIR'];
  final dir = override != null && override.isNotEmpty ? Directory(override) : await getApplicationSupportDirectory();
  // The app's own folder: whatever it writes or deletes lies below it.
  await FsGuard.createRoot(dir.path);
  return dir;
}

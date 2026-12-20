import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Directory for the database and book files on native platforms.
///
/// `READR_DATA_DIR` overrides it, so a second copy of the app (a test build,
/// a portable install) can run with its own library.
Future<Directory> appDataDir() async {
  final override = Platform.environment['READR_DATA_DIR'];
  final dir = override != null && override.isNotEmpty ? Directory(override) : await getApplicationSupportDirectory();
  await dir.create(recursive: true);
  return dir;
}

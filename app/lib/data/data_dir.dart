import 'dart:io' show Platform;

import 'package:fsguard/fsguard.dart';
import 'package:path_provider/path_provider.dart';

import 'files/app_guard.dart';

/// Folder for the database and book files on native platforms.
///
/// `READR_DATA_DIR` overrides it, so a second copy of the app (a test build,
/// a portable install) can run with its own library.
Future<String> appDataDir() async {
  final override = Platform.environment['READR_DATA_DIR'];
  if (override != null && override.isNotEmpty) return override;
  return (await getApplicationSupportDirectory()).path;
}

Guard? _guard;

/// The app's file guard for [appDataDir]; registering it creates the folders.
Future<Guard> appGuard() async => _guard ??= buildAppGuard(await appDataDir());

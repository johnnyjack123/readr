import 'package:path/path.dart' as p;
import 'package:sqlite3/common.dart';
import 'package:sqlite3/sqlite3.dart';

import '../data_dir.dart';
import '../files/fs_guard.dart';

Future<CommonDatabase> openRaw() async {
  final dir = await appDataDir();
  // SQLite writes the file itself; the path is checked like any other.
  return sqlite3.open(FsGuard.check(p.join(dir.path, 'readr.db'), 'open'));
}

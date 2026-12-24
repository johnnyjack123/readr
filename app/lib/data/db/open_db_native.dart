import 'package:path/path.dart' as p;
import 'package:sqlite3/common.dart';
import 'package:sqlite3/sqlite3.dart';

import '../data_dir.dart';

Future<CommonDatabase> openRaw() async {
  final guard = await appGuard();
  final path = p.join(await appDataDir(), 'readr.db');
  // SQLite opens the file (and its journal) itself; the guard checks the path first.
  guard.check('open:w', path);
  return sqlite3.open(path);
}

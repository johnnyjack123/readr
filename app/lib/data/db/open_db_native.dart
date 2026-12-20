import 'package:path/path.dart' as p;
import 'package:sqlite3/common.dart';
import 'package:sqlite3/sqlite3.dart';

import '../data_dir.dart';

Future<CommonDatabase> openRaw() async {
  final dir = await appDataDir();
  return sqlite3.open(p.join(dir.path, 'readr.db'));
}

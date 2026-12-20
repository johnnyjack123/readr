import 'database.dart';
import 'open_db_native.dart' if (dart.library.js_interop) 'open_db_web.dart' as impl;

/// Opens (and migrates) the app database for the current platform.
Future<ReadrDb> openReadrDb() async {
  final db = ReadrDb(await impl.openRaw());
  db.migrate();
  return db;
}

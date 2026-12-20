import 'package:sqlite3/wasm.dart';

/// On the web SQLite runs as WebAssembly with an IndexedDB-backed file system.
Future<CommonDatabase> openRaw() async {
  final sqlite = await WasmSqlite3.loadFromUrlString('sqlite3.wasm');
  final fs = await IndexedDbFileSystem.open(dbName: 'readr');
  sqlite.registerVirtualFileSystem(fs, makeDefault: true);
  return sqlite.open('/readr.db');
}

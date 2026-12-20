import 'package:sqlite3/common.dart';

/// Thin wrapper around the SQLite connection: schema migrations, a key-value
/// table and transactions. SQLite keeps data on disk (IndexedDB on the web),
/// so memory use stays flat no matter how large the library grows.
class ReadrDb {
  ReadrDb(this.raw);

  final CommonDatabase raw;

  static const _schemaVersion = 1;

  void migrate() {
    try {
      raw.execute('PRAGMA journal_mode = WAL');
    } on Object {
      // The web VFS has no shared memory; rollback journal is fine there.
    }
    raw.execute('PRAGMA foreign_keys = ON');
    final version = raw.select('PRAGMA user_version').first.columnAt(0) as int;
    if (version < 1) {
      raw.execute('''
        CREATE TABLE IF NOT EXISTS records (
          type TEXT NOT NULL,
          id TEXT NOT NULL,
          fields TEXT NOT NULL,
          clocks TEXT NOT NULL,
          pending TEXT NOT NULL DEFAULT '{}',
          book_id TEXT,
          deleted INTEGER NOT NULL DEFAULT 0,
          updated TEXT NOT NULL,
          PRIMARY KEY (type, id)
        )''');
      raw.execute('CREATE INDEX IF NOT EXISTS idx_records_book ON records(type, book_id)');
      raw.execute("CREATE INDEX IF NOT EXISTS idx_records_pending ON records(type) WHERE pending != '{}'");
      raw.execute('CREATE TABLE IF NOT EXISTS kv (key TEXT PRIMARY KEY, value TEXT NOT NULL)');
      raw.execute('''
        CREATE TABLE IF NOT EXISTS doc_cache (
          book_id TEXT NOT NULL,
          key TEXT NOT NULL,
          value TEXT NOT NULL,
          PRIMARY KEY (book_id, key)
        )''');
      raw.execute('''
        CREATE TABLE IF NOT EXISTS local_files (
          hash TEXT PRIMARY KEY,
          size INTEGER NOT NULL,
          added INTEGER NOT NULL
        )''');
    }
    raw.execute('PRAGMA user_version = $_schemaVersion');
  }

  String? kvGet(String key) {
    final rows = raw.select('SELECT value FROM kv WHERE key = ?', [key]);
    return rows.isEmpty ? null : rows.first['value'] as String;
  }

  void kvSet(String key, String value) {
    raw.execute('INSERT INTO kv(key, value) VALUES(?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value', [
      key,
      value,
    ]);
  }

  void kvDelete(String key) => raw.execute('DELETE FROM kv WHERE key = ?', [key]);

  String? cacheGet(String bookId, String key) {
    final rows = raw.select('SELECT value FROM doc_cache WHERE book_id = ? AND key = ?', [bookId, key]);
    return rows.isEmpty ? null : rows.first['value'] as String;
  }

  void cacheSet(String bookId, String key, String value) {
    raw.execute(
      'INSERT INTO doc_cache(book_id, key, value) VALUES(?, ?, ?) '
      'ON CONFLICT(book_id, key) DO UPDATE SET value = excluded.value',
      [bookId, key, value],
    );
  }

  void cacheClear(String bookId) => raw.execute('DELETE FROM doc_cache WHERE book_id = ?', [bookId]);

  /// Runs [body] atomically; nested calls join the outer transaction.
  T transaction<T>(T Function() body) {
    if (!raw.autocommit) return body();
    raw.execute('BEGIN');
    try {
      final result = body();
      raw.execute('COMMIT');
      return result;
    } catch (_) {
      raw.execute('ROLLBACK');
      rethrow;
    }
  }
}

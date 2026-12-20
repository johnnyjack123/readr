/**
 * Ordered schema migrations. Index `i` upgrades the database from `user_version = i`
 * to `i + 1`. Never edit a released entry; append a new one instead.
 */
export const MIGRATIONS: readonly string[] = [
  `
  CREATE TABLE meta (
    key   TEXT PRIMARY KEY,
    value TEXT NOT NULL
  );

  CREATE TABLE users (
    id            TEXT PRIMARY KEY,
    username      TEXT NOT NULL UNIQUE COLLATE NOCASE,
    display_name  TEXT NOT NULL,
    password_hash TEXT NOT NULL,
    is_admin      INTEGER NOT NULL DEFAULT 0,
    created_at    INTEGER NOT NULL
  );

  CREATE TABLE sessions (
    id           TEXT PRIMARY KEY,
    user_id      TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    device_name  TEXT NOT NULL,
    created_at   INTEGER NOT NULL,
    last_seen_at INTEGER NOT NULL,
    revoked_at   INTEGER
  );
  CREATE INDEX sessions_user ON sessions(user_id);

  CREATE TABLE records (
    user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    type    TEXT NOT NULL,
    id      TEXT NOT NULL,
    fields  TEXT NOT NULL,
    clocks  TEXT NOT NULL,
    seq     INTEGER NOT NULL,
    PRIMARY KEY (user_id, type, id)
  );
  CREATE INDEX records_user_seq ON records(user_id, seq);
  CREATE INDEX records_book_source ON records(user_id, json_extract(fields, '$.sourceUrl')) WHERE type = 'book';
  CREATE INDEX records_book_file ON records(user_id, json_extract(fields, '$.fileHash')) WHERE type = 'book';

  CREATE TABLE user_seq (
    user_id TEXT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
    seq     INTEGER NOT NULL
  );

  CREATE TABLE files (
    user_id    TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    hash       TEXT NOT NULL,
    size       INTEGER NOT NULL,
    mime       TEXT NOT NULL,
    name       TEXT,
    created_at INTEGER NOT NULL,
    PRIMARY KEY (user_id, hash)
  );

  CREATE TABLE conversions (
    user_id    TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    src_hash   TEXT NOT NULL,
    dst_hash   TEXT NOT NULL,
    format     TEXT NOT NULL,
    file_name  TEXT NOT NULL,
    created_at INTEGER NOT NULL,
    PRIMARY KEY (user_id, src_hash, format)
  );

  CREATE TABLE ocr_jobs (
    user_id         TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    hash            TEXT NOT NULL,
    status          TEXT NOT NULL,
    pages_done      INTEGER NOT NULL DEFAULT 0,
    pages_total     INTEGER NOT NULL DEFAULT 0,
    text_layer_hash TEXT,
    error           TEXT,
    created_at      INTEGER NOT NULL,
    updated_at      INTEGER NOT NULL,
    PRIMARY KEY (user_id, hash)
  );
  CREATE INDEX ocr_jobs_status ON ocr_jobs(status, created_at);

  -- External-content FTS: rows live in search_docs (indexed by user/book for cheap
  -- deletes and per-user filtering); search_fts only holds the inverted index.
  CREATE TABLE search_docs (
    id      INTEGER PRIMARY KEY,
    user_id TEXT NOT NULL,
    book_id TEXT NOT NULL,
    page    INTEGER,
    section INTEGER,
    body    TEXT NOT NULL
  );
  CREATE INDEX search_docs_book ON search_docs(user_id, book_id);

  CREATE VIRTUAL TABLE search_fts USING fts5(
    body,
    content = 'search_docs',
    content_rowid = 'id',
    tokenize = 'unicode61 remove_diacritics 2'
  );

  CREATE TRIGGER search_docs_ai AFTER INSERT ON search_docs BEGIN
    INSERT INTO search_fts (rowid, body) VALUES (new.id, new.body);
  END;
  CREATE TRIGGER search_docs_ad AFTER DELETE ON search_docs BEGIN
    INSERT INTO search_fts (search_fts, rowid, body) VALUES ('delete', old.id, old.body);
  END;

  CREATE TABLE search_state (
    user_id    TEXT NOT NULL,
    book_id    TEXT NOT NULL,
    signature  TEXT NOT NULL,
    indexed_at INTEGER NOT NULL,
    PRIMARY KEY (user_id, book_id)
  );
  `,
];

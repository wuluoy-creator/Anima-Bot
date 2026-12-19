import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';

const root = new URL('../../core/crates/persistence/store/src/', import.meta.url);

function source(path) { return readFileSync(new URL(path, root), 'utf8'); }

test('chat database restore copies files with the SQLite connection closed', () => {
  const database = source('db/AppDatabase.rs');
  assert.match(database, /fn restoreDatabaseFile\([\s\S]*?withIdleConversations\(\|\| self\.store\.withDatabaseFile\(copy\)\)/);
  const store = source('SqliteStore.rs');
  assert.match(store, /pub fn withDatabaseFile[\s\S]*?self\.connection\.lock\(\)[\s\S]*?self\.reopenAfter\(&mut guard, copy\)/);
  assert.match(store, /fn reopenAfter[\s\S]*?drop\(guard\.take\(\)\);\s*let result = copy\(\);\s*let connection = self\.sqliteHost\.openSqliteDatabase\(&self\.storagePath\)\?/);
});

test('reopening a restored SQLite database enables foreign keys on the new connection', () => {
  assert.match(source('SqliteStore.rs'), /fn reopenAfter[\s\S]*?\*guard = Some\(connection\);\s*guard\.as_mut\(\)[^\n]*?\.execute\("PRAGMA foreign_keys = ON",/);
});

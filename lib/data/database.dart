import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

/// Lớp truy cập SQLite cấp thấp (schema + migration).
class AppDatabase {
  AppDatabase._(this.db);
  final Database db;

  static const _schemaVersion = 1;

  static Future<AppDatabase> open(Directory dir) async {
    await dir.create(recursive: true);
    final db = sqlite3.open(p.join(dir.path, 'library.db'));
    db.execute('PRAGMA journal_mode=WAL;');
    db.execute('PRAGMA synchronous=NORMAL;');
    db.execute('PRAGMA foreign_keys=ON;');
    final instance = AppDatabase._(db);
    instance._migrate();
    return instance;
  }

  void _migrate() {
    final v = db.userVersion;
    if (v < 1) {
      db.execute('''
        CREATE TABLE IF NOT EXISTS sources(
          id TEXT PRIMARY KEY,
          json TEXT NOT NULL,
          sort INTEGER NOT NULL DEFAULT 0
        );

        CREATE TABLE IF NOT EXISTS tracks(
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          source_id TEXT NOT NULL REFERENCES sources(id) ON DELETE CASCADE,
          ref TEXT NOT NULL,
          parent_ref TEXT NOT NULL DEFAULT '',
          folder TEXT NOT NULL DEFAULT '',
          file_name TEXT NOT NULL DEFAULT '',
          size INTEGER NOT NULL DEFAULT 0,
          mtime INTEGER NOT NULL DEFAULT 0,
          title TEXT NOT NULL DEFAULT '',
          artist TEXT NOT NULL DEFAULT '',
          album TEXT NOT NULL DEFAULT '',
          album_artist TEXT NOT NULL DEFAULT '',
          album_key TEXT NOT NULL DEFAULT '',
          genre TEXT NOT NULL DEFAULT '',
          year INTEGER,
          track_no INTEGER,
          disc_no INTEGER,
          duration_ms INTEGER NOT NULL DEFAULT 0,
          codec TEXT NOT NULL DEFAULT '',
          bitrate INTEGER NOT NULL DEFAULT 0,
          sample_rate INTEGER NOT NULL DEFAULT 0,
          bits INTEGER NOT NULL DEFAULT 0,
          cover_key TEXT,
          lyrics TEXT,
          track_gain REAL,
          play_count INTEGER NOT NULL DEFAULT 0,
          last_played INTEGER,
          favorite INTEGER NOT NULL DEFAULT 0,
          offline_path TEXT,
          added_at INTEGER NOT NULL DEFAULT 0,
          search TEXT NOT NULL DEFAULT '',
          UNIQUE(source_id, ref)
        );
        CREATE INDEX IF NOT EXISTS idx_tracks_album ON tracks(album_key);
        CREATE INDEX IF NOT EXISTS idx_tracks_artist ON tracks(artist);
        CREATE INDEX IF NOT EXISTS idx_tracks_aartist ON tracks(album_artist);
        CREATE INDEX IF NOT EXISTS idx_tracks_genre ON tracks(genre);
        CREATE INDEX IF NOT EXISTS idx_tracks_folder ON tracks(source_id, folder);

        CREATE TABLE IF NOT EXISTS playlists(
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          name TEXT NOT NULL,
          created_at INTEGER NOT NULL
        );
        CREATE TABLE IF NOT EXISTS playlist_tracks(
          playlist_id INTEGER NOT NULL REFERENCES playlists(id) ON DELETE CASCADE,
          track_id INTEGER NOT NULL REFERENCES tracks(id) ON DELETE CASCADE,
          position INTEGER NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_pt ON playlist_tracks(playlist_id, position);

        CREATE TABLE IF NOT EXISTS history(
          track_id INTEGER NOT NULL REFERENCES tracks(id) ON DELETE CASCADE,
          played_at INTEGER NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_history ON history(played_at);
      ''');
    }
    db.userVersion = _schemaVersion;
  }

  void dispose() => db.dispose();
}

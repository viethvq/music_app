import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:sqlite3/sqlite3.dart';

import '../core/utils.dart';
import 'database.dart';
import 'models.dart';

/// Dữ liệu ghi vào DB sau khi quét 1 file.
class TrackWrite {
  TrackWrite({
    required this.sourceId,
    required this.ref,
    required this.parentRef,
    required this.folder,
    required this.fileName,
    required this.size,
    required this.mtime,
    required this.title,
    required this.artist,
    required this.album,
    required this.albumArtist,
    required this.genre,
    this.year,
    this.trackNo,
    this.discNo,
    this.durationMs = 0,
    this.codec = '',
    this.bitrate = 0,
    this.sampleRate = 0,
    this.bits = 0,
    this.coverKey,
    this.lyrics,
    this.trackGain,
  });
  final String sourceId, ref, parentRef, folder, fileName;
  final int size, mtime;
  final String title, artist, album, albumArtist, genre;
  final int? year, trackNo, discNo;
  final int durationMs, bitrate, sampleRate, bits;
  final String codec;
  String? coverKey;
  final String? lyrics;
  final double? trackGain;

  String get albumKey {
    final a = album.trim().toLowerCase();
    if (albumArtist.trim().isNotEmpty) {
      return 'aa:${albumArtist.trim().toLowerCase()}|$a';
    }
    // Không có album artist: gom theo thư mục (bỏ hậu tố CD1/Disc 2).
    final f = folder.replaceAll(
        RegExp(r'[/\\](cd|disc|disk)\s*\d+$', caseSensitive: false), '');
    return 'f:$sourceId|${f.toLowerCase()}|$a';
  }
}

class ExistingTrack {
  ExistingTrack(this.id, this.size, this.mtime, [this.coverKey]);
  final int id, size, mtime;
  final String? coverKey;
}

class LibraryRepository extends ChangeNotifier {
  LibraryRepository(this._adb);
  final AppDatabase _adb;
  Database get _db => _adb.db;

  int _revision = 0;
  int get revision => _revision;
  Timer? _notifyTimer;

  /// Gom nhiều thay đổi liên tiếp thành 1 lần notify.
  void markChanged({bool immediate = false}) {
    if (immediate) {
      _notifyTimer?.cancel();
      _revision++;
      notifyListeners();
      return;
    }
    _notifyTimer ??= Timer(const Duration(milliseconds: 600), () {
      _notifyTimer = null;
      _revision++;
      notifyListeners();
    });
  }

  // ------------------------------------------------------------ sources
  List<SourceConfig> loadSources() {
    final rs = _db.select('SELECT json FROM sources ORDER BY sort, rowid');
    return [
      for (final r in rs) SourceConfig.fromJson(_decode(r['json'] as String))
    ];
  }

  void saveSource(SourceConfig c) {
    _db.execute(
      'INSERT INTO sources(id, json) VALUES(?, ?) '
      'ON CONFLICT(id) DO UPDATE SET json=excluded.json',
      [c.id, c.encode()],
    );
  }

  void deleteSource(String id) {
    _db.execute('DELETE FROM sources WHERE id=?', [id]);
    markChanged(immediate: true);
  }

  // ------------------------------------------------------------ scanning
  Map<String, ExistingTrack> existingTracks(String sourceId) {
    final rs = _db.select(
        'SELECT id, ref, size, mtime, cover_key FROM tracks WHERE source_id=?',
        [sourceId]);
    return {
      for (final r in rs)
        r['ref'] as String: ExistingTrack(
          r['id'] as int,
          r['size'] as int,
          r['mtime'] as int,
          r['cover_key'] as String?,
        ),
    };
  }

  void transaction(void Function() body) {
    _db.execute('BEGIN');
    try {
      body();
      _db.execute('COMMIT');
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    }
  }

  void upsertTrack(TrackWrite t) {
    final search = normalizeSearch(
        '${t.title} ${t.artist} ${t.album} ${t.albumArtist} ${t.fileName}');
    _db.execute('''
      INSERT INTO tracks(source_id, ref, parent_ref, folder, file_name, size, mtime,
        title, artist, album, album_artist, album_key, genre, year, track_no, disc_no,
        duration_ms, codec, bitrate, sample_rate, bits, cover_key, lyrics, track_gain,
        added_at, search)
      VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)
      ON CONFLICT(source_id, ref) DO UPDATE SET
        parent_ref=excluded.parent_ref, folder=excluded.folder,
        file_name=excluded.file_name, size=excluded.size, mtime=excluded.mtime,
        title=excluded.title, artist=excluded.artist, album=excluded.album,
        album_artist=excluded.album_artist, album_key=excluded.album_key,
        genre=excluded.genre, year=excluded.year, track_no=excluded.track_no,
        disc_no=excluded.disc_no, duration_ms=excluded.duration_ms,
        codec=excluded.codec, bitrate=excluded.bitrate,
        sample_rate=excluded.sample_rate, bits=excluded.bits,
        cover_key=COALESCE(excluded.cover_key, tracks.cover_key),
        lyrics=COALESCE(excluded.lyrics, tracks.lyrics),
        track_gain=COALESCE(excluded.track_gain, tracks.track_gain),
        search=excluded.search
    ''', [
      t.sourceId, t.ref, t.parentRef, t.folder, t.fileName, t.size, t.mtime,
      t.title, t.artist, t.album, t.albumArtist, t.albumKey, t.genre, t.year,
      t.trackNo, t.discNo, t.durationMs, t.codec, t.bitrate, t.sampleRate,
      t.bits, t.coverKey, t.lyrics, t.trackGain,
      DateTime.now().millisecondsSinceEpoch, search,
    ]);
  }

  void deleteTracks(Iterable<int> ids) {
    final list = ids.toList();
    for (var i = 0; i < list.length; i += 500) {
      final chunk = list.sublist(i, math.min(i + 500, list.length));
      _db.execute(
          'DELETE FROM tracks WHERE id IN (${List.filled(chunk.length, '?').join(',')})',
          chunk);
    }
  }

  /// Gán ảnh bìa thư mục (cover.jpg/folder.jpg) cho các bài chưa có ảnh nhúng.
  void applyFolderCover(String sourceId, String parentRef, String coverKey) {
    _db.execute(
        'UPDATE tracks SET cover_key=? WHERE source_id=? AND parent_ref=? AND cover_key IS NULL',
        [coverKey, sourceId, parentRef]);
  }

  // ------------------------------------------------------------ queries
  static const _cols = 'SELECT * FROM tracks';

  List<Track> _tracks(String sql, [List<Object?> args = const []]) =>
      [for (final r in _db.select(sql, args)) Track.fromRow(r)];

  Track? trackById(int id) {
    final l = _tracks('$_cols WHERE id=?', [id]);
    return l.isEmpty ? null : l.first;
  }

  List<Track> tracksByIds(List<int> ids) {
    if (ids.isEmpty) return [];
    final map = <int, Track>{};
    for (var i = 0; i < ids.length; i += 500) {
      final chunk = ids.sublist(i, math.min(i + 500, ids.length));
      for (final t in _tracks(
          '$_cols WHERE id IN (${List.filled(chunk.length, '?').join(',')})',
          chunk)) {
        map[t.id] = t;
      }
    }
    return [for (final id in ids) if (map[id] != null) map[id]!];
  }

  int get trackCount =>
      _db.select('SELECT COUNT(*) AS n FROM tracks').first['n'] as int;

  List<Track> allTracks({TrackSort sort = TrackSort.title}) {
    final order = switch (sort) {
      TrackSort.title => 'title COLLATE NOCASE',
      TrackSort.artist => 'artist COLLATE NOCASE, album COLLATE NOCASE, disc_no, track_no',
      TrackSort.album => 'album COLLATE NOCASE, disc_no, track_no',
      TrackSort.recentlyAdded => 'added_at DESC',
      TrackSort.mostPlayed => 'play_count DESC, last_played DESC',
      TrackSort.duration => 'duration_ms DESC',
    };
    return _tracks('$_cols ORDER BY $order');
  }

  static const _albumSelect = '''
    SELECT album_key AS k, MAX(album) AS name, MAX(album_artist) AS aa,
      MIN(artist) AS a1, MAX(artist) AS a2, MAX(year) AS year,
      MAX(cover_key) AS cover, COUNT(*) AS n, SUM(duration_ms) AS dur,
      MAX(added_at) AS added, SUM(play_count) AS plays
    FROM tracks''';

  Album _album(Map<String, Object?> r) {
    final aa = r['aa'] as String? ?? '';
    final a1 = r['a1'] as String? ?? '';
    final a2 = r['a2'] as String? ?? '';
    return Album(
      key: r['k'] as String,
      name: r['name'] as String? ?? '',
      artist: aa.isNotEmpty ? aa : (a1 == a2 ? a1 : 'Nhiều nghệ sĩ'),
      year: r['year'] as int?,
      coverKey: r['cover'] as String?,
      trackCount: r['n'] as int,
      durationMs: r['dur'] as int? ?? 0,
    );
  }

  List<Album> albums({String order = 'name'}) {
    final o = switch (order) {
      'recent' => 'added DESC',
      'year' => 'year DESC, name COLLATE NOCASE',
      'artist' => 'aa COLLATE NOCASE, a1 COLLATE NOCASE, name COLLATE NOCASE',
      'plays' => 'plays DESC',
      _ => 'name COLLATE NOCASE',
    };
    return [
      for (final r in _db.select('$_albumSelect GROUP BY album_key ORDER BY $o'))
        _album(r)
    ];
  }

  List<Album> recentAlbums({int limit = 20}) => [
        for (final r in _db.select(
            '$_albumSelect GROUP BY album_key ORDER BY added DESC LIMIT ?',
            [limit]))
          _album(r)
      ];

  List<Album> albumsOfArtist(String artist) => [
        for (final r in _db.select(
            '$_albumSelect WHERE artist=? OR album_artist=? GROUP BY album_key ORDER BY year DESC',
            [artist, artist]))
          _album(r)
      ];

  List<Track> tracksOfAlbum(String albumKey) => _tracks(
      '$_cols WHERE album_key=? ORDER BY disc_no, track_no, file_name COLLATE NOCASE',
      [albumKey]);

  static const _effArtist =
      "CASE WHEN album_artist<>'' THEN album_artist ELSE artist END";

  List<Artist> artists() => [
        for (final r in _db.select('''
          SELECT $_effArtist AS name, COUNT(DISTINCT album_key) AS albums,
            COUNT(*) AS n, MAX(cover_key) AS cover
          FROM tracks GROUP BY $_effArtist ORDER BY name COLLATE NOCASE'''))
          Artist(
            name: r['name'] as String? ?? '',
            albumCount: r['albums'] as int,
            trackCount: r['n'] as int,
            coverKey: r['cover'] as String?,
          )
      ];

  List<Track> tracksOfArtist(String artist) => _tracks(
      '$_cols WHERE artist=? OR album_artist=? ORDER BY play_count DESC, album COLLATE NOCASE, disc_no, track_no',
      [artist, artist]);

  List<Genre> genres() => [
        for (final r in _db.select('''
          SELECT genre, COUNT(*) AS n, MAX(cover_key) AS cover FROM tracks
          GROUP BY genre ORDER BY n DESC'''))
          Genre(
            name: r['genre'] as String? ?? '',
            trackCount: r['n'] as int,
            coverKey: r['cover'] as String?,
          )
      ];

  List<Track> tracksOfGenre(String genre) => _tracks(
      '$_cols WHERE genre=? ORDER BY artist COLLATE NOCASE, album COLLATE NOCASE, track_no',
      [genre]);

  List<Track> favorites() =>
      _tracks('$_cols WHERE favorite=1 ORDER BY title COLLATE NOCASE');

  List<Track> recentlyPlayed({int limit = 30}) => _tracks('''
      $_cols WHERE last_played IS NOT NULL ORDER BY last_played DESC LIMIT ?''',
      [limit]);

  List<Track> mostPlayed({int limit = 30}) => _tracks(
      '$_cols WHERE play_count>0 ORDER BY play_count DESC LIMIT ?', [limit]);

  List<Track> recentlyAdded({int limit = 50}) =>
      _tracks('$_cols ORDER BY added_at DESC LIMIT ?', [limit]);

  List<Track> randomTracks({int limit = 100}) =>
      _tracks('$_cols ORDER BY RANDOM() LIMIT ?', [limit]);

  List<Track> offlineTracks() => _tracks(
      '$_cols WHERE offline_path IS NOT NULL ORDER BY title COLLATE NOCASE');

  /// Tìm kiếm không dấu, nhiều từ khoá (AND).
  List<Track> searchTracks(String q, {int limit = 200}) {
    final words =
        normalizeSearch(q).split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    if (words.isEmpty) return [];
    final where = words.map((_) => 'search LIKE ?').join(' AND ');
    return _tracks(
        '$_cols WHERE $where ORDER BY play_count DESC, title COLLATE NOCASE LIMIT ?',
        [...words.map((w) => '%$w%'), limit]);
  }

  // ------------------------------------------------------------ folders
  /// Thư mục con trực tiếp của [parent] (đường dẫn hiển thị) trong nguồn.
  List<FolderNode> subFolders(String sourceId, String parent) {
    final prefix = parent.isEmpty ? '' : '$parent/';
    final rs = _db.select(
        'SELECT folder, COUNT(*) AS n FROM tracks WHERE source_id=? AND folder LIKE ? GROUP BY folder',
        [sourceId, '${_escapeLike(prefix)}%']);
    final counts = <String, int>{};
    for (final r in rs) {
      final f = r['folder'] as String;
      if (f == parent) continue;
      final rest = f.substring(prefix.length);
      final name = rest.split('/').first;
      if (name.isEmpty) continue;
      counts[name] = (counts[name] ?? 0) + (r['n'] as int);
    }
    final names = counts.keys.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return [
      for (final n in names)
        FolderNode(
            sourceId: sourceId,
            path: '$prefix$n',
            name: n,
            trackCount: counts[n]!)
    ];
  }

  List<Track> tracksInFolder(String sourceId, String folder) => _tracks(
      '$_cols WHERE source_id=? AND folder=? ORDER BY disc_no, track_no, file_name COLLATE NOCASE',
      [sourceId, folder]);

  List<Track> tracksUnderFolder(String sourceId, String folder) => _tracks(
      '$_cols WHERE source_id=? AND (folder=? OR folder LIKE ?) ORDER BY folder, disc_no, track_no, file_name',
      [sourceId, folder, '${_escapeLike(folder)}/%']);

  String _escapeLike(String s) => s; // ký tự % _ trong tên thư mục hiếm, chấp nhận.

  // ------------------------------------------------------------ user data
  void setFavorite(int trackId, bool fav) {
    _db.execute('UPDATE tracks SET favorite=? WHERE id=?', [fav ? 1 : 0, trackId]);
    markChanged(immediate: true);
  }

  void recordPlay(int trackId) {
    final now = DateTime.now().millisecondsSinceEpoch;
    _db.execute(
        'UPDATE tracks SET play_count=play_count+1, last_played=? WHERE id=?',
        [now, trackId]);
    _db.execute(
        'INSERT INTO history(track_id, played_at) VALUES(?, ?)', [trackId, now]);
    markChanged();
  }

  void setOfflinePath(int trackId, String? path) {
    _db.execute('UPDATE tracks SET offline_path=? WHERE id=?', [path, trackId]);
    markChanged();
  }

  String? lyricsOf(int trackId) {
    final rs = _db.select('SELECT lyrics FROM tracks WHERE id=?', [trackId]);
    return rs.isEmpty ? null : rs.first['lyrics'] as String?;
  }

  void setLyrics(int trackId, String lyrics) {
    _db.execute('UPDATE tracks SET lyrics=? WHERE id=?', [lyrics, trackId]);
  }

  Map<String, int> stats() {
    final r = _db.select('''
      SELECT COUNT(*) AS tracks, COUNT(DISTINCT album_key) AS albums,
        COUNT(DISTINCT $_effArtist) AS artists, COALESCE(SUM(duration_ms),0) AS dur,
        COALESCE(SUM(size),0) AS size, COALESCE(SUM(play_count),0) AS plays
      FROM tracks''').first;
    return {
      'tracks': r['tracks'] as int,
      'albums': r['albums'] as int,
      'artists': r['artists'] as int,
      'duration': r['dur'] as int,
      'size': r['size'] as int,
      'plays': r['plays'] as int,
    };
  }

  // ------------------------------------------------------------ playlists
  List<PlaylistInfo> playlists() => [
        for (final r in _db.select('''
          SELECT p.id, p.name, p.created_at, COUNT(pt.track_id) AS n,
            (SELECT t.cover_key FROM playlist_tracks x JOIN tracks t ON t.id=x.track_id
              WHERE x.playlist_id=p.id AND t.cover_key IS NOT NULL
              ORDER BY x.position LIMIT 1) AS cover
          FROM playlists p LEFT JOIN playlist_tracks pt ON pt.playlist_id=p.id
          GROUP BY p.id ORDER BY p.name COLLATE NOCASE'''))
          PlaylistInfo(
            id: r['id'] as int,
            name: r['name'] as String,
            trackCount: r['n'] as int,
            createdAt:
                DateTime.fromMillisecondsSinceEpoch(r['created_at'] as int),
            coverKey: r['cover'] as String?,
          )
      ];

  int createPlaylist(String name) {
    _db.execute('INSERT INTO playlists(name, created_at) VALUES(?, ?)',
        [name, DateTime.now().millisecondsSinceEpoch]);
    final id = _db.lastInsertRowId;
    markChanged(immediate: true);
    return id;
  }

  void renamePlaylist(int id, String name) {
    _db.execute('UPDATE playlists SET name=? WHERE id=?', [name, id]);
    markChanged(immediate: true);
  }

  void deletePlaylist(int id) {
    _db.execute('DELETE FROM playlists WHERE id=?', [id]);
    markChanged(immediate: true);
  }

  List<Track> playlistTracks(int id) => _tracks('''
      SELECT t.* FROM playlist_tracks pt JOIN tracks t ON t.id=pt.track_id
      WHERE pt.playlist_id=? ORDER BY pt.position''', [id]);

  void addToPlaylist(int id, List<int> trackIds) {
    final start = (_db
            .select(
                'SELECT COALESCE(MAX(position), -1) AS m FROM playlist_tracks WHERE playlist_id=?',
                [id])
            .first['m'] as int) +
        1;
    transaction(() {
      for (var i = 0; i < trackIds.length; i++) {
        _db.execute(
            'INSERT INTO playlist_tracks(playlist_id, track_id, position) VALUES(?,?,?)',
            [id, trackIds[i], start + i]);
      }
    });
    markChanged(immediate: true);
  }

  /// Ghi lại toàn bộ thứ tự playlist (sau khi kéo thả / xoá).
  void setPlaylistOrder(int id, List<int> trackIds) {
    transaction(() {
      _db.execute('DELETE FROM playlist_tracks WHERE playlist_id=?', [id]);
      for (var i = 0; i < trackIds.length; i++) {
        _db.execute(
            'INSERT INTO playlist_tracks(playlist_id, track_id, position) VALUES(?,?,?)',
            [id, trackIds[i], i]);
      }
    });
    markChanged(immediate: true);
  }

  Map<String, dynamic> _decode(String s) =>
      Map<String, dynamic>.from(jsonDecode(s) as Map);
}

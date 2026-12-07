import 'dart:convert';

import 'package:http/http.dart' as http;

import '../data/library_repository.dart';
import '../data/models.dart';
import '../sources/source_manager.dart';

class LyricLine {
  const LyricLine(this.time, this.text);
  final Duration? time;
  final String text;
}

class LyricsData {
  const LyricsData(this.lines, this.isSynced);
  final List<LyricLine> lines;
  final bool isSynced;

  /// Tìm chỉ số dòng hiện tại dựa trên vị trí phát.
  int indexAt(Duration pos) {
    if (!isSynced || lines.isEmpty) return -1;
    var active = -1;
    for (var i = 0; i < lines.length; i++) {
      final t = lines[i].time;
      if (t != null && t <= pos) {
        active = i;
      } else if (t != null && t > pos) {
        break;
      }
    }
    return active;
  }
}

/// Tìm kiếm và phân tích lời bài hát (.lrc cùng thư mục, nhúng trong tag, LRCLIB).
class LyricsService {
  LyricsService(this._repo, this._sources);

  final LibraryRepository _repo;
  final SourceManager _sources;

  Future<LyricsData?> getLyrics(Track track) async {
    // 1. Từ DB (đã quét từ tag nhúng hoặc lưu trước đó)
    final cached = _repo.lyricsOf(track.id);
    if (cached != null && cached.trim().isNotEmpty) {
      return parse(cached);
    }

    // 2. Từ file .lrc cùng thư mục trên NAS / Google Drive
    try {
      final source = await _sources.get(track.sourceId);
      final dot = track.fileName.lastIndexOf('.');
      final base = dot > 0 ? track.fileName.substring(0, dot) : track.fileName;
      final bytes = await source.readSibling(track.parentRef, '$base.lrc');
      if (bytes != null && bytes.isNotEmpty) {
        final raw = utf8.decode(bytes, allowMalformed: true).trim();
        if (raw.isNotEmpty) {
          _repo.setLyrics(track.id, raw);
          return parse(raw);
        }
      }
    } catch (_) {}

    // 3. Tra cứu online trên LRCLIB
    if (track.title.isNotEmpty) {
      try {
        final query = <String, String>{
          'track_name': track.title,
          if (track.artist.isNotEmpty) 'artist_name': track.artist,
          if (track.album.isNotEmpty) 'album_name': track.album,
          if (track.durationMs > 0)
            'duration': (track.durationMs / 1000).round().toString(),
        };
        final uri =
            Uri.https('lrclib.net', '/api/get', query);
        final res = await http
            .get(uri, headers: {'User-Agent': 'VietHVQMusic/1.0'})
            .timeout(const Duration(seconds: 8));
        if (res.statusCode == 200) {
          final j = jsonDecode(res.body) as Map<String, dynamic>;
          final synced = (j['syncedLyrics'] as String?)?.trim() ?? '';
          final plain = (j['plainLyrics'] as String?)?.trim() ?? '';
          final chosen = synced.isNotEmpty ? synced : plain;
          if (chosen.isNotEmpty) {
            _repo.setLyrics(track.id, chosen);
            return parse(chosen);
          }
        }
      } catch (_) {}
    }

    return null;
  }

  static final _tsReg = RegExp(r'\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]');

  static LyricsData parse(String raw) {
    final synced = <LyricLine>[];
    final plain = <LyricLine>[];

    for (final rawLine in raw.replaceAll('\r\n', '\n').split('\n')) {
      final matches = _tsReg.allMatches(rawLine).toList();
      if (matches.isEmpty) {
        final trimmed = rawLine.trim();
        if (trimmed.isNotEmpty && !trimmed.startsWith('[')) {
          plain.add(LyricLine(null, trimmed));
        }
        continue;
      }
      final text = rawLine.replaceAll(_tsReg, '').trim();
      for (final m in matches) {
        final min = int.parse(m.group(1)!);
        final sec = int.parse(m.group(2)!);
        var ms = 0;
        final frac = m.group(3);
        if (frac != null) {
          ms = switch (frac.length) {
            1 => int.parse(frac) * 100,
            2 => int.parse(frac) * 10,
            _ => int.parse(frac.substring(0, 3)),
          };
        }
        synced.add(LyricLine(
          Duration(minutes: min, seconds: sec, milliseconds: ms),
          text.isEmpty ? '♪' : text,
        ));
      }
    }

    if (synced.isNotEmpty) {
      synced.sort((a, b) => a.time!.compareTo(b.time!));
      return LyricsData(synced, true);
    }
    return LyricsData(plain, false);
  }
}

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../core/app_log.dart';
import '../data/library_repository.dart';
import '../data/models.dart';
import '../sources/gdrive_auth.dart';
import '../sources/source_manager.dart';

/// Nạp và đồng bộ danh mục bài hát dựng sẵn (`catalog.json.gz`) để mở app
/// lần đầu hiển thị thư viện ngay trong < 1 giây mà không cần quét Drive.
class CatalogService {
  CatalogService(this._repo, this._sources, this._supportDir);

  final LibraryRepository _repo;
  final SourceManager _sources;
  final Directory _supportDir;

  static const bundledAssetPath = 'catalog/catalog.json.gz';

  static Map<String, List<TrackWrite>> parseGzip(Uint8List gzBytes) {
    final jsonBytes = gzip.decode(gzBytes);
    final root = jsonDecode(utf8.decode(jsonBytes));
    if (root is! Map<String, dynamic>) {
      throw const FormatException('Định dạng catalog không hợp lệ');
    }
    final sources = root['sources'];
    if (sources is! Map<String, dynamic>) return const {};

    final out = <String, List<TrackWrite>>{};
    for (final entry in sources.entries) {
      final rawList = entry.value;
      if (rawList is! List) continue;
      final sourceId = entry.key;
      final list = <TrackWrite>[];
      for (final item in rawList) {
        if (item is! Map) continue;
        final m = item.cast<String, dynamic>();
        final ref = (m['r'] as String?) ?? '';
        final fileName = (m['n'] as String?) ?? '';
        if (ref.isEmpty || fileName.isEmpty) continue;
        list.add(TrackWrite(
          sourceId: sourceId,
          ref: ref,
          parentRef: (m['p'] as String?) ?? '',
          folder: (m['f'] as String?) ?? '',
          fileName: fileName,
          size: (m['s'] as num?)?.toInt() ?? 0,
          mtime: (m['m'] as num?)?.toInt() ?? 0,
          title: (m['t'] as String?) ?? fileName,
          artist: (m['a'] as String?) ?? '',
          album: (m['al'] as String?) ?? '',
          albumArtist: (m['aa'] as String?) ?? '',
          genre: (m['g'] as String?) ?? '',
          year: (m['y'] as num?)?.toInt(),
          trackNo: (m['tn'] as num?)?.toInt(),
          discNo: (m['dn'] as num?)?.toInt(),
          durationMs: (m['d'] as num?)?.toInt() ?? 0,
          codec: (m['c'] as String?) ?? '',
          bitrate: (m['br'] as num?)?.toInt() ?? 0,
          sampleRate: (m['sr'] as num?)?.toInt() ?? 0,
          bits: (m['bi'] as num?)?.toInt() ?? 0,
          coverKey: ((m['ck'] as String?) ?? '').isEmpty
              ? null
              : m['ck'] as String,
          trackGain: (m['tg'] as num?)?.toDouble(),
        ));
      }
      out[sourceId] = list;
    }
    return out;
  }

  static Uint8List encodeGzip(
    Map<String, List<TrackWrite>> bySource, {
    DateTime? generatedAt,
  }) {
    final sourcesMap = <String, List<Map<String, dynamic>>>{};
    for (final entry in bySource.entries) {
      sourcesMap[entry.key] = [
        for (final t in entry.value)
          {
            'r': t.ref,
            if (t.parentRef.isNotEmpty) 'p': t.parentRef,
            if (t.folder.isNotEmpty) 'f': t.folder,
            'n': t.fileName,
            's': t.size,
            'm': t.mtime,
            't': t.title,
            if (t.artist.isNotEmpty) 'a': t.artist,
            if (t.album.isNotEmpty) 'al': t.album,
            if (t.albumArtist.isNotEmpty) 'aa': t.albumArtist,
            if (t.genre.isNotEmpty) 'g': t.genre,
            if (t.year != null) 'y': t.year,
            if (t.trackNo != null) 'tn': t.trackNo,
            if (t.discNo != null) 'dn': t.discNo,
            if (t.durationMs > 0) 'd': t.durationMs,
            if (t.codec.isNotEmpty) 'c': t.codec,
            if (t.bitrate > 0) 'br': t.bitrate,
            if (t.sampleRate > 0) 'sr': t.sampleRate,
            if (t.bits > 0) 'bi': t.bits,
            if (t.coverKey != null && t.coverKey!.isNotEmpty) 'ck': t.coverKey,
            if (t.trackGain != null) 'tg': t.trackGain,
          },
      ];
    }
    final jsonStr = jsonEncode({
      'version': 2,
      'generatedAt': (generatedAt ?? DateTime.now()).toUtc().toIso8601String(),
      'sources': sourcesMap,
    });
    return Uint8List.fromList(gzip.encode(utf8.encode(jsonStr)));
  }

  /// Nạp dữ liệu từ file `.json.gz` vào SQLite cho danh sách `targets`.
  Future<int> importGzipBytes(
      Uint8List gzBytes, List<SourceConfig> targets) async {
    if (targets.isEmpty) return 0;
    final bySource = parseGzip(gzBytes);
    var totalTracks = 0;

    for (final cfg in targets) {
      final list = bySource[cfg.id];
      if (list == null) continue;
      final existing = _repo.existingTracks(cfg.id);
      final seenRefs = <String>{};

      _repo.transaction(() {
        for (final tw in list) {
          seenRefs.add(tw.ref);
          final old = existing[tw.ref];
          if (old == null ||
              old.size != tw.size ||
              old.mtime != tw.mtime ||
              old.mtime == 0 ||
              (tw.coverKey != null && old.coverKey != tw.coverKey)) {
            _repo.upsertTrack(tw);
          }
        }
        final removedIds = <int>[
          for (final e in existing.entries)
            if (!seenRefs.contains(e.key)) e.value.id,
        ];
        if (removedIds.isNotEmpty) {
          _repo.deleteTracks(removedIds);
        }
      });

      _sources.touchScan(cfg);
      totalTracks += list.length;
    }

    _repo.markChanged(immediate: true);
    return totalTracks;
  }

  Future<bool> importBundledAsset(List<SourceConfig> targets) async {
    if (targets.isEmpty) return false;
    try {
      final data = await rootBundle.load(bundledAssetPath);
      final bytes = data.buffer.asUint8List(
          data.offsetInBytes, data.lengthInBytes);
      final count = await importGzipBytes(bytes, targets);
      AppLog.write('CAT', 'imported bundled catalog: $count tracks');
      return count > 0;
    } catch (e) {
      AppLog.write('CAT', 'bundled catalog skipped: $e');
      return false;
    }
  }

  File get _etagFile => File(p.join(_supportDir.path, 'catalog_etag.txt'));

  Future<bool> syncFromUrl(List<SourceConfig> targets,
      {bool force = false}) async {
    final url = BuiltInPublicDrive.catalogUrl;
    if (url.isEmpty || targets.isEmpty) return false;

    String? etag;
    if (!force) {
      try {
        if (await _etagFile.exists()) {
          final v = (await _etagFile.readAsString()).trim();
          if (v.isNotEmpty) etag = v;
        }
      } catch (_) {}
    }

    final client = http.Client();
    try {
      final res = await client.get(
        Uri.parse(url),
        headers: {
          if (etag != null) 'If-None-Match': etag,
          'Accept-Encoding': 'identity',
        },
      ).timeout(const Duration(seconds: 15));

      if (res.statusCode == 304) {
        AppLog.write('CAT', 'catalog up-to-date (304)');
        return true;
      }
      if (res.statusCode != 200) {
        AppLog.write('CAT', 'syncFromUrl HTTP ${res.statusCode}');
        return false;
      }

      final count = await importGzipBytes(res.bodyBytes, targets);
      final nextEtag = res.headers['etag']?.trim();
      if (nextEtag != null && nextEtag.isNotEmpty) {
        try {
          if (!await _supportDir.exists()) {
            await _supportDir.create(recursive: true);
          }
          await _etagFile.writeAsString(nextEtag);
        } catch (_) {}
      }
      AppLog.write('CAT', 'synced catalog from URL: $count tracks');
      return true;
    } catch (e) {
      AppLog.write('CAT', 'syncFromUrl failed: $e');
      return false;
    } finally {
      client.close();
    }
  }
}

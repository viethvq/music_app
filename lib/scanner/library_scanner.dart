import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../core/app_log.dart';
import '../core/utils.dart';
import '../data/library_repository.dart';
import '../data/models.dart';
import '../services/artwork_cache.dart';
import '../sources/music_source.dart';
import '../sources/source_manager.dart';
import 'tag_reader.dart';

class ScanProgress {
  const ScanProgress({
    this.sourceId = '',
    this.sourceName = '',
    this.status = '',
    this.scanned = 0,
    this.total = 0,
    this.added = 0,
    this.removed = 0,
    this.currentFile = '',
    this.error,
    this.isRunning = false,
  });

  final String sourceId;
  final String sourceName;
  final String status;
  final int scanned;
  final int total;
  final int added;
  final int removed;
  final String currentFile;
  final String? error;
  final bool isRunning;

  double? get fraction => total > 0 ? (scanned / total).clamp(0.0, 1.0) : null;
}

class _AudioJob {
  _AudioJob({
    required this.entry,
    required this.parentRef,
    required this.folderDisplay,
  });
  final RemoteEntry entry;
  final String parentRef;
  final String folderDisplay;
}

class _CoverJob {
  _CoverJob(this.parentRef, this.entryRef);
  final String parentRef;
  final String entryRef;
}

/// Quét thư viện nhạc từ NAS (SMB2/3) và Google Drive, chỉ đọc phần đầu/cuối
/// file để trích xuất tag và ảnh bìa rồi lưu vào SQLite.
class LibraryScanner extends ChangeNotifier {
  LibraryScanner(this._repo, this._sources, this._artwork);

  final LibraryRepository _repo;
  final SourceManager _sources;
  final ArtworkCache _artwork;

  ScanProgress _progress = const ScanProgress();
  ScanProgress get progress => _progress;

  bool _cancelled = false;
  int _runId = 0;
  bool get isScanning => _progress.isRunning;

  static const _coverNames = {
    'cover.jpg', 'cover.jpeg', 'cover.png', 'cover.webp',
    'folder.jpg', 'folder.jpeg', 'folder.png', 'folder.webp',
    'front.jpg', 'front.jpeg', 'front.png',
    'album.jpg', 'album.jpeg', 'album.png',
  };

  void cancel() {
    _runId++;
    if (_progress.isRunning) {
      _cancelled = true;
      _sources.cancelPending(_progress.sourceId);
      _finish('Đã huỷ quét');
    }
  }

  Future<void> scanAll() async {
    if (_progress.isRunning) return;
    final configs = _sources.configs.where((c) => c.enabled).toList();
    for (final c in configs) {
      if (_cancelled) break;
      await scanSource(c);
    }
  }

  Future<void> scanSource(SourceConfig config) async {
    if (_progress.isRunning) {
      if (_progress.sourceId == config.id) {
        cancel();
      } else {
        return;
      }
    }
    _cancelled = false;
    final myRunId = ++_runId;
    _progress = ScanProgress(
      sourceId: config.id,
      sourceName: config.name,
      status: 'Đang kết nối tới ${config.name}...',
      isRunning: true,
    );
    notifyListeners();

    AppLog.write('SCAN', 'scanSource start id=${config.id} name=${config.name}');
    try {
      final source = await _sources
          .get(config.id)
          .timeout(const Duration(seconds: 35));
      if (myRunId != _runId || _cancelled) return;
      AppLog.write('SCAN', 'source acquired for ${config.name}, roots=${source.scanRoots}');

      // 1. Duyệt thư mục song song thu thập file nhạc & ảnh bìa thư mục
      final roots = source.scanRoots;
      final rootRefs = {for (final r in roots) r.$1};
      final queue = Queue<(String ref, String display)>.from(roots);
      final audioJobs = <_AudioJob>[];
      final folderCovers = <String, _CoverJob>{};
      final visitedDirs = <String>{};
      var dirCount = 0;
      var inFlight = 0;
      Object? rootError;

      Future<void> dirWorker() async {
        while (!_cancelled && myRunId == _runId && rootError == null) {
          if (queue.isEmpty) {
            if (inFlight == 0) return;
            await Future<void>.delayed(const Duration(milliseconds: 20));
            continue;
          }
          final (dirRef, display) = queue.removeFirst();
          if (!visitedDirs.add(dirRef)) continue;
          inFlight++;
          final myDirNo = ++dirCount;
          _update('Đang liệt kê thư mục ($myDirNo)...', currentFile: display);

          try {
            final entries = await source
                .list(dirRef)
                .timeout(const Duration(seconds: 25));
            if (myRunId != _runId || _cancelled) return;

            for (final e in entries) {
              if (_cancelled) break;
              if (e.isDir) {
                final childDisplay =
                    display.isEmpty ? e.name : '$display/${e.name}';
                queue.add((e.ref, childDisplay));
              } else if (isAudioFile(e.name)) {
                audioJobs.add(_AudioJob(
                  entry: e,
                  parentRef: dirRef,
                  folderDisplay: display,
                ));
              } else if (_coverNames.contains(e.name.toLowerCase()) &&
                  e.size > 0 &&
                  e.size <= 10 * 1024 * 1024) {
                folderCovers.putIfAbsent(dirRef, () => _CoverJob(dirRef, e.ref));
              }
            }
          } catch (e) {
            AppLog.write(
                'SCAN', 'list("$dirRef") error (dirCount=$myDirNo): $e');
            if (rootRefs.contains(dirRef) && myDirNo == 1) {
              rootError ??= e;
            }
          } finally {
            inFlight--;
          }
        }
      }

      final dirWorkers = config.isDrive ? 4 : 2;
      await Future.wait(List.generate(dirWorkers, (_) => dirWorker()));
      if (rootError != null) throw rootError!;

      if (myRunId != _runId || _cancelled) return;

      // 2. Đối chiếu với DB để chỉ quét bài mới / thay đổi
      final existing = _repo.existingTracks(config.id);
      final seenRefs = <String>{};
      final toScan = <_AudioJob>[];
      final quickAdds = <_AudioJob>[];

      for (final job in audioJobs) {
        seenRefs.add(job.entry.ref);
        final old = existing[job.entry.ref];
        final mtime = job.entry.modified.millisecondsSinceEpoch;
        if (old == null || old.size != job.entry.size || old.mtime != mtime) {
          toScan.add(job);
          if (old == null) quickAdds.add(job);
        }
      }

      // Pha nhanh: đưa trước danh sách bài mới vào SQLite để người dùng nghe ngay
      // trong khi metadata chi tiết được đọc dần ở pha sau.
      if (quickAdds.isNotEmpty) {
        _repo.transaction(() {
          for (final job in quickAdds) {
            final fb = _parseFilename(job.entry.name, job.folderDisplay);
            _repo.upsertTrack(TrackWrite(
              sourceId: config.id,
              ref: job.entry.ref,
              parentRef: job.parentRef,
              folder: job.folderDisplay,
              fileName: job.entry.name,
              size: job.entry.size,
              mtime: 0,
              title: fb.title,
              artist: fb.artist,
              album: fb.album,
              albumArtist: '',
              genre: '',
              trackNo: fb.trackNo,
            ));
          }
        });
        _repo.markChanged(immediate: true);
      }

      final removedIds = <int>[
        for (final entry in existing.entries)
          if (!seenRefs.contains(entry.key)) entry.value.id,
      ];

      _progress = ScanProgress(
        sourceId: config.id,
        sourceName: config.name,
        status: toScan.isEmpty
            ? 'Thư viện đã cập nhật'
            : 'Đang đọc metadata ${toScan.length} bài mới/thay đổi...',
        total: toScan.length,
        removed: removedIds.length,
        isRunning: true,
      );
      notifyListeners();

      // 3. Đọc tag song song (tối đa 8 worker cho Drive, 4 cho SMB) & ghi DB theo lô 20 bài
      var scanned = 0;
      var added = 0;
      var cursor = 0;
      final batch = <TrackWrite>[];

      void flushBatch() {
        if (batch.isEmpty) return;
        final items = List<TrackWrite>.from(batch);
        batch.clear();
        _repo.transaction(() {
          for (final item in items) {
            _repo.upsertTrack(item);
          }
        });
        _repo.markChanged();
      }

      Future<void> worker() async {
        while (!_cancelled && myRunId == _runId) {
          final i = cursor++;
          if (i >= toScan.length) return;
          final job = toScan[i];
          try {
            final tw = await _scanOne(source, config.id, job);
            if (myRunId != _runId) return;
            batch.add(tw);
            added++;
            if (batch.length >= 20) flushBatch();
          } catch (_) {
            // Bỏ qua file lỗi không chặn cả quá trình quét
          } finally {
            scanned++;
            if (myRunId == _runId && !_cancelled) {
              _progress = ScanProgress(
                sourceId: config.id,
                sourceName: config.name,
                status: 'Đang đọc metadata ($scanned/${toScan.length})...',
                scanned: scanned,
                total: toScan.length,
                added: added,
                removed: removedIds.length,
                currentFile: job.entry.name,
                isRunning: true,
              );
              notifyListeners();
            }
          }
        }
      }

      if (toScan.isNotEmpty) {
        final maxWorkers = config.isDrive ? 8 : 4;
        final workers = math.min(maxWorkers, toScan.length);
        await Future.wait(List.generate(workers, (_) => worker()));
        if (myRunId != _runId) return;
        flushBatch();
      }

      if (myRunId != _runId || _cancelled) return;

      // 4. Lưu ảnh bìa thư mục cho những bài chưa có ảnh nhúng
      if (folderCovers.isNotEmpty) {
        _update('Đang tải ảnh bìa thư mục...');
        for (final cover in folderCovers.values) {
          if (myRunId != _runId || _cancelled) break;
          try {
            final bytes = await source.readRange(
                cover.entryRef, 0, 10 * 1024 * 1024);
            if (myRunId != _runId) return;
            if (bytes.isNotEmpty) {
              final key = await _artwork.save(bytes);
              _repo.applyFolderCover(config.id, cover.parentRef, key);
            }
          } catch (_) {}
        }
      }

      if (myRunId != _runId || _cancelled) return;

      // 5. Xoá bài hát đã bị xoá khỏi nguồn
      if (removedIds.isNotEmpty) {
        _repo.deleteTracks(removedIds);
      }

      AppLog.write('SCAN', 'BFS done: dirs=$dirCount audio=${audioJobs.length} toScan=${toScan.length} removed=${removedIds.length}');
      _sources.touchScan(config);
      _repo.markChanged(immediate: true);
      _finish('Hoàn tất: +$added bài, xoá ${removedIds.length} bài');
    } catch (e) {
      AppLog.write('SCAN', 'scanSource failed: $e');
      if (myRunId != _runId) return;
      _progress = ScanProgress(
        sourceId: config.id,
        sourceName: config.name,
        status: 'Quét thất bại',
        error: e.toString(),
        isRunning: false,
      );
      notifyListeners();
    }
  }

  Future<TrackWrite> _scanOne(
      MusicSource source, String sourceId, _AudioJob job) async {
    final e = job.entry;
    final dot = e.name.lastIndexOf('.');
    final ext = dot >= 0 ? e.name.substring(dot + 1).toLowerCase() : '';
    final tag = await TagReader.read(
      (off, len) => source.readRange(e.ref, off, len),
      e.size,
      ext,
    );

    String? coverKey;
    if (tag.picture != null && tag.picture!.isNotEmpty) {
      coverKey = await _artwork.save(tag.picture!);
    }

    final fallback = _parseFilename(e.name, job.folderDisplay);
    final title = tag.title.isNotEmpty ? tag.title : fallback.title;
    final artist = tag.artist.isNotEmpty ? tag.artist : fallback.artist;
    final album = tag.album.isNotEmpty ? tag.album : fallback.album;

    return TrackWrite(
      sourceId: sourceId,
      ref: e.ref,
      parentRef: job.parentRef,
      folder: job.folderDisplay,
      fileName: e.name,
      size: e.size,
      mtime: e.modified.millisecondsSinceEpoch,
      title: title,
      artist: artist,
      album: album,
      albumArtist: tag.albumArtist,
      genre: tag.genre,
      year: tag.year,
      trackNo: tag.trackNo ?? fallback.trackNo,
      discNo: tag.discNo,
      durationMs: tag.durationMs,
      codec: tag.codec,
      bitrate: tag.bitrate,
      sampleRate: tag.sampleRate,
      bits: tag.bitsPerSample,
      coverKey: coverKey,
      lyrics: tag.lyrics,
      trackGain: tag.trackGain,
    );
  }

  void _update(String status, {String currentFile = ''}) {
    _progress = ScanProgress(
      sourceId: _progress.sourceId,
      sourceName: _progress.sourceName,
      status: status,
      scanned: _progress.scanned,
      total: _progress.total,
      added: _progress.added,
      removed: _progress.removed,
      currentFile: currentFile,
      isRunning: true,
    );
    notifyListeners();
  }

  void _finish(String status) {
    _progress = ScanProgress(
      sourceId: _progress.sourceId,
      sourceName: _progress.sourceName,
      status: status,
      scanned: _progress.scanned,
      total: _progress.total,
      added: _progress.added,
      removed: _progress.removed,
      isRunning: false,
    );
    notifyListeners();
  }

  static ({String title, String artist, String album, int? trackNo})
      _parseFilename(String fileName, String folder) {
    final dot = fileName.lastIndexOf('.');
    var stem = (dot > 0 ? fileName.substring(0, dot) : fileName).trim();
    int? trackNo;

    // Bắt số thứ tự đầu tên file: "01 - ...", "01. ...", "01 ..."
    final numMatch = RegExp(r'^(\d{1,3})\s*[-._)]\s*(.+)$').firstMatch(stem);
    if (numMatch != null) {
      trackNo = int.tryParse(numMatch.group(1)!);
      stem = numMatch.group(2)!.trim();
    }

    var artist = '';
    var title = stem;
    final dash = stem.indexOf(' - ');
    if (dash > 0) {
      artist = stem.substring(0, dash).trim();
      title = stem.substring(dash + 3).trim();
    }

    var album = '';
    if (folder.isNotEmpty) {
      final parts = folder.split('/').where((s) => s.isNotEmpty).toList();
      if (parts.isNotEmpty) {
        var last = parts.last;
        if (RegExp(r'^(cd|disc|disk)\s*\d+$', caseSensitive: false)
                .hasMatch(last) &&
            parts.length >= 2) {
          last = parts[parts.length - 2];
        }
        album = last;
      }
    }

    return (title: title, artist: artist, album: album, trackNo: trackNo);
  }
}

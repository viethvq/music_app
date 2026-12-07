import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../data/library_repository.dart';
import '../data/models.dart';
import '../sources/source_manager.dart';

/// Quản lý tải bài hát về thiết bị để nghe ngoại tuyến (offline).
class OfflineManager extends ChangeNotifier {
  OfflineManager(this._repo, this._sources, this.offlineDir);

  final LibraryRepository _repo;
  final SourceManager _sources;
  final Directory offlineDir;

  final Map<int, double> _progress = {};
  final Set<int> _cancelled = {};

  Map<int, double> get activeProgress => Map.unmodifiable(_progress);
  bool isDownloading(int trackId) => _progress.containsKey(trackId);

  Future<void> downloadTrack(Track track) async {
    if (_progress.containsKey(track.id)) return;
    if (track.offlinePath != null && File(track.offlinePath!).existsSync()) {
      return;
    }

    await offlineDir.create(recursive: true);
    _cancelled.remove(track.id);
    _progress[track.id] = 0.0;
    notifyListeners();

    final ext = track.extension.isEmpty ? 'bin' : track.extension;
    final partFile = File(p.join(offlineDir.path, '${track.id}.$ext.part'));
    final finalFile = File(p.join(offlineDir.path, '${track.id}.$ext'));

    IOSink? sink;
    try {
      final source = await _sources.get(track.sourceId);
      final end = track.size > 0 ? track.size - 1 : 1 << 50;
      sink = partFile.openWrite();
      var received = 0;

      await for (final chunk in source.openRead(track.ref, 0, end)) {
        if (_cancelled.contains(track.id)) {
          throw StateError('Đã huỷ tải');
        }
        sink.add(chunk);
        received += chunk.length;
        if (track.size > 0) {
          _progress[track.id] = (received / track.size).clamp(0.0, 1.0);
          notifyListeners();
        }
      }

      await sink.flush();
      await sink.close();
      sink = null;

      if (await finalFile.exists()) await finalFile.delete();
      await partFile.rename(finalFile.path);
      _repo.setOfflinePath(track.id, finalFile.path);
    } catch (_) {
      try {
        await sink?.close();
      } catch (_) {}
      try {
        if (await partFile.exists()) await partFile.delete();
      } catch (_) {}
    } finally {
      _progress.remove(track.id);
      _cancelled.remove(track.id);
      notifyListeners();
    }
  }

  Future<void> downloadTracks(List<Track> tracks) async {
    final queue = List<Track>.from(tracks);
    var cursor = 0;
    Future<void> worker() async {
      while (true) {
        final i = cursor++;
        if (i >= queue.length) return;
        await downloadTrack(queue[i]);
      }
    }

    if (queue.isEmpty) return;
    await Future.wait(List.generate(math.min(2, queue.length), (_) => worker()));
  }

  void cancel(int trackId) {
    if (_progress.containsKey(trackId)) {
      _cancelled.add(trackId);
    }
  }

  Future<void> removeOffline(Track track) async {
    if (track.offlinePath != null) {
      final f = File(track.offlinePath!);
      try {
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
    _repo.setOfflinePath(track.id, null);
  }

  Future<int> totalBytes() async {
    if (!await offlineDir.exists()) return 0;
    var total = 0;
    await for (final e in offlineDir.list(followLinks: false)) {
      if (e is File) total += await e.length();
    }
    return total;
  }

  Future<void> clearAll() async {
    for (final t in _repo.offlineTracks()) {
      await removeOffline(t);
    }
    if (await offlineDir.exists()) {
      await for (final e in offlineDir.list(followLinks: false)) {
        if (e is File) {
          try {
            await e.delete();
          } catch (_) {}
        }
      }
    }
  }
}

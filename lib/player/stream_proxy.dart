import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:path/path.dart' as p;

import '../core/app_log.dart';
import '../core/utils.dart';
import '../data/library_repository.dart';
import '../data/models.dart';
import '../services/settings_service.dart';
import '../sources/music_source.dart';
import '../sources/source_manager.dart';

/// Proxy HTTP cục bộ (127.0.0.1) chuyển yêu cầu HTTP Range từ libmpv thành
/// thao tác đọc SMB2/3 hoặc Google Drive, đồng thời hỗ trợ cache trên đĩa.
class StreamProxy {
  StreamProxy(this._repo, this._sources, this._settings, this.cacheDir);

  final LibraryRepository _repo;
  final SourceManager _sources;
  final SettingsService _settings;
  final Directory cacheDir;

  HttpServer? _server;
  late final String _token;
  final Set<int> _caching = {};
  final Map<int, String> _lastErrors = {};

  int get port => _server?.port ?? 0;
  String? lastErrorFor(int trackId) => _lastErrors[trackId];
  void clearError(int trackId) => _lastErrors.remove(trackId);

  bool isCached(Track track) {
    if (track.offlinePath != null && File(track.offlinePath!).existsSync()) {
      return true;
    }
    if (track.size <= 0) return false;
    final cacheFile = File(p.join(cacheDir.path, '${track.id}.cache'));
    return cacheFile.existsSync() && cacheFile.lengthSync() == track.size;
  }

  /// Tải ngầm trước bài hát kế tiếp vào cache đĩa khi bài hiện tại đang phát
  /// (tránh rớt mạng / DNS khi chuyển bài lúc tắt màn hình trên Android).
  /// Trả về `true` nếu bài đã có sẵn / đang được cache, `false` nếu tải thất bại.
  Future<bool> prefetch(Track track) async {
    final total = track.size;
    if (isCached(track)) return true;
    if (total <= 0 ||
        total > 150 * 1024 * 1024 ||
        _settings.maxCacheMb <= 0) {
      return true; // Không đủ điều kiện cache -> không cần thử lại.
    }
    if (!_caching.add(track.id)) return true;

    final cacheFile = File(p.join(cacheDir.path, '${track.id}.cache'));
    final partFile = File(p.join(cacheDir.path, '${track.id}.part'));
    IOSink? sink;
    var written = 0;

    try {
      final source = await _sources.get(track.sourceId);
      sink = partFile.openWrite();
      var sinceFlush = 0;
      await for (final chunk
          in _openResumable(source, track.ref, 0, total - 1, total)) {
        sink.add(chunk);
        written += chunk.length;
        sinceFlush += chunk.length;
        if (sinceFlush >= 512 * 1024) {
          await sink.flush();
          sinceFlush = 0;
        }
      }
      await sink.flush();
      await sink.close();
      sink = null;
      if (written == total) {
        if (await cacheFile.exists()) await cacheFile.delete();
        await partFile.rename(cacheFile.path);
        unawaited(_evictCache());
        return true;
      }
      if (await partFile.exists()) await partFile.delete();
      AppLog.write('PROXY',
          'prefetch incomplete track=${track.id}: $written/$total bytes');
      return false;
    } catch (e) {
      AppLog.write('PROXY', 'prefetch error track=${track.id}: $e');
      try {
        await sink?.close();
      } catch (_) {}
      try {
        if (await partFile.exists()) await partFile.delete();
      } catch (_) {}
      return false;
    } finally {
      _caching.remove(track.id);
    }
  }

  Future<void> start() async {
    if (_server != null) return;
    await cacheDir.create(recursive: true);
    final r = math.Random.secure();
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    _token = List.generate(24, (_) => chars[r.nextInt(chars.length)]).join();
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server!.listen(_handle, onError: (_) {});
  }

  Uri urlFor(Track track) {
    final name = Uri.encodeComponent(track.fileName);
    return Uri.parse('http://127.0.0.1:$port/s/$_token/${track.id}/$name');
  }

  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    Track? track;
    var start = 0;
    var end = 0;
    var headersCommitted = false;

    try {
      if (req.method != 'GET' && req.method != 'HEAD') {
        res.statusCode = HttpStatus.methodNotAllowed;
        await res.close();
        return;
      }

      // /s/<token>/<trackId>/<filename>
      final segs = req.uri.pathSegments;
      if (segs.length < 3 || segs[0] != 's' || segs[1] != _token) {
        res.statusCode = HttpStatus.forbidden;
        await res.close();
        return;
      }

      final trackId = int.tryParse(segs[2]);
      track = trackId == null ? null : _repo.trackById(trackId);
      if (track == null) {
        res.statusCode = HttpStatus.notFound;
        await res.close();
        return;
      }

      final activeTrack = track;
      final total = activeTrack.size;
      final rangeHeader = req.headers.value(HttpHeaders.rangeHeader);
      final parsedRange = _parseRange(rangeHeader, total);
      if (rangeHeader != null && parsedRange == null && total > 0) {
        res.statusCode = HttpStatus.requestedRangeNotSatisfiable;
        res.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$total');
        await res.close();
        return;
      }

      final isPartial = parsedRange != null && total > 0;
      start = isPartial ? parsedRange.$1 : 0;
      end = isPartial
          ? parsedRange.$2
          : (total > 0 ? total - 1 : 0x7fffffffffff);
      final length = total > 0 ? (end - start + 1) : null;

      void writeSuccessHeaders() {
        if (headersCommitted) return;
        headersCommitted = true;
        res.bufferOutput = false;
        res.statusCode = isPartial ? HttpStatus.partialContent : HttpStatus.ok;
        res.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
        res.headers.set(HttpHeaders.contentTypeHeader,
            mimeForExtension(activeTrack.extension));
        if (length != null) {
          res.headers.contentLength = length;
        }
        if (isPartial) {
          res.headers.set(
              HttpHeaders.contentRangeHeader, 'bytes $start-$end/$total');
        }
      }

      if (req.method == 'HEAD') {
        writeSuccessHeaders();
        await res.close();
        return;
      }

      // 1. Ưu tiên file đã tải ngoại tuyến
      if (activeTrack.offlinePath != null) {
        final f = File(activeTrack.offlinePath!);
        if (await f.exists()) {
          _lastErrors.remove(activeTrack.id);
          writeSuccessHeaders();
          await _pipeFile(f, start, end, total, res);
          return;
        }
      }

      // 2. Ưu tiên file đã cache đầy đủ
      final cacheFile =
          File(p.join(cacheDir.path, '${activeTrack.id}.cache'));
      if (total > 0 &&
          await cacheFile.exists() &&
          await cacheFile.length() == total) {
        unawaited(_touch(cacheFile));
        _lastErrors.remove(activeTrack.id);
        writeSuccessHeaders();
        await _pipeFile(cacheFile, start, end, total, res);
        return;
      }

      // 3. Stream trực tiếp từ NAS / Google Drive (mở luồng trước khi gửi header)
      final source = await _sources.get(activeTrack.sourceId);
      final iter = StreamIterator<List<int>>(
          _openResumable(source, activeTrack.ref, start, end, total));

      IOSink? sink;
      File? partFile;
      var completedAll = false;
      var written = 0;

      try {
        final hasFirst = await iter.moveNext();
        _lastErrors.remove(activeTrack.id);
        writeSuccessHeaders();

        final shouldCache = start == 0 &&
            total > 0 &&
            end == total - 1 &&
            total <= 150 * 1024 * 1024 &&
            _caching.add(activeTrack.id);
        if (shouldCache) {
          partFile = File(p.join(cacheDir.path, '${activeTrack.id}.part'));
          sink = partFile.openWrite();
        }

        if (hasFirst) {
          var sinceFlush = 0;
          var sinceSinkFlush = 0;
          var hasMore = true;
          while (hasMore) {
            final chunk = iter.current;
            sink?.add(chunk);
            res.add(chunk);
            written += chunk.length;
            sinceFlush += chunk.length;
            if (sink != null) sinceSinkFlush += chunk.length;
            if (sinceFlush >= 256 * 1024) {
              await res.flush();
              sinceFlush = 0;
            }
            if (sink != null && sinceSinkFlush >= 512 * 1024) {
              await sink.flush();
              sinceSinkFlush = 0;
            }
            hasMore = await iter.moveNext();
          }
        }
        completedAll = total > 0 && written == (end - start + 1);
      } finally {
        try {
          await iter.cancel();
        } catch (_) {}
        if (sink != null) {
          try {
            await sink.flush();
            await sink.close();
          } catch (_) {}
          if (completedAll && partFile != null) {
            try {
              if (await cacheFile.exists()) await cacheFile.delete();
              await partFile.rename(cacheFile.path);
              unawaited(_evictCache());
            } catch (_) {}
          } else if (partFile != null) {
            try {
              if (await partFile.exists()) await partFile.delete();
            } catch (_) {}
          }
          _caching.remove(activeTrack.id);
        }
      }

      await res.close();
    } on SocketException {
      // Client đóng kết nối khi tua hoặc chuyển bài -> bỏ qua.
    } on HttpException {
      // Bỏ qua lỗi abort kết nối cục bộ.
    } catch (e) {
      if (track != null) {
        _lastErrors[track.id] = e.toString();
      }
      AppLog.write('PROXY',
          'stream error track=${track?.id} range=$start-$end: $e');
      try {
        if (!headersCommitted) {
          res.statusCode = HttpStatus.badGateway;
          res.headers.contentType = ContentType.text;
          res.write(e.toString());
        }
        await res.close();
      } catch (_) {}
    }
  }

  /// Mở luồng đọc có tự nối tiếp HTTP Range nếu nguồn đóng kết nối giữa chừng.
  Stream<List<int>> _openResumable(
      MusicSource source, String ref, int start, int end, int total) async* {
    if (total <= 0 || end < start) {
      yield* source.openRead(ref, start, end);
      return;
    }
    var pos = start;
    var resumes = 0;
    while (pos <= end) {
      var progressed = false;
      try {
        await for (final chunk in source.openRead(ref, pos, end)) {
          if (chunk.isEmpty) continue;
          final remaining = end - pos + 1;
          final slice =
              chunk.length <= remaining ? chunk : chunk.sublist(0, remaining);
          pos += slice.length;
          progressed = true;
          yield slice;
          if (pos > end) return;
        }
        if (pos > end) return;
        // Nguồn đóng luồng sớm trước khi đủ byte yêu cầu.
        if (pos > start && resumes < 3) {
          resumes++;
          AppLog.write('PROXY',
              'resuming premature EOF ref=$ref at $pos/$end (attempt $resumes/3)');
          await Future<void>.delayed(Duration(milliseconds: 500 * resumes));
          continue;
        }
        return;
      } catch (e) {
        final canResume = pos > start &&
            resumes < 3 &&
            (e is SocketException ||
                e is HttpException ||
                e is TimeoutException ||
                (e is SourceException && e.isNetwork));
        if (!canResume) rethrow;
        resumes++;
        if (progressed) {
          AppLog.write('PROXY',
              'resuming after drop ref=$ref at $pos/$end (attempt $resumes/3): $e');
        }
        await Future<void>.delayed(Duration(milliseconds: 500 * resumes));
      }
    }
  }

  Future<void> _pipeFile(
      File file, int start, int end, int total, HttpResponse res) async {
    final stream = total > 0
        ? file.openRead(start, end + 1)
        : file.openRead(start);
    await res.addStream(stream);
    await res.close();
  }

  Future<void> _touch(File file) async {
    try {
      await file.setLastModified(DateTime.now());
    } catch (_) {}
  }

  Future<void> _evictCache() async {
    final limit = _settings.maxCacheMb * 1024 * 1024;
    if (limit <= 0 || !await cacheDir.exists()) return;

    final files = <(File file, int size, DateTime modified)>[];
    var total = 0;
    await for (final e in cacheDir.list(followLinks: false)) {
      if (e is File && e.path.endsWith('.cache')) {
        try {
          final st = await e.stat();
          total += st.size;
          files.add((e, st.size, st.modified));
        } catch (_) {}
      }
    }
    if (total <= limit) return;

    files.sort((a, b) => a.$3.compareTo(b.$3)); // cũ nhất trước
    for (final item in files) {
      if (total <= limit) break;
      try {
        await item.$1.delete();
        total -= item.$2;
      } catch (_) {}
    }
  }

  (int, int)? _parseRange(String? header, int total) {
    if (header == null || !header.startsWith('bytes=')) return null;
    final spec = header.substring(6).split(',').first.trim();
    final dash = spec.indexOf('-');
    if (dash < 0) return null;
    final left = spec.substring(0, dash).trim();
    final right = spec.substring(dash + 1).trim();

    if (left.isEmpty) {
      final suffix = int.tryParse(right);
      if (suffix == null || suffix <= 0 || total <= 0) return null;
      final start = math.max(0, total - suffix);
      return (start, total - 1);
    }

    final start = int.tryParse(left);
    if (start == null || start < 0 || (total > 0 && start >= total)) {
      return null;
    }
    var end = right.isEmpty ? (total > 0 ? total - 1 : 0) : int.tryParse(right);
    if (end == null || end < start) return null;
    if (total > 0 && end >= total) end = total - 1;
    return (start, end);
  }

  Future<int> cacheBytes() async {
    if (!await cacheDir.exists()) return 0;
    var total = 0;
    await for (final e in cacheDir.list(followLinks: false)) {
      if (e is File) total += await e.length();
    }
    return total;
  }

  Future<void> clearCache() async {
    if (!await cacheDir.exists()) return;
    await for (final e in cacheDir.list(followLinks: false)) {
      if (e is File && e.path.endsWith('.cache')) {
        try {
          await e.delete();
        } catch (_) {}
      }
    }
  }

  Future<void> dispose() async {
    await _server?.close(force: true);
    _server = null;
  }
}

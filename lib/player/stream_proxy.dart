import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:path/path.dart' as p;

import '../core/utils.dart';
import '../data/library_repository.dart';
import '../data/models.dart';
import '../services/settings_service.dart';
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

  int get port => _server?.port ?? 0;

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
      final track = trackId == null ? null : _repo.trackById(trackId);
      if (track == null) {
        res.statusCode = HttpStatus.notFound;
        await res.close();
        return;
      }

      final total = track.size;
      final rangeHeader = req.headers.value(HttpHeaders.rangeHeader);
      final parsedRange = _parseRange(rangeHeader, total);
      if (rangeHeader != null && parsedRange == null && total > 0) {
        res.statusCode = HttpStatus.requestedRangeNotSatisfiable;
        res.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$total');
        await res.close();
        return;
      }

      final isPartial = parsedRange != null && total > 0;
      final start = isPartial ? parsedRange.$1 : 0;
      final end = isPartial
          ? parsedRange.$2
          : (total > 0 ? total - 1 : 0x7fffffffffff);
      final length = total > 0 ? (end - start + 1) : null;

      res.bufferOutput = false;
      res.statusCode = isPartial ? HttpStatus.partialContent : HttpStatus.ok;
      res.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
      res.headers.set(
          HttpHeaders.contentTypeHeader, mimeForExtension(track.extension));
      if (length != null) {
        res.headers.contentLength = length;
      }
      if (isPartial) {
        res.headers.set(
            HttpHeaders.contentRangeHeader, 'bytes $start-$end/$total');
      }

      if (req.method == 'HEAD') {
        await res.close();
        return;
      }

      // 1. Ưu tiên file đã tải ngoại tuyến
      if (track.offlinePath != null) {
        final f = File(track.offlinePath!);
        if (await f.exists()) {
          await _pipeFile(f, start, end, total, res);
          return;
        }
      }

      // 2. Ưu tiên file đã cache đầy đủ
      final cacheFile = File(p.join(cacheDir.path, '${track.id}.cache'));
      if (total > 0 &&
          await cacheFile.exists() &&
          await cacheFile.length() == total) {
        unawaited(_touch(cacheFile));
        await _pipeFile(cacheFile, start, end, total, res);
        return;
      }

      // 3. Stream trực tiếp từ NAS / Google Drive
      final source = await _sources.get(track.sourceId);
      final shouldCache = start == 0 &&
          total > 0 &&
          end == total - 1 &&
          total <= 150 * 1024 * 1024 &&
          _caching.add(track.id);

      IOSink? sink;
      File? partFile;
      var completedAll = false;
      if (shouldCache) {
        partFile = File(p.join(cacheDir.path, '${track.id}.part'));
        sink = partFile.openWrite();
      }

      var written = 0;
      try {
        await for (final chunk in source.openRead(track.ref, start, end)) {
          sink?.add(chunk);
          res.add(chunk);
          written += chunk.length;
        }
        completedAll = total > 0 && written == (end - start + 1);
      } finally {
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
          _caching.remove(track.id);
        }
      }

      await res.close();
    } on SocketException {
      // Client đóng kết nối khi tua hoặc chuyển bài -> bỏ qua.
    } on HttpException {
      // Bỏ qua lỗi abort kết nối cục bộ.
    } catch (_) {
      try {
        if (!res.headers.chunkedTransferEncoding) {
          res.statusCode = HttpStatus.internalServerError;
        }
        await res.close();
      } catch (_) {}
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

import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

/// Bộ nhớ đệm ảnh bìa album/bài hát trên đĩa (đặt tên theo SHA-1 để khử trùng lặp),
/// hỗ trợ tải lười từ xa (catalog covers) khi chưa có sẵn trên máy.
class ArtworkCache extends ChangeNotifier {
  ArtworkCache(this.dir, {String remoteBaseUrl = ''})
      : _remoteBaseUrl = remoteBaseUrl.trim();

  final Directory dir;
  final String _remoteBaseUrl;
  final http.Client _client = http.Client();
  final Map<String, Future<File?>> _inFlight = {};
  final Set<String> _failed = {};

  Future<void> ensureReady() async {
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
  }

  /// Lưu dữ liệu ảnh vào cache (nếu chưa có) và trả về key.
  Future<String> save(Uint8List bytes) async {
    await ensureReady();
    final key = sha1.convert(bytes).toString();
    final file = File(p.join(dir.path, '$key.img'));
    if (!await file.exists()) {
      await file.writeAsBytes(bytes, flush: false);
    }
    return key;
  }

  /// Trả về file ảnh trên đĩa nếu tồn tại, ngược lại null.
  File? fileOf(String? key) {
    if (key == null || key.isEmpty) return null;
    final file = File(p.join(dir.path, '$key.img'));
    return file.existsSync() ? file : null;
  }

  bool canFetchRemote(String? key) =>
      key != null &&
      key.isNotEmpty &&
      _remoteBaseUrl.isNotEmpty &&
      !_failed.contains(key);

  /// Bảo đảm ảnh bìa có trên đĩa; nếu chưa có và có URL từ xa thì tải lười.
  Future<File?> ensure(String? key) {
    if (key == null || key.isEmpty) return Future.value(null);
    final local = fileOf(key);
    if (local != null) return Future.value(local);
    if (!canFetchRemote(key)) return Future.value(null);

    final pending = _inFlight[key];
    if (pending != null) return pending;

    late final Future<File?> future;
    future = _downloadRemote(key).whenComplete(() {
      if (identical(_inFlight[key], future)) {
        _inFlight.remove(key);
      }
    });
    _inFlight[key] = future;
    return future;
  }

  Future<File?> _downloadRemote(String key) async {
    try {
      final res = await _client
          .get(Uri.parse('$_remoteBaseUrl$key.img'))
          .timeout(const Duration(seconds: 15));
      if (res.statusCode == 200 && res.bodyBytes.isNotEmpty) {
        await ensureReady();
        final file = File(p.join(dir.path, '$key.img'));
        if (!await file.exists()) {
          await file.writeAsBytes(res.bodyBytes, flush: false);
        }
        notifyListeners();
        return file;
      }
      _failed.add(key);
    } catch (_) {
      _failed.add(key);
    }
    return null;
  }

  Future<int> totalBytes() async {
    if (!await dir.exists()) return 0;
    var total = 0;
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is File) {
        total += await entity.length();
      }
    }
    return total;
  }

  Future<void> clear() async {
    if (!await dir.exists()) return;
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is File) {
        try {
          await entity.delete();
        } catch (_) {}
      }
    }
  }

  @override
  void dispose() {
    _client.close();
    super.dispose();
  }
}

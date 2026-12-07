import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

/// Bộ nhớ đệm ảnh bìa album/bài hát trên đĩa (đặt tên theo SHA-1 để khử trùng lặp).
class ArtworkCache {
  ArtworkCache(this.dir);

  final Directory dir;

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
}

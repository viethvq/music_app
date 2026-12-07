import 'dart:io';

import 'package:path/path.dart' as p;

/// Ghi log chẩn đoán đơn giản ra file `<supportDir>/viethvq_music.log`.
class AppLog {
  AppLog._();

  static File? _file;

  static String get path => _file?.path ?? '';

  static Future<void> init(Directory dir) async {
    try {
      await dir.create(recursive: true);
      _file = File(p.join(dir.path, 'viethvq_music.log'));
      if (await _file!.exists() && await _file!.length() > 256 * 1024) {
        final lines = await _file!.readAsLines();
        final tail = lines.length > 300 ? lines.sublist(lines.length - 300) : lines;
        await _file!.writeAsString('${tail.join('\n')}\n');
      }
      write('APP', 'ViệtHVQ Music started');
    } catch (_) {}
  }

  static void write(String tag, String message) {
    final f = _file;
    if (f == null) return;
    final ts = DateTime.now().toIso8601String();
    try {
      f.writeAsStringSync('[$ts] [$tag] $message\n', mode: FileMode.append);
    } catch (_) {}
  }

  static Future<String> readAll() async {
    final f = _file;
    if (f == null || !await f.exists()) return '(Chưa có log)';
    try {
      final content = await f.readAsString();
      return content.trim().isEmpty ? '(Log trống)' : content;
    } catch (e) {
      return 'Không đọc được log: $e';
    }
  }

  static Future<void> clear() async {
    final f = _file;
    if (f == null) return;
    try {
      await f.writeAsString('');
    } catch (_) {}
  }
}

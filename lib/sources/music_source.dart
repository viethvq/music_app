import 'dart:typed_data';

import '../data/models.dart';

/// Một mục trong thư mục nguồn.
class RemoteEntry {
  RemoteEntry({
    required this.ref,
    required this.name,
    required this.isDir,
    this.size = 0,
    DateTime? modified,
  }) : modified = modified ?? DateTime.fromMillisecondsSinceEpoch(0);

  /// Định danh dùng cho list/read (SMB: path tương đối; Drive: id).
  final String ref;
  final String name;
  final bool isDir;
  final int size;
  final DateTime modified;
}

class SourceException implements Exception {
  SourceException(this.message, {this.isAuth = false, this.isNetwork = false});
  final String message;
  final bool isAuth;
  final bool isNetwork;
  @override
  String toString() => message;
}

/// Giao diện chung cho mọi nguồn nhạc. Thêm nguồn mới (WebDAV, OneDrive...)
/// chỉ cần triển khai lớp này.
abstract class MusicSource {
  SourceConfig get config;

  bool get isConnected;

  Future<void> connect();
  Future<void> dispose();

  /// Các thư mục gốc để quét: (ref, tên hiển thị).
  List<(String ref, String display)> get scanRoots;

  Future<List<RemoteEntry>> list(String ref);

  Future<Uint8List> readRange(String ref, int offset, int length);

  /// Đọc file tuần tự từ [start] tới [endInclusive] (cho stream phát nhạc).
  Stream<List<int>> openRead(String ref, int start, int endInclusive);

  /// Đọc file nằm cùng thư mục (vd: .lrc). Trả về null nếu không có.
  Future<Uint8List?> readSibling(String parentRef, String name);
}

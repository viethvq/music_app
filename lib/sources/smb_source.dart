import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dart_smb2/dart_smb2.dart';

import '../core/app_log.dart';
import '../data/models.dart';
import 'music_source.dart';

/// Nguồn NAS qua SMB2/SMB3 (libsmb2). Hỗ trợ:
///  - IP / hostname LAN / domain public (abc.name.vn) - phân giải DNS qua getaddrinfo
///  - cổng tuỳ chỉnh (vd 4450 -> NAT về 445 trên NAS)
///  - bắt buộc mã hoá SMB3 (AES-GCM/CCM) khi đi qua internet
class SmbSource implements MusicSource {
  SmbSource(this._config, this._password);

  final SourceConfig _config;
  final String? _password;
  Smb2Pool? _pool;
  Future<void>? _connecting;

  static const _skipNames = {
    '@eadir', '#recycle', '#snapshot', r'$recycle.bin',
    'system volume information', '.snapshot', '@recycle',
  };

  @override
  SourceConfig get config => _config;

  @override
  bool get isConnected => _pool != null && !_pool!.isClosed;

  static Smb2Version _version(SourceConfig c) {
    if (c.requireEncryption) return Smb2Version.any3;
    return switch (c.versionPref) {
      SmbVersionPref.smb3Only => Smb2Version.any3,
      SmbVersionPref.smb2Only => Smb2Version.any2,
      SmbVersionPref.auto => Smb2Version.any,
    };
  }

  static Future<Smb2Pool> _open(SourceConfig c, String? password,
      {int workers = 2}) async {
    final user = c.username.trim();
    return Smb2Pool.connect(
      host: c.smbHostString,
      share: c.share.trim(),
      user: user.isEmpty ? null : user,
      password: user.isEmpty ? null : (password ?? ''),
      domain: c.domain.trim().isEmpty ? null : c.domain.trim(),
      workers: workers,
      interactiveWorkers: 0,
      // Qua internet độ trễ cao hơn LAN -> timeout rộng vừa đủ để không treo lâu.
      timeout: const Duration(seconds: 15),
      seal: c.requireEncryption,
      version: _version(c),
    );
  }

  @override
  Future<void> connect() {
    if (isConnected) return Future.value();
    return _connecting ??= () async {
      final sw = Stopwatch()..start();
      AppLog.write(
        'SMB',
        'connect start host=${_config.smbHostString} share=${_config.share} user=${_config.username} seal=${_config.requireEncryption} ver=${_config.versionPref.name}',
      );
      try {
        _pool = await _open(_config, _password);
        AppLog.write('SMB', 'connect ok in ${sw.elapsedMilliseconds}ms');
      } on Smb2Exception catch (e) {
        AppLog.write(
          'SMB',
          'connect Smb2Exception in ${sw.elapsedMilliseconds}ms: type=${e.type.name} nt=${e.ntStatus} errno=${e.errno} msg=${e.message}',
        );
        throw _wrap(e, seal: _config.requireEncryption);
      } catch (e) {
        AppLog.write(
          'SMB',
          'connect error in ${sw.elapsedMilliseconds}ms: $e',
        );
        rethrow;
      } finally {
        _connecting = null;
      }
    }();
  }

  Future<Smb2Pool> _p() async {
    if (!isConnected) await connect();
    return _pool!;
  }

  @override
  Future<void> dispose() async {
    _connecting = null;
    final p = _pool;
    _pool = null;
    if (p != null && !p.isClosed) await p.disconnect();
  }

  String get _root => _config.rootPath.trim().replaceAll('\\', '/').replaceAll(
      RegExp(r'^/+|/+$'), '');

  @override
  List<(String, String)> get scanRoots => [(_root, '')];

  Future<List<Smb2DirEntry>> _listRaw(Smb2Pool pool, String ref) async {
    final clean =
        ref.replaceAll('\\', '/').replaceAll(RegExp(r'^/+|/+$'), '');
    try {
      return await pool.listDirectory(clean);
    } on Smb2Exception catch (e) {
      if (clean.isEmpty && e.type == Smb2ErrorType.invalidParam) {
        return await pool.listDirectory('.');
      }
      rethrow;
    }
  }

  @override
  Future<List<RemoteEntry>> list(String ref) async {
    final pool = await _p();
    final clean =
        ref.replaceAll('\\', '/').replaceAll(RegExp(r'^/+|/+$'), '');
    final sw = Stopwatch()..start();
    try {
      final entries = await _listRaw(pool, clean);
      if (clean.isEmpty || clean == _root) {
        AppLog.write(
          'SMB',
          'list("$clean") ok in ${sw.elapsedMilliseconds}ms -> ${entries.length} entries',
        );
      }
      final out = <RemoteEntry>[];
      for (final e in entries) {
        final n = e.name;
        if (n.startsWith('.') || _skipNames.contains(n.toLowerCase())) continue;
        if (e.stat.isHidden) continue;
        out.add(RemoteEntry(
          ref: clean.isEmpty ? n : '$clean/$n',
          name: n,
          isDir: e.isDirectory,
          size: e.size,
          modified: e.stat.modified,
        ));
      }
      return out;
    } on Smb2Exception catch (e) {
      AppLog.write(
        'SMB',
        'list("$clean") failed in ${sw.elapsedMilliseconds}ms: type=${e.type.name} nt=${e.ntStatus} errno=${e.errno} msg=${e.message}',
      );
      throw _wrap(e, seal: _config.requireEncryption);
    }
  }

  @override
  Future<Uint8List> readRange(String ref, int offset, int length) async {
    final pool = await _p();
    try {
      return await pool.readFileRange(ref, offset: offset, length: length);
    } on Smb2Exception catch (e) {
      throw _wrap(e);
    }
  }

  @override
  Stream<List<int>> openRead(String ref, int start, int endInclusive) async* {
    final pool = await _p();
    final (Smb2PoolHandle, int) opened;
    try {
      opened = await pool.openFileWithSize(ref);
    } on Smb2Exception catch (e) {
      throw _wrap(e);
    }
    final (handle, size) = opened;
    final last = math.min(endInclusive, size - 1);
    var pos = start;
    // Chunk đầu nhỏ để phát nhanh, sau đó tăng dần để tối ưu băng thông.
    var chunk = 256 * 1024;
    Future<Uint8List>? pending;

    Future<Uint8List>? next() {
      if (pos > last) return null;
      final len = math.min(chunk, last - pos + 1);
      final f = pool.readFromHandle(handle, offset: pos, length: len);
      pos += len;
      chunk = math.min(chunk * 2, 2 * 1024 * 1024);
      return f;
    }

    try {
      pending = next();
      while (pending != null) {
        final data = await pending;
        if (data.isEmpty) break;
        pending = next(); // đọc trước chunk kế tiếp trong lúc gửi chunk hiện tại
        yield data;
      }
    } on Smb2Exception catch (e) {
      throw _wrap(e);
    } finally {
      pending?.ignore();
      unawaited(pool.closeHandle(handle));
    }
  }

  @override
  Future<Uint8List?> readSibling(String parentRef, String name) async {
    final pool = await _p();
    final path = parentRef.isEmpty ? name : '$parentRef/$name';
    try {
      if (!await pool.exists(path)) return null;
      return await pool.readFile(path);
    } on Smb2Exception {
      return null;
    }
  }

  // ------------------------------------------------------------ helpers
  static SourceException _wrap(Smb2Exception e, {bool seal = false}) {
    final nt = e.ntStatus != null
        ? ' [0x${e.ntStatus!.toRadixString(16).toUpperCase()}]'
        : '';
    final sealHint = seal
        ? ' (Nếu Windows/NAS chưa bật mã hoá share EncryptData, hãy tắt "Bắt buộc mã hoá SMB3".)'
        : '';
    if (e.isAuthError) {
      return SourceException('Sai tài khoản hoặc mật khẩu NAS$nt', isAuth: true);
    }
    if (e.isNotFound) {
      return SourceException('Không tìm thấy share/thư mục$nt: ${e.message}');
    }
    if (e.isNetworkFailure) {
      return SourceException(
          'Không kết nối được NAS$nt (${e.message}). Kiểm tra domain, cổng, port-forward và firewall.$sealHint',
          isNetwork: true);
    }
    return SourceException('Lỗi SMB$nt: ${e.message}$sealHint');
  }

  /// Thử kết nối + liệt kê thư mục gốc. Trả về số mục, ném SourceException nếu lỗi.
  static Future<int> testConnection(SourceConfig c, String? password) async {
    Smb2Pool? pool;
    final sw = Stopwatch()..start();
    AppLog.write(
      'SMB',
      'testConnection host=${c.smbHostString} share=${c.share} seal=${c.requireEncryption} ver=${c.versionPref.name}',
    );
    try {
      pool = await _open(c, password, workers: 1);
      final root = c.rootPath
          .trim()
          .replaceAll('\\', '/')
          .replaceAll(RegExp(r'^/+|/+$'), '');
      List<Smb2DirEntry> entries;
      try {
        entries = await pool.listDirectory(root);
      } on Smb2Exception catch (e) {
        if (root.isEmpty && e.type == Smb2ErrorType.invalidParam) {
          entries = await pool.listDirectory('.');
        } else {
          rethrow;
        }
      }
      AppLog.write(
        'SMB',
        'testConnection ok in ${sw.elapsedMilliseconds}ms (${entries.length} items)',
      );
      return entries.length;
    } on Smb2Exception catch (e) {
      AppLog.write(
        'SMB',
        'testConnection failed in ${sw.elapsedMilliseconds}ms: type=${e.type.name} nt=${e.ntStatus} msg=${e.message}',
      );
      throw _wrap(e, seal: c.requireEncryption);
    } finally {
      await pool?.disconnect();
    }
  }

  /// Liệt kê các share trên NAS (để người dùng chọn).
  static Future<List<String>> listShares(SourceConfig c, String? password) async {
    final user = c.username.trim();
    try {
      final shares = await Smb2Pool.listSharesOn(
        host: c.smbHostString,
        user: user.isEmpty ? null : user,
        password: user.isEmpty ? null : (password ?? ''),
        domain: c.domain.trim().isEmpty ? null : c.domain.trim(),
        timeout: const Duration(seconds: 15),
        seal: c.requireEncryption,
        version: _version(c),
      );
      return [
        for (final s in shares)
          if (s.isDisk && !s.isHidden) s.name
      ];
    } on Smb2Exception catch (e) {
      throw _wrap(e, seal: c.requireEncryption);
    }
  }
}

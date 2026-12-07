import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/app_log.dart';
import '../data/library_repository.dart';
import '../data/models.dart';
import '../services/secure_store.dart';
import 'gdrive_auth.dart';
import 'gdrive_source.dart';
import 'music_source.dart';
import 'smb_source.dart';

/// Quản lý danh sách nguồn + kết nối (khởi tạo lười, tái sử dụng).
class SourceManager extends ChangeNotifier {
  SourceManager(this._repo) {
    _configs = _repo.loadSources();
  }

  final LibraryRepository _repo;
  late List<SourceConfig> _configs;
  final Map<String, MusicSource> _live = {};
  final Map<String, Future<MusicSource>> _pending = {};
  final Map<String, String> _errors = {};

  List<SourceConfig> get configs => List.unmodifiable(_configs);
  SourceConfig? configOf(String id) =>
      _configs.where((c) => c.id == id).firstOrNull;
  String? errorOf(String id) => _errors[id];
  bool isOnline(String id) => _live[id]?.isConnected ?? false;

  static String newId() =>
      DateTime.now().microsecondsSinceEpoch.toRadixString(36);

  Future<void> addOrUpdateSmb(SourceConfig c, String? password) async {
    await SecureStore.instance.write(SecureStore.smbPasswordKey(c.id), password);
    await _save(c);
  }

  Future<void> addOrUpdateDrive(SourceConfig c, DriveTokens? tokens) async {
    if (tokens != null) await DriveAuth.saveTokens(c.id, tokens);
    await _save(c);
  }

  Future<void> addOrUpdatePublicDrive(SourceConfig c, String? apiKey) async {
    final clean = (apiKey ?? '').trim();
    await SecureStore.instance.write(
      SecureStore.driveApiKey(c.id),
      clean.isEmpty ? null : clean,
    );
    await _save(c);
  }

  Future<List<SourceConfig>> ensureBuiltInPublicDrives() async {
    final entries = BuiltInPublicDrive.entries;
    if (entries.isEmpty) return const [];
    final out = <SourceConfig>[];
    for (final entry in entries) {
      final existing = configOf(entry.id);
      final folder = DriveFolderRef(
        id: entry.folderId,
        name: entry.name,
      );
      if (existing == null) {
        final cfg = SourceConfig(
          id: entry.id,
          type: SourceType.gdrive,
          name: entry.name,
          driveFolders: [folder],
          enabled: true,
        );
        await _save(cfg);
        out.add(cfg);
        continue;
      }
      if (existing.driveFolders.isEmpty ||
          existing.driveFolders.first.id != entry.folderId) {
        existing.driveFolders = [folder];
        existing.name = entry.name;
        existing.lastScan = null;
        await _save(existing);
      } else if (existing.name != entry.name ||
          existing.driveFolders.first.name != entry.name) {
        existing.driveFolders = [folder];
        existing.name = entry.name;
        await _save(existing);
      }
      out.add(existing);
    }
    return out;
  }

  Future<void> _save(SourceConfig c) async {
    _repo.saveSource(c);
    final i = _configs.indexWhere((e) => e.id == c.id);
    if (i >= 0) {
      _configs[i] = c;
    } else {
      _configs.add(c);
    }
    await _drop(c.id);
    notifyListeners();
  }

  void touchScan(SourceConfig c) {
    c.lastScan = DateTime.now();
    _repo.saveSource(c);
    notifyListeners();
  }

  Future<void> remove(String id) async {
    await _drop(id);
    _configs.removeWhere((c) => c.id == id);
    _repo.deleteSource(id);
    await SecureStore.instance.delete(SecureStore.smbPasswordKey(id));
    await SecureStore.instance.delete(SecureStore.driveTokenKey(id));
    await SecureStore.instance.delete(SecureStore.driveApiKey(id));
    notifyListeners();
  }

  Future<void> _drop(String id) async {
    _pending.remove(id);
    final s = _live.remove(id);
    _errors.remove(id);
    await s?.dispose();
  }

  void cancelPending(String id) {
    if (id.isEmpty) return;
    _pending.remove(id);
    final s = _live.remove(id);
    if (s != null) unawaited(s.dispose());
  }

  /// Lấy nguồn đã kết nối (kết nối nếu cần).
  Future<MusicSource> get(String id) {
    final live = _live[id];
    if (live != null && live.isConnected) return Future.value(live);
    final existing = _pending[id];
    if (existing != null) return existing;
    late final Future<MusicSource> future;
    future = _create(id).whenComplete(() {
      if (identical(_pending[id], future)) _pending.remove(id);
    });
    _pending[id] = future;
    return future;
  }

  Future<MusicSource> _create(String id) async {
    final startConfig = configOf(id);
    if (startConfig == null) throw SourceException('Nguồn không tồn tại');
    final sw = Stopwatch()..start();
    AppLog.write('SRC', 'create source id=$id name=${startConfig.name} type=${startConfig.type.name}');
    try {
      final MusicSource s;
      if (startConfig.isSmb) {
        final pw = await SecureStore.instance
            .read(SecureStore.smbPasswordKey(id))
            .timeout(const Duration(seconds: 5), onTimeout: () {
          AppLog.write('SRC', 'SecureStore.read timed out for $id');
          return null;
        });
        AppLog.write('SRC', 'SecureStore.read done in ${sw.elapsedMilliseconds}ms (hasPw=${pw != null && pw.isNotEmpty})');
        s = SmbSource(startConfig, pw);
      } else if (startConfig.isBuiltInPublicDrive) {
        final entry = BuiltInPublicDrive.byId(id);
        if (entry == null) {
          throw SourceException('Nguồn nhạc mặc định chưa được cấu hình');
        }
        s = GDriveSource.publicApiKey(startConfig, entry.apiKey);
      } else if (startConfig.drivePublicApi) {
        final customKey =
            (await SecureStore.instance.read(SecureStore.driveApiKey(id)) ?? '')
                .trim();
        final key = customKey.isNotEmpty
            ? customKey
            : BuiltInPublicDrive.defaultApiKey;
        if (key.isEmpty) {
          throw SourceException('Chưa có Google API Key cho nguồn Drive này',
              isAuth: true);
        }
        s = GDriveSource.publicApiKey(startConfig, key);
      } else {
        final tokens = await DriveAuth.loadTokens(id);
        if (tokens == null) {
          throw SourceException('Chưa đăng nhập Google Drive', isAuth: true);
        }
        final creds = await DriveClientCredentials.load();
        s = GDriveSource(startConfig, DriveAuth(creds), tokens);
      }
      await s.connect();
      if (!identical(configOf(id), startConfig)) {
        unawaited(s.dispose());
        throw SourceException('Cấu hình nguồn đã thay đổi');
      }
      _live[id] = s;
      _errors.remove(id);
      AppLog.write('SRC', 'source online id=$id in ${sw.elapsedMilliseconds}ms');
      notifyListeners();
      return s;
    } catch (e) {
      AppLog.write('SRC', 'source failed id=$id in ${sw.elapsedMilliseconds}ms: $e');
      if (identical(configOf(id), startConfig)) {
        _errors[id] = e.toString();
        notifyListeners();
      }
      rethrow;
    }
  }

  @override
  void dispose() {
    for (final s in _live.values) {
      unawaited(s.dispose());
    }
    _live.clear();
    super.dispose();
  }
}

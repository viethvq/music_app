import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'app.dart';
import 'core/app_log.dart';
import 'data/database.dart';
import 'data/library_repository.dart';
import 'player/offline_manager.dart';
import 'player/player_controller.dart';
import 'player/stream_proxy.dart';
import 'scanner/library_scanner.dart';
import 'services/artwork_cache.dart';
import 'services/battery_optimization.dart';
import 'services/catalog_service.dart';
import 'services/lyrics_service.dart';
import 'services/settings_service.dart';
import 'sources/gdrive_auth.dart';
import 'sources/source_manager.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isAndroid) {
    // Giữ cache ảnh giải nén ở mức thấp trên Android để hạn chế bị LMK kill khi chạy nền.
    PaintingBinding.instance.imageCache.maximumSizeBytes = 24 * 1024 * 1024;
    PaintingBinding.instance.imageCache.maximumSize = 80;
  }
  MediaKit.ensureInitialized();

  final supportDir = await getApplicationSupportDirectory();
  final cacheDir = await getApplicationCacheDirectory();
  await AppLog.init(supportDir);

  final db = await AppDatabase.open(supportDir);
  final repo = LibraryRepository(db);
  final settings = await SettingsService.load(supportDir);
  final artwork = ArtworkCache(
    Directory(p.join(cacheDir.path, 'artwork')),
    remoteBaseUrl: BuiltInPublicDrive.coversBaseUrl,
  );
  await artwork.ensureReady();

  final sources = SourceManager(repo);
  final builtInDrives = await sources.ensureBuiltInPublicDrives();
  final catalog = CatalogService(repo, sources, supportDir);
  final scanner = LibraryScanner(repo, sources, artwork);
  final proxy = StreamProxy(
    repo,
    sources,
    settings,
    Directory(p.join(cacheDir.path, 'streams')),
  );
  await proxy.start();

  final offline = OfflineManager(
    repo,
    sources,
    Directory(p.join(supportDir.path, 'offline')),
  );
  final lyrics = LyricsService(repo, sources);
  final player = PlayerController(repo, proxy, artwork, settings);
  await player.init();

  final services = AppServices(
    db: db,
    repo: repo,
    settings: settings,
    artwork: artwork,
    sources: sources,
    catalog: catalog,
    scanner: scanner,
    proxy: proxy,
    offline: offline,
    lyrics: lyrics,
    player: player,
  );

  final uninitializedBuiltIns =
      builtInDrives.where((c) => c.lastScan == null).toList();
  if (uninitializedBuiltIns.isNotEmpty) {
    await catalog.importBundledAsset(uninitializedBuiltIns);
  }

  unawaited(() async {
    final synced = builtInDrives.isNotEmpty
        ? await catalog.syncFromUrl(builtInDrives)
        : false;
    if (settings.autoScanOnStart && sources.configs.isNotEmpty) {
      await scanner.scanAll();
    } else if (!synced) {
      final pendingBuiltIns =
          builtInDrives.where((c) => c.lastScan == null).toList();
      for (final c in pendingBuiltIns) {
        await scanner.scanSource(c);
      }
    }
  }());

  runApp(AuroraApp(services: services));

  if (BatteryOptimization.isSupported) {
    unawaited(BatteryOptimization.getExitDiagnostics().then((lines) {
      for (final line in lines) {
        AppLog.write('DIAG', line);
      }
    }));
  }
}

import 'dart:io';

import 'package:flutter/material.dart';

import 'data/database.dart';
import 'data/library_repository.dart';
import 'player/offline_manager.dart';
import 'player/player_controller.dart';
import 'player/stream_proxy.dart';
import 'scanner/library_scanner.dart';
import 'services/artwork_cache.dart';
import 'services/catalog_service.dart';
import 'services/lyrics_service.dart';
import 'services/settings_service.dart';
import 'sources/source_manager.dart';
import 'ui/shell/app_shell.dart';
import 'ui/theme.dart';

class AppServices {
  AppServices({
    required this.db,
    required this.repo,
    required this.settings,
    required this.artwork,
    required this.sources,
    required this.catalog,
    required this.scanner,
    required this.proxy,
    required this.offline,
    required this.lyrics,
    required this.player,
  });

  final AppDatabase db;
  final LibraryRepository repo;
  final SettingsService settings;
  final ArtworkCache artwork;
  final SourceManager sources;
  final CatalogService catalog;
  final LibraryScanner scanner;
  final StreamProxy proxy;
  final OfflineManager offline;
  final LyricsService lyrics;
  final PlayerController player;

  Future<void> dispose() async {
    player.dispose();
    await proxy.dispose();
    sources.dispose();
    settings.dispose();
    db.dispose();
  }
}

class AppScope extends InheritedWidget {
  const AppScope({
    super.key,
    required this.services,
    required super.child,
  });

  final AppServices services;

  static AppServices of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'Không tìm thấy AppScope trong cây widget');
    return scope!.services;
  }

  @override
  bool updateShouldNotify(AppScope oldWidget) => services != oldWidget.services;
}

class AuroraApp extends StatefulWidget {
  const AuroraApp({super.key, required this.services});
  final AppServices services;

  @override
  State<AuroraApp> createState() => _AuroraAppState();
}

class _AuroraAppState extends State<AuroraApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (Platform.isAndroid &&
        (state == AppLifecycleState.paused ||
            state == AppLifecycleState.hidden)) {
      // Giải phóng RAM ảnh giải nén khi màn hình tắt/xuống nền (sẽ đọc lại tức thì từ cache đĩa).
      PaintingBinding.instance.imageCache.clear();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    // Trên Android, Activity có thể bị hệ thống thu hồi trong lúc AudioService
    // vẫn đang phát nhạc nền -> không tự huỷ Player & StreamProxy.
    if (!Platform.isAndroid) {
      widget.services.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final services = widget.services;
    return AppScope(
      services: services,
      child: ListenableBuilder(
        listenable: Listenable.merge([services.settings, services.player]),
        builder: (context, _) {
          final seed = services.settings.dynamicColor
              ? services.player.accentColor
              : null;
          return MaterialApp(
            title: 'ViệtHVQ Music',
            debugShowCheckedModeBanner: false,
            themeMode: services.settings.themeMode,
            theme: AppTheme.build(Brightness.light, seed),
            darkTheme: AppTheme.build(Brightness.dark, seed),
            home: const AppShell(),
          );
        },
      ),
    );
  }
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

/// Quản lý cấu hình ứng dụng, tự động lưu xuống file settings.json.
class SettingsService extends ChangeNotifier {
  SettingsService._(this._file);

  final File _file;
  Timer? _saveTimer;

  static const eqFrequencies = <int>[
    32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000,
  ];

  static const eqPresets = <String, List<double>>{
    'Phẳng': [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
    'Tăng Bass': [6, 5, 4, 2, 0, 0, 0, 1, 2, 2],
    'Giọng hát': [-2, -1, 0, 2, 4, 4, 3, 2, 0, -1],
    'Rock': [4, 3, 2, 0, -1, 0, 2, 3, 4, 4],
    'Jazz': [3, 2, 1, 2, -1, -1, 0, 1, 2, 3],
    'Cổ điển': [4, 3, 2, 1, -1, -1, 0, 2, 3, 4],
    'Acoustic': [3, 2, 1, 1, 2, 1, 2, 3, 2, 1],
    'Điện tử': [5, 4, 2, 0, -1, 1, 2, 3, 4, 5],
    'Đêm khuya': [-3, -2, 0, 2, 3, 2, 1, 0, -2, -3],
  };

  ThemeMode _themeMode = ThemeMode.dark;
  bool _dynamicColor = true;
  bool _eqEnabled = false;
  String _eqPreset = 'Phẳng';
  List<double> _eqBands = List<double>.filled(10, 0.0);
  bool _replayGain = false;
  double _playbackSpeed = 1.0;
  double _volume = 0.85;
  int _maxCacheMb = 1024;
  bool _autoScanOnStart = false;

  ThemeMode get themeMode => _themeMode;
  bool get dynamicColor => _dynamicColor;
  bool get eqEnabled => _eqEnabled;
  String get eqPreset => _eqPreset;
  List<double> get eqBands => List.unmodifiable(_eqBands);
  bool get replayGain => _replayGain;
  double get playbackSpeed => _playbackSpeed;
  double get volume => _volume;
  int get maxCacheMb => _maxCacheMb;
  bool get autoScanOnStart => _autoScanOnStart;

  static Future<SettingsService> load(Directory dir) async {
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final file = File(p.join(dir.path, 'settings.json'));
    final service = SettingsService._(file);
    if (await file.exists()) {
      try {
        final raw = await file.readAsString();
        final j = jsonDecode(raw) as Map<String, dynamic>;
        service._applyJson(j);
      } catch (_) {}
    }
    return service;
  }

  void _applyJson(Map<String, dynamic> j) {
    final tm = j['themeMode'] as String?;
    if (tm != null) {
      _themeMode = ThemeMode.values.asNameMap()[tm] ?? ThemeMode.dark;
    }
    _dynamicColor = j['dynamicColor'] as bool? ?? true;
    _eqEnabled = j['eqEnabled'] as bool? ?? false;
    _eqPreset = j['eqPreset'] as String? ?? 'Phẳng';
    final bands = j['eqBands'];
    if (bands is List && bands.length == 10) {
      _eqBands = [
        for (final v in bands) (v as num).toDouble().clamp(-12.0, 12.0),
      ];
    }
    _replayGain = j['replayGain'] as bool? ?? false;
    _playbackSpeed =
        ((j['playbackSpeed'] as num?)?.toDouble() ?? 1.0).clamp(0.5, 2.0);
    _volume = ((j['volume'] as num?)?.toDouble() ?? 0.85).clamp(0.0, 1.0);
    _maxCacheMb = ((j['maxCacheMb'] as num?)?.toInt() ?? 1024).clamp(128, 16384);
    _autoScanOnStart = j['autoScanOnStart'] as bool? ?? false;
  }

  void setThemeMode(ThemeMode mode) {
    if (_themeMode == mode) return;
    _themeMode = mode;
    _scheduleSave();
    notifyListeners();
  }

  void setDynamicColor(bool value) {
    if (_dynamicColor == value) return;
    _dynamicColor = value;
    _scheduleSave();
    notifyListeners();
  }

  void setEqEnabled(bool value) {
    if (_eqEnabled == value) return;
    _eqEnabled = value;
    _scheduleSave();
    notifyListeners();
  }

  void applyEqPreset(String name) {
    final preset = eqPresets[name];
    if (preset == null) return;
    _eqPreset = name;
    _eqBands = List<double>.from(preset);
    _scheduleSave();
    notifyListeners();
  }

  void setEqBand(int index, double gainDb) {
    if (index < 0 || index >= _eqBands.length) return;
    _eqBands[index] = gainDb.clamp(-12.0, 12.0);
    _eqPreset = 'Tuỳ chỉnh';
    _scheduleSave();
    notifyListeners();
  }

  void setReplayGain(bool value) {
    if (_replayGain == value) return;
    _replayGain = value;
    _scheduleSave();
    notifyListeners();
  }

  void setPlaybackSpeed(double value) {
    final v = value.clamp(0.5, 2.0);
    if (_playbackSpeed == v) return;
    _playbackSpeed = v;
    _scheduleSave();
    notifyListeners();
  }

  void setVolume(double value) {
    final v = value.clamp(0.0, 1.0);
    if (_volume == v) return;
    _volume = v;
    _scheduleSave();
    notifyListeners();
  }

  void setMaxCacheMb(int mb) {
    final v = mb.clamp(128, 16384);
    if (_maxCacheMb == v) return;
    _maxCacheMb = v;
    _scheduleSave();
    notifyListeners();
  }

  void setAutoScanOnStart(bool value) {
    if (_autoScanOnStart == value) return;
    _autoScanOnStart = value;
    _scheduleSave();
    notifyListeners();
  }

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 300), _writeNow);
  }

  Future<void> _writeNow() async {
    try {
      final data = {
        'themeMode': _themeMode.name,
        'dynamicColor': _dynamicColor,
        'eqEnabled': _eqEnabled,
        'eqPreset': _eqPreset,
        'eqBands': _eqBands,
        'replayGain': _replayGain,
        'playbackSpeed': _playbackSpeed,
        'volume': _volume,
        'maxCacheMb': _maxCacheMb,
        'autoScanOnStart': _autoScanOnStart,
      };
      await _file.writeAsString(jsonEncode(data));
    } catch (_) {}
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    super.dispose();
  }
}

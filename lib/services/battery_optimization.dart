import 'dart:io';

import 'package:flutter/services.dart';

/// Cầu nối tới Android để kiểm tra / xin tắt tối ưu pin, giúp app giữ mạng
/// khi phát nhạc nền lúc tắt màn hình (đặc biệt trên MIUI / HyperOS).
class BatteryOptimization {
  static const _channel = MethodChannel('com.viethvq.music_app/battery');

  static bool get isSupported => Platform.isAndroid;

  static Future<bool> isIgnoring() async {
    if (!isSupported) return true;
    try {
      return await _channel.invokeMethod<bool>('isIgnoringBatteryOptimizations') ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> request() async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<bool>('requestIgnoreBatteryOptimizations');
    } catch (_) {}
  }

  static Future<void> openAppSettings() async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<bool>('openAppSettings');
    } catch (_) {}
  }
}

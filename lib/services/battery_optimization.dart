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

  static Future<bool> areNotificationsEnabled() async {
    if (!isSupported) return true;
    try {
      return await _channel.invokeMethod<bool>('areNotificationsEnabled') ??
          true;
    } catch (_) {
      return true;
    }
  }

  static Future<void> openNotificationSettings() async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<bool>('openNotificationSettings');
    } catch (_) {}
  }

  /// Đọc thông tin môi trường & lý do tiến trình bị đóng gần nhất (Android 11+).
  static Future<List<String>> getExitDiagnostics() async {
    if (!isSupported) return const [];
    try {
      final list = await _channel.invokeListMethod<String>('getExitDiagnostics');
      return list ?? const [];
    } catch (_) {
      return const [];
    }
  }

  /// Xin hoặc nhả AudioFocus (AUDIOFOCUS_GAIN / USAGE_MEDIA) chuẩn Android
  /// để hệ điều hành ghi nhận app đang phát nhạc hợp lệ khi chạy nền.
  static Future<bool> setAudioFocus(bool enabled) async {
    if (!isSupported) return true;
    try {
      return await _channel.invokeMethod<bool>(
              'setAudioFocus', {'enabled': enabled}) ??
          false;
    } catch (_) {
      return false;
    }
  }
}

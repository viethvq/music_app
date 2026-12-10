import 'dart:io';

import 'package:flutter/services.dart';

/// Trạng thái USB DAC & chế độ Bit-Perfect trên Android 14+ (API 34+).
class UsbDacStatus {
  const UsbDacStatus({
    required this.supported,
    required this.connected,
    required this.active,
    this.deviceName = '',
    this.sampleRate = 0,
    this.message = '',
  });

  final bool supported;
  final bool connected;
  final bool active;
  final String deviceName;
  final int sampleRate;
  final String message;

  static const unsupported = UsbDacStatus(
    supported: false,
    connected: false,
    active: false,
    message: 'Chỉ hỗ trợ Android 14 trở lên',
  );

  factory UsbDacStatus.fromMap(Map<Object?, Object?> map) {
    return UsbDacStatus(
      supported: map['supported'] as bool? ?? false,
      connected: map['connected'] as bool? ?? false,
      active: map['active'] as bool? ?? false,
      deviceName: map['deviceName'] as String? ?? '',
      sampleRate: (map['sampleRate'] as num?)?.toInt() ?? 0,
      message: map['message'] as String? ?? '',
    );
  }
}

/// Cầu nối DSP native Android:
/// 1. DynamicsProcessing (API 28+): EQ 10-band + MSEB + Limiter chống vỡ tiếng
///    không đi qua libavfilter (tránh lỗi "Audio filter initialization failed").
/// 2. USB DAC Bit-Perfect (Android 14+ / API 34+): MIXER_BEHAVIOR_BIT_PERFECT.
class AudioDspService {
  static const _channel = MethodChannel('com.viethvq.music_app/audio_dsp');

  static bool get isAndroid => Platform.isAndroid;

  static Future<bool> setAndroidEq({
    required bool enabled,
    required List<double> bands,
  }) async {
    if (!isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('setEqBands', {
            'enabled': enabled,
            'bands': bands,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<UsbDacStatus> configureUsbBitPerfect({
    required bool enabled,
    int sampleRate = 44100,
  }) async {
    if (!isAndroid) return UsbDacStatus.unsupported;
    try {
      final res = await _channel.invokeMethod<Map<Object?, Object?>>(
        'configureUsbBitPerfect',
        {'enabled': enabled, 'sampleRate': sampleRate},
      );
      if (res == null) return UsbDacStatus.unsupported;
      return UsbDacStatus.fromMap(res);
    } catch (_) {
      return UsbDacStatus.unsupported;
    }
  }

  static Future<UsbDacStatus> getUsbDacStatus() async {
    if (!isAndroid) return UsbDacStatus.unsupported;
    try {
      final res = await _channel
          .invokeMethod<Map<Object?, Object?>>('getUsbDacStatus');
      if (res == null) return UsbDacStatus.unsupported;
      return UsbDacStatus.fromMap(res);
    } catch (_) {
      return UsbDacStatus.unsupported;
    }
  }
}

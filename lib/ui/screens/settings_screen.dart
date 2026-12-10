import 'dart:io';

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/utils.dart';
import '../../services/battery_optimization.dart';
import '../player/equalizer_sheet.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen>
    with WidgetsBindingObserver {
  int _streamBytes = 0;
  int _artBytes = 0;
  int _offlineBytes = 0;
  bool? _batteryIgnored;
  bool? _notifEnabled;
  String _usbDacMessage = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _refreshSizes();
      _refreshBattery();
      _refreshUsbDac();
    });
  }

  Future<void> _refreshUsbDac() async {
    if (!Platform.isAndroid) return;
    final player = AppScope.of(context).player;
    await player.refreshUsbDacStatus();
    if (mounted) {
      setState(() => _usbDacMessage = player.usbDacStatus.message);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshBattery();
      _refreshUsbDac();
    }
  }

  Future<void> _refreshBattery() async {
    if (!BatteryOptimization.isSupported) return;
    final res = await Future.wait([
      BatteryOptimization.isIgnoring(),
      BatteryOptimization.areNotificationsEnabled(),
    ]);
    if (mounted) {
      setState(() {
        _batteryIgnored = res[0];
        _notifEnabled = res[1];
      });
    }
  }

  Future<void> _refreshSizes() async {
    final s = AppScope.of(context);
    final results = await Future.wait([
      s.proxy.cacheBytes(),
      s.artwork.totalBytes(),
      s.offline.totalBytes(),
    ]);
    if (!mounted) return;
    setState(() {
      _streamBytes = results[0];
      _artBytes = results[1];
      _offlineBytes = results[2];
    });
  }

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final settings = services.settings;
    final scheme = Theme.of(context).colorScheme;

    return ListenableBuilder(
      listenable: Listenable.merge([settings, services.repo]),
      builder: (context, _) {
        final stats = services.repo.stats();
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 110),
          children: [
            const Text('Cài đặt',
                style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
            const SizedBox(height: 16),

            // Giao diện
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Giao diện',
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 12),
                    SegmentedButton<ThemeMode>(
                      segments: const [
                        ButtonSegment(
                            value: ThemeMode.dark, label: Text('Tối')),
                        ButtonSegment(
                            value: ThemeMode.light, label: Text('Sáng')),
                        ButtonSegment(
                            value: ThemeMode.system, label: Text('Hệ thống')),
                      ],
                      selected: {settings.themeMode},
                      onSelectionChanged: (s) => settings.setThemeMode(s.first),
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Màu động theo ảnh bìa'),
                      subtitle: const Text(
                          'Tự đổi tông màu nhấn theo bài hát đang phát'),
                      value: settings.dynamicColor,
                      onChanged: settings.setDynamicColor,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),

            // Âm thanh & Quét
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Âm thanh & Thư viện',
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w700)),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.graphic_eq_rounded),
                      title: const Text('Tinh chỉnh âm thanh (MSEB & EQ 10-band)'),
                      subtitle: Text(() {
                        final parts = <String>[];
                        if (settings.msebEnabled) parts.add('MSEB');
                        if (settings.eqEnabled) {
                          parts.add('EQ (${settings.eqPreset})');
                        }
                        return parts.isEmpty
                            ? 'Đang tắt · Chạm để tuỳ chỉnh chất âm'
                            : 'Đang bật · ${parts.join(' + ')}';
                      }()),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => showEqualizerSheet(context),
                    ),
                    if (Platform.isWindows)
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('WASAPI Exclusive (Bit-Perfect)'),
                        subtitle: const Text(
                            'Bỏ qua Windows Mixer, xuất trực tiếp ra USB DAC (chiếm độc quyền thiết bị khi phát)'),
                        value: settings.exclusiveAudio,
                        onChanged: (v) {
                          settings.setExclusiveAudio(v);
                          services.player.applyExclusiveOutput();
                        },
                      ),
                    if (Platform.isAndroid)
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('USB DAC Bit-Perfect (Android 14+)'),
                        subtitle: Text(
                          _usbDacMessage.isNotEmpty
                              ? _usbDacMessage
                              : 'Bỏ qua Android mixer khi cắm USB DAC hỗ trợ Bit-Perfect',
                        ),
                        value: settings.exclusiveAudio,
                        onChanged: (v) async {
                          settings.setExclusiveAudio(v);
                          await services.player.applyExclusiveOutput();
                          if (mounted) {
                            setState(() => _usbDacMessage =
                                services.player.usbDacStatus.message);
                          }
                        },
                      ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('ReplayGain'),
                      subtitle: const Text(
                          'Chỉ nên bật khi toàn bộ kho nhạc có thẻ ReplayGain đồng nhất'),
                      value: settings.replayGain,
                      onChanged: (v) {
                        settings.setReplayGain(v);
                        services.player.applyAudioFilters();
                      },
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Tự động quét nguồn khi mở app'),
                      value: settings.autoScanOnStart,
                      onChanged: settings.setAutoScanOnStart,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),

            if (BatteryOptimization.isSupported) ...[
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Phát nhạc nền',
                          style: TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w700)),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          _batteryIgnored == true
                              ? Icons.battery_charging_full_rounded
                              : Icons.battery_alert_rounded,
                          color: _batteryIgnored == true
                              ? scheme.primary
                              : scheme.error,
                        ),
                        title: const Text('Tắt tối ưu pin cho ViệtHVQ Music'),
                        subtitle: Text(_batteryIgnored == true
                            ? 'Đã tắt – app giữ mạng khi tắt màn hình'
                            : 'Nên tắt để không bị mất mạng / lỗi chuyển bài khi tắt màn hình'),
                        trailing: _batteryIgnored == true
                            ? null
                            : FilledButton.tonal(
                                onPressed: BatteryOptimization.request,
                                child: const Text('Tắt'),
                              ),
                      ),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          _notifEnabled == true
                              ? Icons.notifications_active_rounded
                              : Icons.notifications_off_rounded,
                          color: _notifEnabled == true
                              ? scheme.primary
                              : scheme.error,
                        ),
                        title: const Text('Thông báo điều khiển nhạc nền'),
                        subtitle: Text(_notifEnabled == true
                            ? 'Đã bật – hiện trình phát trên thanh thông báo'
                            : 'Đang tắt – bắt buộc bật để Android không đóng app sau 20 phút'),
                        trailing: _notifEnabled == true
                            ? null
                            : FilledButton.tonal(
                                onPressed:
                                    BatteryOptimization.openNotificationSettings,
                                child: const Text('Bật'),
                              ),
                      ),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.settings_applications_rounded),
                        title: const Text('Mở cài đặt ứng dụng'),
                        subtitle: const Text(
                            'Samsung: Pin → Không hạn chế · Thêm vào Ứng dụng không bao giờ ngủ'),
                        trailing: const Icon(Icons.open_in_new_rounded),
                        onTap: BatteryOptimization.openAppSettings,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
            ],

            // Bộ nhớ đệm
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Bộ nhớ đệm & Ngoại tuyến',
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        const Text('Giới hạn cache stream'),
                        const Spacer(),
                        Text('${settings.maxCacheMb} MB',
                            style: TextStyle(
                                color: scheme.primary,
                                fontWeight: FontWeight.w700)),
                      ],
                    ),
                    Slider(
                      value: settings.maxCacheMb.toDouble(),
                      min: 256,
                      max: 4096,
                      divisions: 15,
                      onChanged: (v) => settings.setMaxCacheMb(v.round()),
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Cache bài hát đang phát'),
                      subtitle: Text(formatBytes(_streamBytes)),
                      trailing: TextButton(
                        onPressed: () async {
                          await services.proxy.clearCache();
                          await _refreshSizes();
                        },
                        child: const Text('Xoá'),
                      ),
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Cache ảnh bìa'),
                      subtitle: Text(formatBytes(_artBytes)),
                      trailing: TextButton(
                        onPressed: () async {
                          await services.artwork.clear();
                          await _refreshSizes();
                        },
                        child: const Text('Xoá'),
                      ),
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Nhạc đã tải ngoại tuyến'),
                      subtitle: Text(formatBytes(_offlineBytes)),
                      trailing: TextButton(
                        onPressed: () async {
                          await services.offline.clearAll();
                          await _refreshSizes();
                        },
                        child: const Text('Xoá hết'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),

            // Thống kê
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Thống kê thư viện',
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 24,
                      runSpacing: 12,
                      children: [
                        _StatItem('Bài hát', '${stats['tracks']}'),
                        _StatItem('Album', '${stats['albums']}'),
                        _StatItem('Nghệ sĩ', '${stats['artists']}'),
                        _StatItem(
                          'Tổng thời lượng',
                          formatDuration(
                              Duration(milliseconds: stats['duration'] ?? 0),
                              long: true),
                        ),
                        _StatItem(
                            'Tổng dung lượng', formatBytes(stats['size'] ?? 0)),
                        _StatItem('Tổng lượt nghe', '${stats['plays']}'),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _StatItem extends StatelessWidget {
  const _StatItem(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(value,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        Text(label,
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
      ],
    );
  }
}

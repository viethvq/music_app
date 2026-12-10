import 'package:flutter/material.dart';

import '../../app.dart';
import '../../services/settings_service.dart';

Future<void> showEqualizerSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => const _EqualizerSheet(),
  );
}

class _EqualizerSheet extends StatefulWidget {
  const _EqualizerSheet();

  @override
  State<_EqualizerSheet> createState() => _EqualizerSheetState();
}

class _EqualizerSheetState extends State<_EqualizerSheet> {
  int _tab = 0; // 0 = MSEB (Chất âm), 1 = EQ 10-band

  String _freqLabel(int hz) =>
      hz >= 1000 ? '${(hz / 1000).toStringAsFixed(0)}k' : '$hz';

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final settings = services.settings;
    final player = services.player;
    final scheme = Theme.of(context).colorScheme;

    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final bands = settings.eqBands;
        final mseb = settings.msebValues;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.graphic_eq_rounded, color: scheme.primary),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'Tinh chỉnh âm thanh (MSEB & EQ)',
                          style: TextStyle(
                              fontSize: 18, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ChoiceChip(
                        avatar: const Icon(Icons.tune_rounded, size: 18),
                        label: Text(
                            'MSEB${settings.msebEnabled ? ' · Bật' : ''}'),
                        selected: _tab == 0,
                        onSelected: (_) => setState(() => _tab = 0),
                      ),
                      ChoiceChip(
                        avatar: const Icon(Icons.equalizer_rounded, size: 18),
                        label: Text(
                            'EQ 10-band${settings.eqEnabled ? ' · Bật' : ''}'),
                        selected: _tab == 1,
                        onSelected: (_) => setState(() => _tab = 1),
                      ),
                    ],
                  ),
                const SizedBox(height: 12),
                if (_tab == 0) ...[
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Chỉnh chất âm trực quan (tự chống vỡ tiếng)',
                          style: TextStyle(fontSize: 13),
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          settings.resetMseb();
                          player.applyAudioFilters();
                        },
                        child: const Text('Đặt lại'),
                      ),
                      Switch(
                        value: settings.msebEnabled,
                        onChanged: (v) {
                          settings.setMsebEnabled(v);
                          player.applyAudioFilters();
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  for (var i = 0;
                      i < SettingsService.msebDefinitions.length;
                      i++) ...[
                    Row(
                      children: [
                        Text(
                          SettingsService.msebDefinitions[i].title,
                          style: const TextStyle(
                              fontSize: 13.5, fontWeight: FontWeight.w600),
                        ),
                        const Spacer(),
                        Text(
                          '${mseb[i] > 0 ? '+' : ''}${mseb[i].toStringAsFixed(0)}',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: mseb[i].abs() >= 0.5
                                ? scheme.primary
                                : scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        SizedBox(
                          width: 68,
                          child: Text(
                            SettingsService.msebDefinitions[i].low,
                            style: TextStyle(
                                fontSize: 11, color: scheme.onSurfaceVariant),
                          ),
                        ),
                        Expanded(
                          child: Slider(
                            value: mseb[i],
                            min: -10,
                            max: 10,
                            divisions: 20,
                            onChanged: (v) {
                              if (!settings.msebEnabled) {
                                settings.setMsebEnabled(true);
                              }
                              settings.setMsebValue(i, v);
                              player.scheduleAudioFilters();
                            },
                          ),
                        ),
                        SizedBox(
                          width: 68,
                          child: Text(
                            SettingsService.msebDefinitions[i].high,
                            textAlign: TextAlign.end,
                            style: TextStyle(
                                fontSize: 11, color: scheme.onSurfaceVariant),
                          ),
                        ),
                      ],
                    ),
                  ],
                ] else ...[
                  Row(
                    children: [
                      const Expanded(
                        child: Text('Bật Equalizer 10 dải tần',
                            style: TextStyle(fontWeight: FontWeight.w600)),
                      ),
                      Switch(
                        value: settings.eqEnabled,
                        onChanged: (v) {
                          settings.setEqEnabled(v);
                          player.applyAudioFilters();
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final entry in SettingsService.eqPresets.entries)
                        ChoiceChip(
                          label: Text(entry.key),
                          selected: settings.eqPreset == entry.key,
                          onSelected: (_) {
                            settings.applyEqPreset(entry.key);
                            if (!settings.eqEnabled) {
                              settings.setEqEnabled(true);
                            }
                            player.applyAudioFilters();
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    height: 200,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        for (var i = 0;
                            i < SettingsService.eqFrequencies.length;
                            i++)
                          Expanded(
                            child: Column(
                              children: [
                                Text(
                                  '${bands[i] >= 0 ? '+' : ''}${bands[i].toStringAsFixed(0)}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                                Expanded(
                                  child: RotatedBox(
                                    quarterTurns: 3,
                                    child: Slider(
                                      value: bands[i],
                                      min: -12,
                                      max: 12,
                                      divisions: 24,
                                      onChanged: settings.eqEnabled
                                          ? (v) {
                                              settings.setEqBand(i, v);
                                              player.scheduleAudioFilters();
                                            }
                                          : null,
                                    ),
                                  ),
                                ),
                                Text(
                                  _freqLabel(SettingsService.eqFrequencies[i]),
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
                const Divider(height: 24),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('ReplayGain (cân bằng âm lượng bài)'),
                  value: settings.replayGain,
                  onChanged: (v) {
                    settings.setReplayGain(v);
                    player.applyAudioFilters();
                  },
                ),
                Row(
                  children: [
                    const Text('Tốc độ phát',
                        style: TextStyle(fontWeight: FontWeight.w500)),
                    const Spacer(),
                    Text('${settings.playbackSpeed.toStringAsFixed(2)}x',
                        style: TextStyle(
                            color: scheme.primary,
                            fontWeight: FontWeight.w700)),
                  ],
                ),
                Slider(
                  value: settings.playbackSpeed,
                  min: 0.5,
                  max: 2.0,
                  divisions: 15,
                  onChanged: (v) => player.setSpeed(v),
                ),
              ],
            ),
          ),
        ),
        );
      },
    );
  }
}

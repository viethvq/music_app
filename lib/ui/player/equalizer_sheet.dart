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

class _EqualizerSheet extends StatelessWidget {
  const _EqualizerSheet();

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
        return Padding(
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
                        'Bộ cân bằng âm thanh (EQ)',
                        style: TextStyle(
                            fontSize: 18, fontWeight: FontWeight.w700),
                      ),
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
                const SizedBox(height: 12),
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
                const SizedBox(height: 16),
                SizedBox(
                  height: 210,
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
                                            player.applyAudioFilters();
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
        );
      },
    );
  }
}

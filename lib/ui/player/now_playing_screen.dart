import 'dart:io';

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/utils.dart';
import '../../player/player_controller.dart';
import '../widgets/add_to_playlist_dialog.dart';
import '../widgets/artwork_widget.dart';
import 'equalizer_sheet.dart';
import 'lyrics_view.dart';

class NowPlayingScreen extends StatefulWidget {
  const NowPlayingScreen({super.key});

  @override
  State<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends State<NowPlayingScreen> {
  bool _showLyrics = false;
  double? _dragValue;

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final player = services.player;
    final offline = services.offline;
    final scheme = Theme.of(context).colorScheme;

    return ListenableBuilder(
      listenable: Listenable.merge([player, offline]),
      builder: (context, _) {
        final track = player.currentTrack;
        if (track == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Đang phát')),
            body: const Center(child: Text('Không có bài hát nào trong hàng đợi')),
          );
        }

        final dur = player.duration;
        final maxMs = dur.inMilliseconds > 0 ? dur.inMilliseconds.toDouble() : 1.0;
        final posMs = (_dragValue ?? player.position.inMilliseconds.toDouble())
            .clamp(0.0, maxMs);
        final isOffline = track.offlinePath != null &&
            File(track.offlinePath!).existsSync();
        final dlProgress = offline.activeProgress[track.id];

        return Scaffold(
          body: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  scheme.primary.withValues(alpha: 0.30),
                  Theme.of(context).scaffoldBackgroundColor,
                  Theme.of(context).scaffoldBackgroundColor,
                ],
              ),
            ),
            child: SafeArea(
              child: Column(
                children: [
                  // Top Bar
                  Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    child: Row(
                      children: [
                        IconButton(
                          icon: const Icon(Icons.keyboard_arrow_down_rounded,
                              size: 30),
                          onPressed: () => Navigator.pop(context),
                        ),
                        Expanded(
                          child: Column(
                            children: [
                              Text(
                                'ĐANG PHÁT TỪ ${services.sources.configOf(track.sourceId)?.name.toUpperCase() ?? 'THƯ VIỆN'}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  letterSpacing: 1.0,
                                  fontWeight: FontWeight.w700,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                              if (player.sleepRemaining != null)
                                Text(
                                  'Hẹn giờ tắt: ${formatDuration(player.sleepRemaining!)}',
                                  style: TextStyle(
                                      fontSize: 11, color: scheme.primary),
                                ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: _showLyrics ? 'Hiện ảnh bìa' : 'Lời bài hát',
                          icon: Icon(_showLyrics
                              ? Icons.album_rounded
                              : Icons.lyrics_rounded),
                          color: _showLyrics ? scheme.primary : null,
                          onPressed: () =>
                              setState(() => _showLyrics = !_showLyrics),
                        ),
                        IconButton(
                          tooltip: 'Hàng đợi',
                          icon: const Icon(Icons.queue_music_rounded),
                          onPressed: () => _showQueueSheet(context),
                        ),
                      ],
                    ),
                  ),

                  // Cover hoặc Lời bài hát
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 250),
                      child: _showLyrics
                          ? const LyricsView(key: ValueKey('lyrics'))
                          : Center(
                              key: const ValueKey('art'),
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                      maxWidth: 360, maxHeight: 360),
                                  child: AspectRatio(
                                    aspectRatio: 1,
                                    child: Container(
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(22),
                                        boxShadow: [
                                          BoxShadow(
                                            color: Colors.black
                                                .withValues(alpha: 0.45),
                                            blurRadius: 32,
                                            offset: const Offset(0, 14),
                                          ),
                                        ],
                                      ),
                                      child: ArtworkWidget(
                                        coverKey: track.coverKey,
                                        size: 360,
                                        radius: 22,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                    ),
                  ),

                  // Thông tin + Seek + Controls
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 620),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      track.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 22,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      '${track.displayArtist} · ${track.displayAlbum}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 14.5,
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                icon: Icon(
                                  track.favorite
                                      ? Icons.favorite_rounded
                                      : Icons.favorite_border_rounded,
                                  color: track.favorite ? scheme.error : null,
                                ),
                                onPressed: player.toggleFavoriteCurrent,
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          QualityBadge(track: track),
                          if (player.error != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              player.error!,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style:
                                  TextStyle(color: scheme.error, fontSize: 12),
                            ),
                          ],
                          const SizedBox(height: 12),
                          Slider(
                            value: posMs,
                            min: 0,
                            max: maxMs,
                            onChanged: (v) => setState(() => _dragValue = v),
                            onChangeEnd: (v) {
                              setState(() => _dragValue = null);
                              player.seek(Duration(milliseconds: v.round()));
                            },
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                formatDuration(
                                    Duration(milliseconds: posMs.round())),
                                style: TextStyle(
                                    fontSize: 12,
                                    color: scheme.onSurfaceVariant),
                              ),
                              Text(
                                formatDuration(dur),
                                style: TextStyle(
                                    fontSize: 12,
                                    color: scheme.onSurfaceVariant),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: [
                              IconButton(
                                icon: Icon(Icons.shuffle_rounded,
                                    color: player.shuffle
                                        ? scheme.primary
                                        : scheme.onSurfaceVariant),
                                onPressed: player.toggleShuffle,
                              ),
                              IconButton(
                                iconSize: 36,
                                icon: const Icon(Icons.skip_previous_rounded),
                                onPressed: player.previous,
                              ),
                              SizedBox(
                                width: 68,
                                height: 68,
                                child: FilledButton(
                                  style: FilledButton.styleFrom(
                                    shape: const CircleBorder(),
                                    padding: EdgeInsets.zero,
                                  ),
                                  onPressed: player.togglePlayPause,
                                  child: player.isBuffering
                                      ? const SizedBox(
                                          width: 26,
                                          height: 26,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2.5,
                                            color: Colors.white,
                                          ),
                                        )
                                      : Icon(
                                          player.isPlaying
                                              ? Icons.pause_rounded
                                              : Icons.play_arrow_rounded,
                                          size: 38,
                                        ),
                                ),
                              ),
                              IconButton(
                                iconSize: 36,
                                icon: const Icon(Icons.skip_next_rounded),
                                onPressed: () => player.next(),
                              ),
                              IconButton(
                                icon: Icon(
                                  player.repeat == PlayRepeatMode.one
                                      ? Icons.repeat_one_rounded
                                      : Icons.repeat_rounded,
                                  color: player.repeat != PlayRepeatMode.off
                                      ? scheme.primary
                                      : scheme.onSurfaceVariant,
                                ),
                                onPressed: player.cycleRepeat,
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceAround,
                            children: [
                              IconButton(
                                tooltip: 'Bộ cân bằng EQ & Tốc độ',
                                icon: const Icon(Icons.graphic_eq_rounded),
                                onPressed: () => showEqualizerSheet(context),
                              ),
                              IconButton(
                                tooltip: 'Hẹn giờ tắt nhạc',
                                icon: Icon(
                                  Icons.bedtime_rounded,
                                  color: player.sleepRemaining != null
                                      ? scheme.primary
                                      : null,
                                ),
                                onPressed: () => _pickSleepTimer(context),
                              ),
                              IconButton(
                                tooltip: 'Thêm vào playlist',
                                icon: const Icon(Icons.playlist_add_rounded),
                                onPressed: () =>
                                    showAddToPlaylistDialog(context, [track.id]),
                              ),
                              IconButton(
                                tooltip: isOffline
                                    ? 'Đã tải ngoại tuyến'
                                    : 'Tải về ngoại tuyến',
                                icon: dlProgress != null
                                    ? SizedBox(
                                        width: 20,
                                        height: 20,
                                        child: CircularProgressIndicator(
                                            value: dlProgress > 0
                                                ? dlProgress
                                                : null,
                                            strokeWidth: 2),
                                      )
                                    : Icon(
                                        isOffline
                                            ? Icons.offline_pin_rounded
                                            : Icons.download_for_offline_outlined,
                                        color:
                                            isOffline ? scheme.primary : null,
                                      ),
                                onPressed: () {
                                  if (isOffline) {
                                    offline.removeOffline(track);
                                  } else {
                                    offline.downloadTrack(track);
                                  }
                                },
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  void _pickSleepTimer(BuildContext context) {
    final player = AppScope.of(context).player;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const ListTile(
            title: Text('Hẹn giờ tắt nhạc',
                style: TextStyle(fontWeight: FontWeight.w700)),
          ),
          for (final mins in [15, 30, 45, 60, 90])
            ListTile(
              leading: const Icon(Icons.timer_outlined),
              title: Text('$mins phút'),
              onTap: () {
                player.setSleepTimer(Duration(minutes: mins));
                Navigator.pop(ctx);
              },
            ),
          if (player.sleepRemaining != null)
            ListTile(
              leading: const Icon(Icons.cancel_outlined),
              title: const Text('Huỷ hẹn giờ'),
              onTap: () {
                player.setSleepTimer(null);
                Navigator.pop(ctx);
              },
            ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  void _showQueueSheet(BuildContext context) {
    final player = AppScope.of(context).player;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.65,
        maxChildSize: 0.9,
        builder: (_, controller) => ListenableBuilder(
          listenable: player,
          builder: (_, _) => Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
                child: Row(
                  children: [
                    Text('Hàng đợi (${player.queue.length} bài)',
                        style: const TextStyle(
                            fontSize: 17, fontWeight: FontWeight.w700)),
                    const Spacer(),
                    TextButton(
                      onPressed: () {
                        player.clearQueue();
                        Navigator.pop(ctx);
                      },
                      child: const Text('Xoá tất cả'),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ReorderableListView.builder(
                  scrollController: controller,
                  itemCount: player.queue.length,
                  onReorderItem: player.reorderQueue,
                  itemBuilder: (_, i) {
                    final t = player.queue[i];
                    final cur = i == player.currentIndex;
                    return ListTile(
                      key: ValueKey('q_${t.id}_$i'),
                      leading: ArtworkWidget(coverKey: t.coverKey, size: 42),
                      title: Text(
                        t.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: cur ? FontWeight.w700 : null,
                          color: cur ? Theme.of(context).colorScheme.primary : null,
                        ),
                      ),
                      subtitle: Text(t.displayArtist,
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                      trailing: IconButton(
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () => player.removeFromQueue(i),
                      ),
                      onTap: () => player.jumpTo(i),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

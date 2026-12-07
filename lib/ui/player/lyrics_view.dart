import 'package:flutter/material.dart';

import '../../app.dart';
import '../../data/models.dart';
import '../../services/lyrics_service.dart';

/// Hiển thị lời bài hát đồng bộ (karaoke) hoặc lời thường. Chạm vào dòng để tua.
class LyricsView extends StatefulWidget {
  const LyricsView({super.key, this.compact = false});
  final bool compact;

  @override
  State<LyricsView> createState() => _LyricsViewState();
}

class _LyricsViewState extends State<LyricsView> {
  final ScrollController _scroll = ScrollController();
  int? _trackId;
  Future<LyricsData?>? _future;
  int _lastActiveIndex = -1;
  final Map<int, GlobalKey> _keys = {};

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _ensureLoaded(Track? track) {
    if (track == null) {
      _trackId = null;
      _future = null;
      return;
    }
    if (_trackId != track.id) {
      _trackId = track.id;
      _lastActiveIndex = -1;
      _keys.clear();
      _future = AppScope.of(context).lyrics.getLyrics(track);
    }
  }

  void _scrollTo(int index) {
    if (index < 0 || index == _lastActiveIndex) return;
    _lastActiveIndex = index;
    final key = _keys[index];
    final ctx = key?.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        alignment: 0.42,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final player = AppScope.of(context).player;
    final scheme = Theme.of(context).colorScheme;

    return ListenableBuilder(
      listenable: player,
      builder: (context, _) {
        final track = player.currentTrack;
        _ensureLoaded(track);
        if (track == null) {
          return Center(
            child: Text(
              'Chưa có bài hát nào đang phát',
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
          );
        }

        return FutureBuilder<LyricsData?>(
          future: _future,
          builder: (context, snap) {
            if (snap.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            final data = snap.data;
            if (data == null || data.lines.isEmpty) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.lyrics_outlined,
                          size: 44, color: scheme.onSurfaceVariant),
                      const SizedBox(height: 12),
                      Text(
                        'Chưa tìm thấy lời bài hát',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Đặt file .lrc cùng tên trong thư mục hoặc kết nối mạng để tự tra từ LRCLIB.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 12.5, color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              );
            }

            final active = data.indexAt(player.position);
            if (data.isSynced && active >= 0) {
              WidgetsBinding.instance
                  .addPostFrameCallback((_) => _scrollTo(active));
            }

            return ListView.builder(
              controller: _scroll,
              padding: EdgeInsets.symmetric(
                horizontal: widget.compact ? 14 : 24,
                vertical: widget.compact ? 16 : 32,
              ),
              itemCount: data.lines.length,
              itemBuilder: (ctx, i) {
                final line = data.lines[i];
                final isActive = i == active;
                final isPast = active >= 0 && i < active;
                final key = _keys.putIfAbsent(i, () => GlobalKey());

                return InkWell(
                  key: key,
                  borderRadius: BorderRadius.circular(10),
                  onTap: line.time == null
                      ? null
                      : () => player.seek(line.time!),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        vertical: 8, horizontal: 8),
                    child: AnimatedDefaultTextStyle(
                      duration: const Duration(milliseconds: 220),
                      style: TextStyle(
                        fontSize: widget.compact
                            ? (isActive ? 17 : 14.5)
                            : (isActive ? 22 : 17),
                        height: 1.45,
                        fontWeight:
                            isActive ? FontWeight.w700 : FontWeight.w500,
                        color: isActive
                            ? scheme.primary
                            : (isPast
                                ? scheme.onSurface.withValues(alpha: 0.45)
                                : scheme.onSurface.withValues(alpha: 0.78)),
                      ),
                      child: Text(line.text),
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }
}

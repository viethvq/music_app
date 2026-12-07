import 'dart:io';

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/utils.dart';
import '../../data/models.dart';
import 'add_to_playlist_dialog.dart';
import 'artwork_widget.dart';

class TrackTile extends StatelessWidget {
  const TrackTile({
    super.key,
    required this.track,
    this.onTap,
    this.indexNumber,
    this.showArtwork = true,
    this.trailingExtra,
  });

  final Track track;
  final VoidCallback? onTap;
  final int? indexNumber;
  final bool showArtwork;
  final Widget? trailingExtra;

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final player = services.player;
    final offline = services.offline;
    final scheme = Theme.of(context).colorScheme;

    return ListenableBuilder(
      listenable: Listenable.merge([player, offline]),
      builder: (context, _) {
        final active = player.currentTrack?.id == track.id;
        final progress = offline.activeProgress[track.id];
        final isOffline = track.offlinePath != null &&
            File(track.offlinePath!).existsSync();

        return ListTile(
          onTap: onTap ?? () => player.playTracks([track]),
          selected: active,
          selectedTileColor: scheme.primary.withValues(alpha: 0.12),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
          leading: showArtwork
              ? Stack(
                  alignment: Alignment.center,
                  children: [
                    ArtworkWidget(coverKey: track.coverKey, size: 46),
                    if (active)
                      Container(
                        width: 46,
                        height: 46,
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.48),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          player.isPlaying
                              ? Icons.equalizer_rounded
                              : Icons.pause_rounded,
                          color: scheme.primary,
                        ),
                      ),
                  ],
                )
              : SizedBox(
                  width: 32,
                  child: Center(
                    child: active
                        ? Icon(
                            player.isPlaying
                                ? Icons.equalizer_rounded
                                : Icons.pause_rounded,
                            color: scheme.primary,
                            size: 20,
                          )
                        : Text(
                            '${indexNumber ?? track.trackNo ?? '•'}',
                            style: TextStyle(
                              color: scheme.onSurfaceVariant,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                  ),
                ),
          title: Text(
            track.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              color: active ? scheme.primary : null,
            ),
          ),
          subtitle: Row(
            children: [
              if (isOffline) ...[
                Icon(Icons.offline_pin_rounded,
                    size: 14, color: scheme.primary),
                const SizedBox(width: 4),
              ],
              if (track.isLossless) ...[
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  margin: const EdgeInsets.only(right: 6),
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    track.codec.toUpperCase(),
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                      color: scheme.primary,
                    ),
                  ),
                ),
              ],
              Expanded(
                child: Text(
                  track.album.isEmpty
                      ? track.displayArtist
                      : '${track.displayArtist} · ${track.displayAlbum}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 12.5, color: scheme.onSurfaceVariant),
                ),
              ),
            ],
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (progress != null)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      value: progress > 0 ? progress : null,
                      strokeWidth: 2,
                    ),
                  ),
                ),
              if (track.favorite)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Icon(Icons.favorite_rounded,
                      size: 16, color: scheme.error),
                ),
              if (track.durationMs > 0)
                Text(
                  formatDuration(track.duration),
                  style:
                      TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                ),
              if (trailingExtra != null) trailingExtra!,
              PopupMenuButton<String>(
                icon: Icon(Icons.more_vert_rounded,
                    size: 20, color: scheme.onSurfaceVariant),
                onSelected: (v) => _onAction(context, v, isOffline),
                itemBuilder: (_) => [
                  const PopupMenuItem(
                      value: 'next', child: Text('Phát tiếp theo')),
                  const PopupMenuItem(
                      value: 'queue', child: Text('Thêm vào hàng đợi')),
                  const PopupMenuItem(
                      value: 'playlist', child: Text('Thêm vào playlist...')),
                  PopupMenuItem(
                    value: 'fav',
                    child: Text(
                        track.favorite ? 'Bỏ yêu thích' : 'Thêm vào yêu thích'),
                  ),
                  PopupMenuItem(
                    value: 'offline',
                    child: Text(isOffline
                        ? 'Xoá bản tải ngoại tuyến'
                        : 'Tải về nghe ngoại tuyến'),
                  ),
                  const PopupMenuItem(
                      value: 'info', child: Text('Thông tin kỹ thuật')),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _onAction(
      BuildContext context, String action, bool isOffline) async {
    final services = AppScope.of(context);
    switch (action) {
      case 'next':
        services.player.playNext(track);
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Sẽ phát "${track.title}" tiếp theo')));
      case 'queue':
        services.player.addToQueue([track]);
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Đã thêm "${track.title}" vào hàng đợi')));
      case 'playlist':
        await showAddToPlaylistDialog(context, [track.id]);
      case 'fav':
        track.favorite = !track.favorite;
        services.repo.setFavorite(track.id, track.favorite);
      case 'offline':
        if (isOffline) {
          await services.offline.removeOffline(track);
        } else {
          await services.offline.downloadTrack(track);
        }
      case 'info':
        await _showTrackInfo(context, track);
    }
  }

  Future<void> _showTrackInfo(BuildContext context, Track t) {
    final src = AppScope.of(context).sources.configOf(t.sourceId);
    return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t.title),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _row('Nghệ sĩ', t.displayArtist),
              _row('Album', t.displayAlbum),
              if (t.genre.isNotEmpty) _row('Thể loại', t.genre),
              if (t.year != null) _row('Năm', '${t.year}'),
              _row('Chất lượng',
                  t.qualityLabel.isEmpty ? t.extension.toUpperCase() : t.qualityLabel),
              _row('Thời lượng', formatDuration(t.duration)),
              _row('Dung lượng', formatBytes(t.size)),
              _row('Nguồn', src?.name ?? t.sourceId),
              _row('File', t.fileName),
              if (t.folder.isNotEmpty) _row('Thư mục', t.folder),
              _row('Lượt nghe', '${t.playCount}'),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Đóng')),
        ],
      ),
    );
  }

  Widget _row(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
                width: 96,
                child: Text(k,
                    style: const TextStyle(fontWeight: FontWeight.w600))),
            Expanded(child: SelectableText(v)),
          ],
        ),
      );
}

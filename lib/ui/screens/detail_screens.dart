import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/utils.dart';
import '../../data/models.dart';
import '../widgets/add_to_playlist_dialog.dart';
import '../widgets/artwork_widget.dart';
import '../widgets/track_tile.dart';

class AlbumDetailScreen extends StatelessWidget {
  const AlbumDetailScreen({super.key, required this.album});
  final Album album;

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;

    return ListenableBuilder(
      listenable: services.repo,
      builder: (context, _) {
        final tracks = services.repo.tracksOfAlbum(album.key);
        final totalDur = Duration(milliseconds: album.durationMs);

        return Scaffold(
          appBar: AppBar(title: Text(album.displayName)),
          body: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Wrap(
                    spacing: 20,
                    runSpacing: 16,
                    crossAxisAlignment: WrapCrossAlignment.end,
                    children: [
                      ArtworkWidget(
                        coverKey: album.coverKey,
                        size: 168,
                        radius: 16,
                      ),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 460),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              album.displayName,
                              style: const TextStyle(
                                  fontSize: 24, fontWeight: FontWeight.w800),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              album.displayArtist,
                              style: TextStyle(
                                  fontSize: 16, color: scheme.primary),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '${album.year != null ? '${album.year} · ' : ''}${tracks.length} bài · ${formatDuration(totalDur, long: true)}',
                              style:
                                  TextStyle(color: scheme.onSurfaceVariant),
                            ),
                            const SizedBox(height: 16),
                            Wrap(
                              spacing: 10,
                              runSpacing: 8,
                              children: [
                                FilledButton.icon(
                                  onPressed: tracks.isEmpty
                                      ? null
                                      : () => services.player
                                          .playTracks(tracks, forceShuffle: false),
                                  icon: const Icon(Icons.play_arrow_rounded),
                                  label: const Text('Phát tất cả'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: tracks.isEmpty
                                      ? null
                                      : () => services.player
                                          .playTracks(tracks, forceShuffle: true),
                                  icon: const Icon(Icons.shuffle_rounded),
                                  label: const Text('Ngẫu nhiên'),
                                ),
                                IconButton.outlined(
                                  tooltip: 'Thêm vào hàng đợi',
                                  onPressed: tracks.isEmpty
                                      ? null
                                      : () {
                                          services.player.addToQueue(tracks);
                                          ScaffoldMessenger.of(context)
                                              .showSnackBar(const SnackBar(
                                                  content: Text(
                                                      'Đã thêm album vào hàng đợi')));
                                        },
                                  icon: const Icon(Icons.queue_music_rounded),
                                ),
                                IconButton.outlined(
                                  tooltip: 'Tải album ngoại tuyến',
                                  onPressed: tracks.isEmpty
                                      ? null
                                      : () {
                                          services.offline
                                              .downloadTracks(tracks);
                                          ScaffoldMessenger.of(context)
                                              .showSnackBar(const SnackBar(
                                                  content: Text(
                                                      'Đang tải album về máy...')));
                                        },
                                  icon: const Icon(Icons.download_rounded),
                                ),
                                IconButton.outlined(
                                  tooltip: 'Thêm vào playlist',
                                  onPressed: tracks.isEmpty
                                      ? null
                                      : () => showAddToPlaylistDialog(context,
                                          tracks.map((e) => e.id).toList()),
                                  icon: const Icon(Icons.playlist_add_rounded),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SliverToBoxAdapter(child: Divider()),
              SliverList.builder(
                itemCount: tracks.length,
                itemBuilder: (_, i) => TrackTile(
                  track: tracks[i],
                  showArtwork: false,
                  indexNumber: tracks[i].trackNo ?? (i + 1),
                  onTap: () =>
                      services.player.playTracks(tracks, initialIndex: i),
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 100)),
            ],
          ),
        );
      },
    );
  }
}

class ArtistDetailScreen extends StatelessWidget {
  const ArtistDetailScreen({super.key, required this.artistName});
  final String artistName;

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;

    return ListenableBuilder(
      listenable: services.repo,
      builder: (context, _) {
        final albums = services.repo.albumsOfArtist(artistName);
        final tracks = services.repo.tracksOfArtist(artistName);
        final display = artistName.isEmpty ? 'Không rõ nghệ sĩ' : artistName;

        return Scaffold(
          appBar: AppBar(title: Text(display)),
          body: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Row(
                    children: [
                      ArtworkWidget(
                        coverKey: albums.firstOrNull?.coverKey ??
                            tracks.firstOrNull?.coverKey,
                        size: 92,
                        radius: 46,
                        icon: Icons.person_rounded,
                      ),
                      const SizedBox(width: 18),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(display,
                                style: const TextStyle(
                                    fontSize: 22, fontWeight: FontWeight.w800)),
                            const SizedBox(height: 4),
                            Text(
                              '${albums.length} album · ${tracks.length} bài hát',
                              style: TextStyle(color: scheme.onSurfaceVariant),
                            ),
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 10,
                              children: [
                                FilledButton.icon(
                                  onPressed: tracks.isEmpty
                                      ? null
                                      : () => services.player.playTracks(tracks),
                                  icon: const Icon(Icons.play_arrow_rounded),
                                  label: const Text('Phát tất cả'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: tracks.isEmpty
                                      ? null
                                      : () => services.player.playTracks(tracks,
                                          forceShuffle: true),
                                  icon: const Icon(Icons.shuffle_rounded),
                                  label: const Text('Ngẫu nhiên'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (albums.isNotEmpty) ...[
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(20, 8, 20, 10),
                    child: Text('Album',
                        style: TextStyle(
                            fontSize: 17, fontWeight: FontWeight.w700)),
                  ),
                ),
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: 196,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      itemCount: albums.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 14),
                      itemBuilder: (ctx, i) {
                        final a = albums[i];
                        return SizedBox(
                          width: 140,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => Navigator.push(
                              ctx,
                              MaterialPageRoute(
                                  builder: (_) => AlbumDetailScreen(album: a)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                ArtworkWidget(
                                    coverKey: a.coverKey,
                                    size: 140,
                                    radius: 12),
                                const SizedBox(height: 8),
                                Text(a.displayName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w600)),
                                Text(
                                  a.year != null
                                      ? '${a.year} · ${a.trackCount} bài'
                                      : '${a.trackCount} bài',
                                  style: TextStyle(
                                      fontSize: 12,
                                      color: scheme.onSurfaceVariant),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ],
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(20, 16, 20, 6),
                  child: Text('Bài hát',
                      style:
                          TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                ),
              ),
              SliverList.builder(
                itemCount: tracks.length,
                itemBuilder: (_, i) => TrackTile(
                  track: tracks[i],
                  onTap: () =>
                      services.player.playTracks(tracks, initialIndex: i),
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 100)),
            ],
          ),
        );
      },
    );
  }
}

class GenreDetailScreen extends StatelessWidget {
  const GenreDetailScreen({super.key, required this.genre});
  final String genre;

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final label = genre.isEmpty ? 'Chưa phân loại' : genre;
    return ListenableBuilder(
      listenable: services.repo,
      builder: (context, _) {
        final tracks = services.repo.tracksOfGenre(genre);
        return Scaffold(
          appBar: AppBar(
            title: Text(label),
            actions: [
              if (tracks.isNotEmpty)
                IconButton(
                  tooltip: 'Phát tất cả',
                  icon: const Icon(Icons.play_arrow_rounded),
                  onPressed: () => services.player.playTracks(tracks),
                ),
            ],
          ),
          body: ListView.builder(
            padding: const EdgeInsets.only(bottom: 100),
            itemCount: tracks.length,
            itemBuilder: (_, i) => TrackTile(
              track: tracks[i],
              onTap: () => services.player.playTracks(tracks, initialIndex: i),
            ),
          ),
        );
      },
    );
  }
}

class PlaylistDetailScreen extends StatefulWidget {
  const PlaylistDetailScreen({super.key, required this.playlist});
  final PlaylistInfo playlist;

  @override
  State<PlaylistDetailScreen> createState() => _PlaylistDetailScreenState();
}

class _PlaylistDetailScreenState extends State<PlaylistDetailScreen> {
  late String _name = widget.playlist.name;

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    return ListenableBuilder(
      listenable: services.repo,
      builder: (context, _) {
        final tracks = services.repo.playlistTracks(widget.playlist.id);
        return Scaffold(
          appBar: AppBar(
            title: Text(_name),
            actions: [
              if (tracks.isNotEmpty)
                IconButton(
                  tooltip: 'Phát tất cả',
                  icon: const Icon(Icons.play_arrow_rounded),
                  onPressed: () => services.player.playTracks(tracks),
                ),
              IconButton(
                tooltip: 'Đổi tên playlist',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () async {
                  final ctrl = TextEditingController(text: _name);
                  final newName = await showDialog<String>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('Đổi tên playlist'),
                      content: TextField(controller: ctrl, autofocus: true),
                      actions: [
                        TextButton(
                            onPressed: () => Navigator.pop(ctx),
                            child: const Text('Huỷ')),
                        FilledButton(
                            onPressed: () => Navigator.pop(ctx, ctrl.text),
                            child: const Text('Lưu')),
                      ],
                    ),
                  );
                  if (newName != null && newName.trim().isNotEmpty) {
                    services.repo
                        .renamePlaylist(widget.playlist.id, newName.trim());
                    setState(() => _name = newName.trim());
                  }
                },
              ),
              IconButton(
                tooltip: 'Xoá playlist',
                icon: const Icon(Icons.delete_outline_rounded),
                onPressed: () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('Xoá playlist?'),
                      content: Text('Xoá playlist "$_name"?'),
                      actions: [
                        TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: const Text('Huỷ')),
                        FilledButton(
                            onPressed: () => Navigator.pop(ctx, true),
                            child: const Text('Xoá')),
                      ],
                    ),
                  );
                  if (ok == true && context.mounted) {
                    services.repo.deletePlaylist(widget.playlist.id);
                    Navigator.pop(context);
                  }
                },
              ),
            ],
          ),
          body: tracks.isEmpty
              ? const Center(child: Text('Playlist chưa có bài hát nào'))
              : ReorderableListView.builder(
                  padding: const EdgeInsets.only(bottom: 100),
                  itemCount: tracks.length,
                  onReorderItem: (oldIndex, newIndex) {
                    final list = List<Track>.from(tracks);
                    final item = list.removeAt(oldIndex);
                    list.insert(newIndex, item);
                    services.repo.setPlaylistOrder(
                        widget.playlist.id, list.map((e) => e.id).toList());
                  },
                  itemBuilder: (_, i) {
                    final t = tracks[i];
                    return Container(
                      key: ValueKey('pl_${t.id}_$i'),
                      child: TrackTile(
                        track: t,
                        onTap: () =>
                            services.player.playTracks(tracks, initialIndex: i),
                        trailingExtra: IconButton(
                          tooltip: 'Xoá khỏi playlist',
                          icon: const Icon(Icons.remove_circle_outline_rounded,
                              size: 18),
                          onPressed: () {
                            final ids = tracks.map((e) => e.id).toList()
                              ..removeAt(i);
                            services.repo
                                .setPlaylistOrder(widget.playlist.id, ids);
                          },
                        ),
                      ),
                    );
                  },
                ),
        );
      },
    );
  }
}

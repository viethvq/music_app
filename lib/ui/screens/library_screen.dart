import 'package:flutter/material.dart';

import '../../app.dart';
import '../../data/models.dart';
import '../widgets/artwork_widget.dart';
import '../widgets/track_tile.dart';
import 'detail_screens.dart';

enum LibrarySection {
  albums,
  artists,
  tracks,
  genres,
  folders,
  playlists,
  favorites,
  offline,
}

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key, this.initialSection = LibrarySection.albums});
  final LibrarySection initialSection;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  late LibrarySection _section = widget.initialSection;
  String _albumOrder = 'name';
  TrackSort _trackSort = TrackSort.title;

  @override
  void didUpdateWidget(LibraryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialSection != widget.initialSection) {
      _section = widget.initialSection;
    }
  }

  static const _tabs = <(LibrarySection, String, IconData)>[
    (LibrarySection.albums, 'Album', Icons.album_rounded),
    (LibrarySection.artists, 'Nghệ sĩ', Icons.person_rounded),
    (LibrarySection.tracks, 'Bài hát', Icons.music_note_rounded),
    (LibrarySection.playlists, 'Playlist', Icons.queue_music_rounded),
    (LibrarySection.folders, 'Thư mục', Icons.folder_rounded),
    (LibrarySection.genres, 'Thể loại', Icons.category_rounded),
    (LibrarySection.favorites, 'Yêu thích', Icons.favorite_rounded),
    (LibrarySection.offline, 'Ngoại tuyến', Icons.offline_pin_rounded),
  ];

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([services.repo, services.sources]),
      builder: (context, _) {
        return Column(
          children: [
            SizedBox(
              height: 54,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                itemCount: _tabs.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, i) {
                  final (sec, label, icon) = _tabs[i];
                  return ChoiceChip(
                    avatar: Icon(icon, size: 17),
                    label: Text(label),
                    selected: _section == sec,
                    onSelected: (_) => setState(() => _section = sec),
                  );
                },
              ),
            ),
            const Divider(),
            Expanded(child: _buildBody(context)),
          ],
        );
      },
    );
  }

  Widget _buildBody(BuildContext context) {
    return switch (_section) {
      LibrarySection.albums => _albumsView(context),
      LibrarySection.artists => _artistsView(context),
      LibrarySection.tracks => _tracksView(context),
      LibrarySection.genres => _genresView(context),
      LibrarySection.folders => const _FoldersBrowser(),
      LibrarySection.playlists => _playlistsView(context),
      LibrarySection.favorites =>
        _simpleTrackList(context, AppScope.of(context).repo.favorites(),
            emptyText: 'Chưa có bài hát yêu thích nào'),
      LibrarySection.offline =>
        _simpleTrackList(context, AppScope.of(context).repo.offlineTracks(),
            emptyText: 'Chưa tải bài hát nào về máy'),
    };
  }

  Widget _albumsView(BuildContext context) {
    final repo = AppScope.of(context).repo;
    final albums = repo.albums(order: _albumOrder);
    final scheme = Theme.of(context).colorScheme;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Row(
            children: [
              Text('${albums.length} album',
                  style: TextStyle(color: scheme.onSurfaceVariant)),
              const Spacer(),
              DropdownButton<String>(
                value: _albumOrder,
                underline: const SizedBox.shrink(),
                items: const [
                  DropdownMenuItem(value: 'name', child: Text('Theo tên')),
                  DropdownMenuItem(value: 'recent', child: Text('Mới thêm')),
                  DropdownMenuItem(value: 'year', child: Text('Theo năm')),
                  DropdownMenuItem(
                      value: 'artist', child: Text('Theo nghệ sĩ')),
                  DropdownMenuItem(
                      value: 'plays', child: Text('Nghe nhiều')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _albumOrder = v);
                },
              ),
            ],
          ),
        ),
        Expanded(
          child: albums.isEmpty
              ? const Center(child: Text('Chưa có album nào'))
              : GridView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 110),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 190,
                    childAspectRatio: 0.76,
                    crossAxisSpacing: 14,
                    mainAxisSpacing: 14,
                  ),
                  itemCount: albums.length,
                  itemBuilder: (ctx, i) {
                    final a = albums[i];
                    return InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => Navigator.push(
                        ctx,
                        MaterialPageRoute(
                            builder: (_) => AlbumDetailScreen(album: a)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: LayoutBuilder(
                              builder: (_, c) => ArtworkWidget(
                                coverKey: a.coverKey,
                                size: c.maxWidth,
                                radius: 14,
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(a.displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style:
                                  const TextStyle(fontWeight: FontWeight.w600)),
                          Text(
                            a.displayArtist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 12.5,
                                color: scheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _artistsView(BuildContext context) {
    final artists = AppScope.of(context).repo.artists();
    final scheme = Theme.of(context).colorScheme;
    if (artists.isEmpty) return const Center(child: Text('Chưa có nghệ sĩ nào'));

    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 110),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 180,
        childAspectRatio: 0.78,
        crossAxisSpacing: 14,
        mainAxisSpacing: 14,
      ),
      itemCount: artists.length,
      itemBuilder: (ctx, i) {
        final a = artists[i];
        return InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => Navigator.push(
            ctx,
            MaterialPageRoute(
                builder: (_) => ArtistDetailScreen(artistName: a.name)),
          ),
          child: Column(
            children: [
              Expanded(
                child: LayoutBuilder(
                  builder: (_, c) => ArtworkWidget(
                    coverKey: a.coverKey,
                    size: c.maxWidth,
                    radius: c.maxWidth / 2,
                    icon: Icons.person_rounded,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(a.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600)),
              Text(
                '${a.albumCount} album · ${a.trackCount} bài',
                style:
                    TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _tracksView(BuildContext context) {
    final services = AppScope.of(context);
    final tracks = services.repo.allTracks(sort: _trackSort);
    final scheme = Theme.of(context).colorScheme;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Row(
            children: [
              Text('${tracks.length} bài hát',
                  style: TextStyle(color: scheme.onSurfaceVariant)),
              const SizedBox(width: 12),
              if (tracks.isNotEmpty)
                TextButton.icon(
                  onPressed: () =>
                      services.player.playTracks(tracks, forceShuffle: true),
                  icon: const Icon(Icons.shuffle_rounded, size: 18),
                  label: const Text('Phát ngẫu nhiên'),
                ),
              const Spacer(),
              DropdownButton<TrackSort>(
                value: _trackSort,
                underline: const SizedBox.shrink(),
                items: const [
                  DropdownMenuItem(
                      value: TrackSort.title, child: Text('Tên bài')),
                  DropdownMenuItem(
                      value: TrackSort.artist, child: Text('Nghệ sĩ')),
                  DropdownMenuItem(
                      value: TrackSort.album, child: Text('Album')),
                  DropdownMenuItem(
                      value: TrackSort.recentlyAdded, child: Text('Mới thêm')),
                  DropdownMenuItem(
                      value: TrackSort.mostPlayed, child: Text('Nghe nhiều')),
                  DropdownMenuItem(
                      value: TrackSort.duration, child: Text('Thời lượng')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _trackSort = v);
                },
              ),
            ],
          ),
        ),
        Expanded(
          child: tracks.isEmpty
              ? const Center(child: Text('Chưa có bài hát nào'))
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 110),
                  itemCount: tracks.length,
                  itemBuilder: (_, i) => TrackTile(
                    track: tracks[i],
                    onTap: () =>
                        services.player.playTracks(tracks, initialIndex: i),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _genresView(BuildContext context) {
    final genres = AppScope.of(context).repo.genres();
    if (genres.isEmpty) return const Center(child: Text('Chưa có thể loại nào'));
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 110),
      itemCount: genres.length,
      itemBuilder: (ctx, i) {
        final g = genres[i];
        return ListTile(
          leading: ArtworkWidget(
              coverKey: g.coverKey, size: 46, icon: Icons.category_rounded),
          title: Text(g.name.isEmpty ? 'Chưa phân loại' : g.name),
          subtitle: Text('${g.trackCount} bài hát'),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => Navigator.push(
            ctx,
            MaterialPageRoute(
                builder: (_) => GenreDetailScreen(genre: g.name)),
          ),
        );
      },
    );
  }

  Widget _playlistsView(BuildContext context) {
    final repo = AppScope.of(context).repo;
    final playlists = repo.playlists();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
          child: Row(
            children: [
              Text('${playlists.length} playlist',
                  style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant)),
              const Spacer(),
              FilledButton.tonalIcon(
                icon: const Icon(Icons.add_rounded),
                label: const Text('Tạo playlist'),
                onPressed: () async {
                  final ctrl = TextEditingController();
                  final name = await showDialog<String>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('Playlist mới'),
                      content: TextField(
                        controller: ctrl,
                        autofocus: true,
                        decoration:
                            const InputDecoration(hintText: 'Tên playlist...'),
                      ),
                      actions: [
                        TextButton(
                            onPressed: () => Navigator.pop(ctx),
                            child: const Text('Huỷ')),
                        FilledButton(
                            onPressed: () => Navigator.pop(ctx, ctrl.text),
                            child: const Text('Tạo')),
                      ],
                    ),
                  );
                  if (name != null && name.trim().isNotEmpty) {
                    repo.createPlaylist(name.trim());
                  }
                },
              ),
            ],
          ),
        ),
        Expanded(
          child: playlists.isEmpty
              ? const Center(child: Text('Chưa có playlist nào'))
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 110),
                  itemCount: playlists.length,
                  itemBuilder: (ctx, i) {
                    final pl = playlists[i];
                    return ListTile(
                      leading: ArtworkWidget(
                          coverKey: pl.coverKey,
                          size: 48,
                          icon: Icons.queue_music_rounded),
                      title: Text(pl.name,
                          style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text('${pl.trackCount} bài hát'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => Navigator.push(
                        ctx,
                        MaterialPageRoute(
                            builder: (_) =>
                                PlaylistDetailScreen(playlist: pl)),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _simpleTrackList(BuildContext context, List<Track> tracks,
      {required String emptyText}) {
    final player = AppScope.of(context).player;
    if (tracks.isEmpty) return Center(child: Text(emptyText));
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Row(
            children: [
              Text('${tracks.length} bài hát'),
              const Spacer(),
              FilledButton.tonalIcon(
                onPressed: () => player.playTracks(tracks),
                icon: const Icon(Icons.play_arrow_rounded),
                label: const Text('Phát tất cả'),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.only(bottom: 110),
            itemCount: tracks.length,
            itemBuilder: (_, i) => TrackTile(
              track: tracks[i],
              onTap: () => player.playTracks(tracks, initialIndex: i),
            ),
          ),
        ),
      ],
    );
  }
}

class _FoldersBrowser extends StatefulWidget {
  const _FoldersBrowser();

  @override
  State<_FoldersBrowser> createState() => _FoldersBrowserState();
}

class _FoldersBrowserState extends State<_FoldersBrowser> {
  String? _selectedSourceId;
  String _currentPath = '';

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final configs = services.sources.configs;
    if (configs.isEmpty) {
      return const Center(child: Text('Chưa có nguồn nhạc nào'));
    }

    if (_selectedSourceId == null ||
        !configs.any((c) => c.id == _selectedSourceId)) {
      _selectedSourceId = configs.first.id;
      _currentPath = '';
    }

    final folders = services.repo.subFolders(_selectedSourceId!, _currentPath);
    final tracks =
        services.repo.tracksInFolder(_selectedSourceId!, _currentPath);
    final allUnder =
        services.repo.tracksUnderFolder(_selectedSourceId!, _currentPath);
    final parts = _currentPath.isEmpty ? <String>[] : _currentPath.split('/');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
          child: Row(
            children: [
              DropdownButton<String>(
                value: _selectedSourceId,
                underline: const SizedBox.shrink(),
                items: [
                  for (final c in configs)
                    DropdownMenuItem(value: c.id, child: Text(c.name)),
                ],
                onChanged: (v) {
                  if (v != null) {
                    setState(() {
                      _selectedSourceId = v;
                      _currentPath = '';
                    });
                  }
                },
              ),
              const Spacer(),
              if (allUnder.isNotEmpty)
                FilledButton.tonalIcon(
                  onPressed: () => services.player.playTracks(allUnder),
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: const Text('Phát thư mục'),
                ),
            ],
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              ActionChip(
                label: const Text('Gốc'),
                onPressed: () => setState(() => _currentPath = ''),
              ),
              for (var i = 0; i < parts.length; i++) ...[
                const Icon(Icons.chevron_right_rounded, size: 18),
                ActionChip(
                  label: Text(parts[i]),
                  onPressed: () => setState(
                      () => _currentPath = parts.sublist(0, i + 1).join('/')),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 6),
        Expanded(
          child: (folders.isEmpty && tracks.isEmpty)
              ? const Center(child: Text('Thư mục trống'))
              : ListView(
                  padding: const EdgeInsets.only(bottom: 110),
                  children: [
                    for (final f in folders)
                      ListTile(
                        leading: const Icon(Icons.folder_rounded,
                            color: Colors.amber),
                        title: Text(f.name),
                        subtitle: Text('${f.trackCount} bài hát'),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => setState(() => _currentPath = f.path),
                      ),
                    for (var i = 0; i < tracks.length; i++)
                      TrackTile(
                        track: tracks[i],
                        onTap: () => services.player
                            .playTracks(tracks, initialIndex: i),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/utils.dart';
import '../../data/models.dart';
import '../widgets/artwork_widget.dart';
import '../widgets/track_tile.dart';
import 'detail_screens.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final TextEditingController _ctrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final norm = normalizeSearch(_query.trim());

    final tracks = _query.trim().isEmpty
        ? const <Track>[]
        : services.repo.searchTracks(_query);
    final albums = norm.isEmpty
        ? const <Album>[]
        : services.repo
            .albums()
            .where((a) =>
                normalizeSearch('${a.name} ${a.artist}').contains(norm))
            .take(12)
            .toList();
    final artists = norm.isEmpty
        ? const <Artist>[]
        : services.repo
            .artists()
            .where((a) => normalizeSearch(a.name).contains(norm))
            .take(12)
            .toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
          child: TextField(
            controller: _ctrl,
            onChanged: (v) => setState(() => _query = v),
            decoration: InputDecoration(
              hintText: 'Tìm bài hát, nghệ sĩ, album (có thể gõ không dấu)...',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: _query.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.clear_rounded),
                      onPressed: () {
                        _ctrl.clear();
                        setState(() => _query = '');
                      },
                    ),
            ),
          ),
        ),
        Expanded(
          child: _query.trim().isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.search_rounded,
                          size: 56,
                          color: scheme.onSurfaceVariant.withValues(alpha: 0.5)),
                      const SizedBox(height: 10),
                      Text(
                        'Nhập từ khoá để tìm trong toàn bộ thư viện NAS & Drive',
                        style: TextStyle(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                )
              : (tracks.isEmpty && albums.isEmpty && artists.isEmpty)
                  ? const Center(child: Text('Không tìm thấy kết quả phù hợp'))
                  : ListView(
                      padding: const EdgeInsets.only(bottom: 110),
                      children: [
                        if (artists.isNotEmpty) ...[
                          const Padding(
                            padding: EdgeInsets.fromLTRB(18, 8, 18, 8),
                            child: Text('Nghệ sĩ',
                                style: TextStyle(
                                    fontSize: 16, fontWeight: FontWeight.w700)),
                          ),
                          SizedBox(
                            height: 120,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 16),
                              itemCount: artists.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(width: 12),
                              itemBuilder: (ctx, i) {
                                final a = artists[i];
                                return SizedBox(
                                  width: 88,
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(12),
                                    onTap: () => Navigator.push(
                                      ctx,
                                      MaterialPageRoute(
                                          builder: (_) => ArtistDetailScreen(
                                              artistName: a.name)),
                                    ),
                                    child: Column(
                                      children: [
                                        ArtworkWidget(
                                          coverKey: a.coverKey,
                                          size: 76,
                                          radius: 38,
                                          icon: Icons.person_rounded,
                                        ),
                                        const SizedBox(height: 6),
                                        Text(a.displayName,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            textAlign: TextAlign.center,
                                            style: const TextStyle(
                                                fontSize: 12.5)),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                        if (albums.isNotEmpty) ...[
                          const Padding(
                            padding: EdgeInsets.fromLTRB(18, 12, 18, 8),
                            child: Text('Album',
                                style: TextStyle(
                                    fontSize: 16, fontWeight: FontWeight.w700)),
                          ),
                          SizedBox(
                            height: 176,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 16),
                              itemCount: albums.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(width: 12),
                              itemBuilder: (ctx, i) {
                                final a = albums[i];
                                return SizedBox(
                                  width: 124,
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(12),
                                    onTap: () => Navigator.push(
                                      ctx,
                                      MaterialPageRoute(
                                          builder: (_) =>
                                              AlbumDetailScreen(album: a)),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        ArtworkWidget(
                                            coverKey: a.coverKey,
                                            size: 124,
                                            radius: 12),
                                        const SizedBox(height: 6),
                                        Text(a.displayName,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                                fontWeight: FontWeight.w600,
                                                fontSize: 13)),
                                        Text(a.displayArtist,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                                fontSize: 11.5,
                                                color:
                                                    scheme.onSurfaceVariant)),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                        if (tracks.isNotEmpty) ...[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(18, 12, 18, 4),
                            child: Text('Bài hát (${tracks.length})',
                                style: const TextStyle(
                                    fontSize: 16, fontWeight: FontWeight.w700)),
                          ),
                          for (var i = 0; i < tracks.length; i++)
                            TrackTile(
                              track: tracks[i],
                              onTap: () => services.player
                                  .playTracks(tracks, initialIndex: i),
                            ),
                        ],
                      ],
                    ),
        ),
      ],
    );
  }
}

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../data/models.dart';
import '../widgets/artwork_widget.dart';
import '../widgets/track_tile.dart';
import 'detail_screens.dart';
import 'gdrive_source_dialog.dart';
import 'smb_source_dialog.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, this.onNavigateSources});
  final VoidCallback? onNavigateSources;

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;

    return ListenableBuilder(
      listenable:
          Listenable.merge([services.repo, services.sources, services.scanner]),
      builder: (context, _) {
        final hasSources = services.sources.configs.isNotEmpty;
        final totalTracks = services.repo.trackCount;

        if (!hasSources && totalTracks == 0) {
          return _EmptyOnboarding();
        }

        final recentAlbums = services.repo.recentAlbums(limit: 14);
        final recentTracks = services.repo.recentlyPlayed(limit: 12);
        final mostPlayed = services.repo.mostPlayed(limit: 12);

        return CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Trang chủ',
                                style: TextStyle(
                                    fontSize: 28, fontWeight: FontWeight.w800),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${services.sources.configs.length} nguồn · $totalTracks bài hát',
                                style:
                                    TextStyle(color: scheme.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                        if (services.scanner.isScanning)
                          FilledButton.tonalIcon(
                            onPressed: services.scanner.cancel,
                            icon: const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                            label: const Text('Đang quét...'),
                          )
                        else
                          FilledButton.tonalIcon(
                            onPressed: hasSources
                                ? () => services.scanner.scanAll()
                                : onNavigateSources,
                            icon: const Icon(Icons.sync_rounded),
                            label: const Text('Quét thư viện'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        _QuickPill(
                          icon: Icons.shuffle_rounded,
                          label: 'Phát ngẫu nhiên',
                          onTap: () {
                            final r = services.repo.randomTracks(limit: 100);
                            if (r.isNotEmpty) {
                              services.player.playTracks(r, forceShuffle: true);
                            }
                          },
                        ),
                        _QuickPill(
                          icon: Icons.favorite_rounded,
                          label: 'Yêu thích',
                          onTap: () {
                            final f = services.repo.favorites();
                            if (f.isNotEmpty) {
                              services.player.playTracks(f);
                            } else {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                    content:
                                        Text('Chưa có bài hát yêu thích nào')),
                              );
                            }
                          },
                        ),
                        _QuickPill(
                          icon: Icons.offline_pin_rounded,
                          label: 'Ngoại tuyến',
                          onTap: () {
                            final o = services.repo.offlineTracks();
                            if (o.isNotEmpty) {
                              services.player.playTracks(o);
                            } else {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                    content:
                                        Text('Chưa có bài hát ngoại tuyến')),
                              );
                            }
                          },
                        ),
                        _QuickPill(
                          icon: Icons.add_link_rounded,
                          label: 'Quản lý nguồn',
                          onTap: onNavigateSources ?? () {},
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

            if (totalTracks == 0)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.library_music_outlined,
                            size: 56, color: scheme.primary),
                        const SizedBox(height: 12),
                        const Text('Chưa có bài hát nào trong thư viện',
                            style: TextStyle(
                                fontSize: 17, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 6),
                        Text(
                          'Hãy bấm "Quét thư viện" để nạp nhạc từ NAS / Google Drive.',
                          style: TextStyle(color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

            if (recentAlbums.isNotEmpty) ...[
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(20, 18, 20, 10),
                  child: Text('Album mới thêm',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                ),
              ),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 210,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    itemCount: recentAlbums.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 14),
                    itemBuilder: (ctx, i) => _AlbumCard(album: recentAlbums[i]),
                  ),
                ),
              ),
            ],

            if (recentTracks.isNotEmpty) ...[
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(20, 18, 20, 6),
                  child: Text('Nghe gần đây',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                ),
              ),
              SliverList.builder(
                itemCount: recentTracks.length,
                itemBuilder: (_, i) => TrackTile(
                  track: recentTracks[i],
                  onTap: () =>
                      services.player.playTracks(recentTracks, initialIndex: i),
                ),
              ),
            ],

            if (mostPlayed.isNotEmpty) ...[
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(20, 18, 20, 6),
                  child: Text('Nghe nhiều nhất',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                ),
              ),
              SliverList.builder(
                itemCount: mostPlayed.length,
                itemBuilder: (_, i) => TrackTile(
                  track: mostPlayed[i],
                  onTap: () =>
                      services.player.playTracks(mostPlayed, initialIndex: i),
                ),
              ),
            ],

            const SliverToBoxAdapter(child: SizedBox(height: 110)),
          ],
        );
      },
    );
  }
}

class _QuickPill extends StatelessWidget {
  const _QuickPill({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ActionChip(
      avatar: Icon(icon, size: 18, color: scheme.primary),
      label: Text(label),
      onPressed: onTap,
    );
  }
}

class _AlbumCard extends StatelessWidget {
  const _AlbumCard({required this.album});
  final Album album;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: 148,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => AlbumDetailScreen(album: album)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ArtworkWidget(coverKey: album.coverKey, size: 148, radius: 14),
            const SizedBox(height: 8),
            Text(
              album.displayName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            Text(
              album.displayArtist,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyOnboarding extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final services = AppScope.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 68,
                    height: 68,
                    decoration: BoxDecoration(
                      color: scheme.primary.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Icon(Icons.headphones_rounded,
                        size: 36, color: scheme.primary),
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'Chào mừng đến với ViệtHVQ Music',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Kết nối trực tiếp tới NAS (SMB2/3 qua IP hoặc domain như abc.name.vn) hoặc Google Drive (Link thư mục / API Key) để nghe nhạc không cần tải trước.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        color: scheme.onSurfaceVariant, height: 1.45),
                  ),
                  const SizedBox(height: 24),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    alignment: WrapAlignment.center,
                    children: [
                      FilledButton.icon(
                        icon: const Icon(Icons.dns_rounded),
                        label: const Text('Kết nối NAS (SMB2/3)'),
                        onPressed: () async {
                          final added = await showDialog<SourceConfig>(
                            context: context,
                            builder: (_) => const SmbSourceDialog(),
                          );
                          if (added != null) {
                            services.scanner.scanSource(added);
                          }
                        },
                      ),
                      FilledButton.tonalIcon(
                        icon: const Icon(Icons.add_to_drive_rounded),
                        label: const Text('Kết nối Google Drive'),
                        onPressed: () async {
                          final added = await showDialog<SourceConfig>(
                            context: context,
                            builder: (_) => const GDriveSourceDialog(),
                          );
                          if (added != null) {
                            services.scanner.scanSource(added);
                          }
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app.dart';
import '../../core/utils.dart';
import '../../player/player_controller.dart';
import '../player/equalizer_sheet.dart';
import '../player/lyrics_view.dart';
import '../player/now_playing_screen.dart';
import '../screens/home_screen.dart';
import '../screens/library_screen.dart';
import '../screens/search_screen.dart';
import '../screens/settings_screen.dart';
import '../screens/sources_screen.dart';
import '../widgets/artwork_widget.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  final ValueNotifier<(int tab, LibrarySection section)> _tabState =
      ValueNotifier((0, LibrarySection.albums));
  bool _showRightPanel = false;
  int _rightTab = 0; // 0 = Hàng đợi, 1 = Lời bài hát
  double? _seekDrag;

  final _contentNavKey = GlobalKey<NavigatorState>();
  bool _canPopNested = false;

  @override
  void dispose() {
    _tabState.dispose();
    super.dispose();
  }

  void _selectTab(int tab, [LibrarySection? libSection]) {
    _contentNavKey.currentState?.popUntil((r) => r.isFirst);
    _tabState.value = (tab, libSection ?? _tabState.value.$2);
    setState(() {});
  }

  void _openNowPlaying() {
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute(builder: (_) => const NowPlayingScreen()),
    );
  }

  Widget _buildTabPage(int tab, LibrarySection libSection) {
    return switch (tab) {
      0 => HomeScreen(onNavigateSources: () => _selectTab(3)),
      1 => LibraryScreen(initialSection: libSection),
      2 => const SearchScreen(),
      3 => const SourcesScreen(),
      _ => const SettingsScreen(),
    };
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final primary = FocusManager.instance.primaryFocus;
    final ctx = primary?.context;
    final inText = ctx != null &&
        (ctx.widget is EditableText ||
            ctx.findAncestorStateOfType<EditableTextState>() != null);
    if (inText) return KeyEventResult.ignored;

    final player = AppScope.of(context).player;
    final ctrl = HardwareKeyboard.instance.isControlPressed;
    if (event.logicalKey == LogicalKeyboardKey.space && player.hasTrack) {
      player.togglePlayPause();
      return KeyEventResult.handled;
    }
    if (ctrl && event.logicalKey == LogicalKeyboardKey.arrowRight) {
      player.next();
      return KeyEventResult.handled;
    }
    if (ctrl && event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      player.previous();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 840;
    final services = AppScope.of(context);

    final contentNavigator = Navigator(
      key: _contentNavKey,
      observers: [
        _NestedNavObserver(() {
          final canPop = _contentNavKey.currentState?.canPop() ?? false;
          if (canPop != _canPopNested && mounted) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) setState(() => _canPopNested = canPop);
            });
          }
        }),
      ],
      onGenerateRoute: (_) => MaterialPageRoute(
        builder: (_) => ValueListenableBuilder<(int, LibrarySection)>(
          valueListenable: _tabState,
          builder: (_, v, _) => _buildTabPage(v.$1, v.$2),
        ),
      ),
    );

    return PopScope(
      canPop: !_canPopNested,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _contentNavKey.currentState?.maybePop();
        }
      },
      child: Focus(
        autofocus: true,
        onKeyEvent: _handleKey,
        child: wide
            ? _buildDesktop(context, services, contentNavigator)
            : _buildMobile(context, services, contentNavigator),
      ),
    );
  }

  Widget _buildDesktop(
      BuildContext context, AppServices services, Widget content) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: Column(
        children: [
          Expanded(
            child: Row(
              children: [
                _DesktopSidebar(
                  tab: _tabState.value.$1,
                  librarySection: _tabState.value.$2,
                  onSelect: _selectTab,
                ),
                const VerticalDivider(width: 1),
                Expanded(child: content),
                if (_showRightPanel) ...[
                  const VerticalDivider(width: 1),
                  SizedBox(
                    width: 330,
                    child: _RightPanel(
                      tab: _rightTab,
                      onTabChanged: (t) => setState(() => _rightTab = t),
                      onClose: () => setState(() => _showRightPanel = false),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const Divider(height: 1),
          _DesktopPlayerBar(
            scheme: scheme,
            rightPanelOpen: _showRightPanel,
            rightTab: _rightTab,
            seekDrag: _seekDrag,
            onSeekDrag: (v) => setState(() => _seekDrag = v),
            onOpenNowPlaying: _openNowPlaying,
            onTogglePanel: (tab) {
              setState(() {
                if (_showRightPanel && _rightTab == tab) {
                  _showRightPanel = false;
                } else {
                  _showRightPanel = true;
                  _rightTab = tab;
                }
              });
            },
          ),
        ],
      ),
    );
  }

  Widget _buildMobile(
      BuildContext context, AppServices services, Widget content) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: content,
      ),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _MobileMiniPlayer(onTap: _openNowPlaying),
          NavigationBar(
            selectedIndex: _tabState.value.$1,
            onDestinationSelected: _selectTab,
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.home_outlined),
                selectedIcon: Icon(Icons.home_rounded),
                label: 'Trang chủ',
              ),
              NavigationDestination(
                icon: Icon(Icons.library_music_outlined),
                selectedIcon: Icon(Icons.library_music_rounded),
                label: 'Thư viện',
              ),
              NavigationDestination(
                icon: Icon(Icons.search_rounded),
                label: 'Tìm kiếm',
              ),
              NavigationDestination(
                icon: Icon(Icons.dns_outlined),
                selectedIcon: Icon(Icons.dns_rounded),
                label: 'Nguồn',
              ),
              NavigationDestination(
                icon: Icon(Icons.settings_outlined),
                selectedIcon: Icon(Icons.settings_rounded),
                label: 'Cài đặt',
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _NestedNavObserver extends NavigatorObserver {
  _NestedNavObserver(this.onChanged);
  final VoidCallback onChanged;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      onChanged();
  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      onChanged();
  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      onChanged();
  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      onChanged();
}

class _DesktopSidebar extends StatelessWidget {
  const _DesktopSidebar({
    required this.tab,
    required this.librarySection,
    required this.onSelect,
  });

  final int tab;
  final LibrarySection librarySection;
  final void Function(int tab, [LibrarySection? sec]) onSelect;

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;

    return Container(
      width: 226,
      color: Theme.of(context).colorScheme.surfaceContainerLowest,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [scheme.primary, scheme.tertiary],
                    ),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.graphic_eq_rounded,
                      color: Colors.white, size: 20),
                ),
                const SizedBox(width: 10),
                const Text(
                  'ViệtHVQ Music',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _NavItem(
            icon: Icons.home_rounded,
            label: 'Trang chủ',
            selected: tab == 0,
            onTap: () => onSelect(0),
          ),
          _NavItem(
            icon: Icons.search_rounded,
            label: 'Tìm kiếm',
            selected: tab == 2,
            onTap: () => onSelect(2),
          ),
          _NavItem(
            icon: Icons.dns_rounded,
            label: 'Nguồn NAS / Drive',
            selected: tab == 3,
            onTap: () => onSelect(3),
          ),
          _NavItem(
            icon: Icons.settings_rounded,
            label: 'Cài đặt',
            selected: tab == 4,
            onTap: () => onSelect(4),
          ),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Text(
              'THƯ VIỆN',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.0,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: ListView(
              children: [
                _NavItem(
                  icon: Icons.album_rounded,
                  label: 'Album',
                  selected: tab == 1 && librarySection == LibrarySection.albums,
                  onTap: () => onSelect(1, LibrarySection.albums),
                ),
                _NavItem(
                  icon: Icons.person_rounded,
                  label: 'Nghệ sĩ',
                  selected:
                      tab == 1 && librarySection == LibrarySection.artists,
                  onTap: () => onSelect(1, LibrarySection.artists),
                ),
                _NavItem(
                  icon: Icons.music_note_rounded,
                  label: 'Bài hát',
                  selected: tab == 1 && librarySection == LibrarySection.tracks,
                  onTap: () => onSelect(1, LibrarySection.tracks),
                ),
                _NavItem(
                  icon: Icons.queue_music_rounded,
                  label: 'Playlist',
                  selected:
                      tab == 1 && librarySection == LibrarySection.playlists,
                  onTap: () => onSelect(1, LibrarySection.playlists),
                ),
                _NavItem(
                  icon: Icons.folder_rounded,
                  label: 'Thư mục',
                  selected:
                      tab == 1 && librarySection == LibrarySection.folders,
                  onTap: () => onSelect(1, LibrarySection.folders),
                ),
                _NavItem(
                  icon: Icons.favorite_rounded,
                  label: 'Yêu thích',
                  selected:
                      tab == 1 && librarySection == LibrarySection.favorites,
                  onTap: () => onSelect(1, LibrarySection.favorites),
                ),
                _NavItem(
                  icon: Icons.offline_pin_rounded,
                  label: 'Ngoại tuyến',
                  selected:
                      tab == 1 && librarySection == LibrarySection.offline,
                  onTap: () => onSelect(1, LibrarySection.offline),
                ),
              ],
            ),
          ),
          ListenableBuilder(
            listenable: services.scanner,
            builder: (_, _) {
              final prog = services.scanner.progress;
              if (!prog.isRunning) return const SizedBox.shrink();
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        prog.status,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 11.5, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 6),
                      LinearProgressIndicator(value: prog.fraction),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: ListTile(
        dense: true,
        selected: selected,
        selectedTileColor: scheme.primary.withValues(alpha: 0.14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        leading: Icon(icon,
            size: 20, color: selected ? scheme.primary : scheme.onSurfaceVariant),
        title: Text(
          label,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? scheme.primary : null,
          ),
        ),
        onTap: onTap,
      ),
    );
  }
}

class _RightPanel extends StatelessWidget {
  const _RightPanel({
    required this.tab,
    required this.onTabChanged,
    required this.onClose,
  });
  final int tab;
  final ValueChanged<int> onTabChanged;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final player = AppScope.of(context).player;
    final scheme = Theme.of(context).colorScheme;

    return Container(
      color: scheme.surfaceContainerLowest,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: SegmentedButton<int>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: 0, label: Text('Hàng đợi')),
                      ButtonSegment(value: 1, label: Text('Lời bài hát')),
                    ],
                    selected: {tab},
                    onSelectionChanged: (s) => onTabChanged(s.first),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded, size: 18),
                  onPressed: onClose,
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: tab == 1
                ? const LyricsView(compact: true)
                : ListenableBuilder(
                    listenable: player,
                    builder: (_, _) {
                      if (player.queue.isEmpty) {
                        return Center(
                          child: Text('Hàng đợi trống',
                              style: TextStyle(color: scheme.onSurfaceVariant)),
                        );
                      }
                      return ReorderableListView.builder(
                        itemCount: player.queue.length,
                        onReorderItem: player.reorderQueue,
                        itemBuilder: (_, i) {
                          final t = player.queue[i];
                          final cur = i == player.currentIndex;
                          return ListTile(
                            key: ValueKey('rp_${t.id}_$i'),
                            dense: true,
                            selected: cur,
                            leading:
                                ArtworkWidget(coverKey: t.coverKey, size: 38),
                            title: Text(t.title,
                                maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text(t.displayArtist,
                                maxLines: 1, overflow: TextOverflow.ellipsis),
                            trailing: IconButton(
                              icon: const Icon(Icons.close_rounded, size: 16),
                              onPressed: () => player.removeFromQueue(i),
                            ),
                            onTap: () => player.jumpTo(i),
                          );
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _DesktopPlayerBar extends StatelessWidget {
  const _DesktopPlayerBar({
    required this.scheme,
    required this.rightPanelOpen,
    required this.rightTab,
    required this.seekDrag,
    required this.onSeekDrag,
    required this.onOpenNowPlaying,
    required this.onTogglePanel,
  });

  final ColorScheme scheme;
  final bool rightPanelOpen;
  final int rightTab;
  final double? seekDrag;
  final ValueChanged<double?> onSeekDrag;
  final VoidCallback onOpenNowPlaying;
  final ValueChanged<int> onTogglePanel;

  @override
  Widget build(BuildContext context) {
    final player = AppScope.of(context).player;
    return ListenableBuilder(
      listenable: player,
      builder: (context, _) {
        final track = player.currentTrack;
        final dur = player.duration;
        final maxMs =
            dur.inMilliseconds > 0 ? dur.inMilliseconds.toDouble() : 1.0;
        final posMs = (seekDrag ?? player.position.inMilliseconds.toDouble())
            .clamp(0.0, maxMs);

        return Container(
          height: 88,
          color: Theme.of(context).colorScheme.surface,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              // Track info
              Expanded(
                flex: 3,
                child: track == null
                    ? Text('Chọn một bài hát để phát',
                        style: TextStyle(color: scheme.onSurfaceVariant))
                    : InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: onOpenNowPlaying,
                        child: Row(
                          children: [
                            ArtworkWidget(
                                coverKey: track.coverKey, size: 54, radius: 10),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    track.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${track.displayArtist}${track.codec.isNotEmpty ? ' · ${track.codec.toUpperCase()}' : ''}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        fontSize: 12.5,
                                        color: scheme.onSurfaceVariant),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              icon: Icon(
                                track.favorite
                                    ? Icons.favorite_rounded
                                    : Icons.favorite_border_rounded,
                                size: 20,
                                color: track.favorite ? scheme.error : null,
                              ),
                              onPressed: player.toggleFavoriteCurrent,
                            ),
                          ],
                        ),
                      ),
              ),

              // Controls + Seek
              Expanded(
                flex: 4,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        IconButton(
                          icon: Icon(Icons.shuffle_rounded,
                              size: 19,
                              color: player.shuffle
                                  ? scheme.primary
                                  : scheme.onSurfaceVariant),
                          onPressed: player.toggleShuffle,
                        ),
                        IconButton(
                          icon: const Icon(Icons.skip_previous_rounded),
                          onPressed: track == null ? null : player.previous,
                        ),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            shape: const CircleBorder(),
                            minimumSize: const Size(42, 42),
                            padding: EdgeInsets.zero,
                          ),
                          onPressed:
                              track == null ? null : player.togglePlayPause,
                          child: player.isBuffering
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : Icon(player.isPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded),
                        ),
                        IconButton(
                          icon: const Icon(Icons.skip_next_rounded),
                          onPressed: track == null ? null : () => player.next(),
                        ),
                        IconButton(
                          icon: Icon(
                            player.repeat == PlayRepeatMode.one
                                ? Icons.repeat_one_rounded
                                : Icons.repeat_rounded,
                            size: 19,
                            color: player.repeat != PlayRepeatMode.off
                                ? scheme.primary
                                : scheme.onSurfaceVariant,
                          ),
                          onPressed: player.cycleRepeat,
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        Text(
                          formatDuration(Duration(milliseconds: posMs.round())),
                          style: TextStyle(
                              fontSize: 11, color: scheme.onSurfaceVariant),
                        ),
                        Expanded(
                          child: Slider(
                            value: posMs,
                            min: 0,
                            max: maxMs,
                            onChanged: track == null ? null : onSeekDrag,
                            onChangeEnd: track == null
                                ? null
                                : (v) {
                                    onSeekDrag(null);
                                    player
                                        .seek(Duration(milliseconds: v.round()));
                                  },
                          ),
                        ),
                        Text(
                          formatDuration(dur),
                          style: TextStyle(
                              fontSize: 11, color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              // Right utilities + Volume
              Expanded(
                flex: 3,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    IconButton(
                      tooltip: 'Equalizer (EQ)',
                      icon: const Icon(Icons.graphic_eq_rounded, size: 20),
                      onPressed: () => showEqualizerSheet(context),
                    ),
                    IconButton(
                      tooltip: 'Lời bài hát',
                      icon: Icon(
                        Icons.lyrics_rounded,
                        size: 20,
                        color: (rightPanelOpen && rightTab == 1)
                            ? scheme.primary
                            : null,
                      ),
                      onPressed: () => onTogglePanel(1),
                    ),
                    IconButton(
                      tooltip: 'Hàng đợi',
                      icon: Icon(
                        Icons.queue_music_rounded,
                        size: 20,
                        color: (rightPanelOpen && rightTab == 0)
                            ? scheme.primary
                            : null,
                      ),
                      onPressed: () => onTogglePanel(0),
                    ),
                    IconButton(
                      icon: Icon(
                        player.isMuted || player.volume == 0
                            ? Icons.volume_off_rounded
                            : Icons.volume_up_rounded,
                        size: 20,
                      ),
                      onPressed: player.toggleMute,
                    ),
                    SizedBox(
                      width: 100,
                      child: Slider(
                        value: player.isMuted ? 0 : player.volume,
                        onChanged: player.setVolume,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _MobileMiniPlayer extends StatelessWidget {
  const _MobileMiniPlayer({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final player = AppScope.of(context).player;
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: player,
      builder: (context, _) {
        final track = player.currentTrack;
        if (track == null) return const SizedBox.shrink();
        final durMs = player.duration.inMilliseconds;
        final frac = durMs > 0
            ? (player.position.inMilliseconds / durMs).clamp(0.0, 1.0)
            : 0.0;

        return Material(
          color: scheme.surfaceContainer,
          child: InkWell(
            onTap: onTap,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                LinearProgressIndicator(value: frac, minHeight: 2),
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Row(
                    children: [
                      ArtworkWidget(
                          coverKey: track.coverKey, size: 44, radius: 8),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(track.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700)),
                            Text(track.displayArtist,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 12,
                                    color: scheme.onSurfaceVariant)),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: Icon(player.isPlaying
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded),
                        onPressed: player.togglePlayPause,
                      ),
                      IconButton(
                        icon: const Icon(Icons.skip_next_rounded),
                        onPressed: () => player.next(),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

import 'package:flutter/material.dart';

import '../../app.dart';

Future<void> showAddToPlaylistDialog(
    BuildContext context, List<int> trackIds) async {
  if (trackIds.isEmpty) return;
  final repo = AppScope.of(context).repo;

  await showDialog<void>(
    context: context,
    builder: (ctx) {
      return StatefulBuilder(
        builder: (ctx, setState) {
          final playlists = repo.playlists();
          return AlertDialog(
            title: Text('Thêm ${trackIds.length} bài vào playlist'),
            content: SizedBox(
              width: 360,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ListTile(
                    leading: const Icon(Icons.add_circle_outline_rounded),
                    title: const Text('Tạo playlist mới'),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                    onTap: () async {
                      final name = await _askPlaylistName(ctx);
                      if (name != null && name.trim().isNotEmpty) {
                        final id = repo.createPlaylist(name.trim());
                        repo.addToPlaylist(id, trackIds);
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                                content: Text(
                                    'Đã thêm vào playlist "${name.trim()}"')),
                          );
                        }
                      }
                    },
                  ),
                  if (playlists.isNotEmpty) const Divider(),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 280),
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: playlists.length,
                      itemBuilder: (_, i) {
                        final pl = playlists[i];
                        return ListTile(
                          leading: const Icon(Icons.queue_music_rounded),
                          title: Text(pl.name),
                          subtitle: Text('${pl.trackCount} bài hát'),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10)),
                          onTap: () {
                            repo.addToPlaylist(pl.id, trackIds);
                            Navigator.pop(ctx);
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                  content:
                                      Text('Đã thêm vào "${pl.name}"')),
                            );
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Đóng'),
              ),
            ],
          );
        },
      );
    },
  );
}

Future<String?> _askPlaylistName(BuildContext context) async {
  final ctrl = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Playlist mới'),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        decoration: const InputDecoration(hintText: 'Nhập tên playlist...'),
        onSubmitted: (v) => Navigator.pop(ctx, v),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx), child: const Text('Huỷ')),
        FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: const Text('Tạo')),
      ],
    ),
  );
}

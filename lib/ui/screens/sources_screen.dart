import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/app_log.dart';
import '../../data/models.dart';
import 'gdrive_source_dialog.dart';
import 'smb_source_dialog.dart';

class SourcesScreen extends StatelessWidget {
  const SourcesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;

    return ListenableBuilder(
      listenable: Listenable.merge([services.sources, services.scanner]),
      builder: (context, _) {
        final configs = services.sources.configs;
        final prog = services.scanner.progress;

        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 110),
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 12,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Nguồn nhạc',
                        style: TextStyle(
                            fontSize: 26, fontWeight: FontWeight.w800)),
                    Text(
                      'Kết nối NAS (SMB2/3 qua IP hoặc domain) và Google Drive (Link thư mục / API Key)',
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      icon: const Icon(Icons.dns_rounded),
                      label: const Text('Thêm NAS (SMB2/3)'),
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
                      label: const Text('Thêm Google Drive'),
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
                    OutlinedButton.icon(
                      icon: const Icon(Icons.article_outlined, size: 18),
                      label: const Text('Xem log'),
                      onPressed: () => _showLogDialog(context),
                    ),
                  ],
                ),
              ],
            ),

            if (prog.isRunning || prog.status.isNotEmpty) ...[
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            prog.error != null
                                ? Icons.error_outline_rounded
                                : Icons.sync_rounded,
                            color: prog.error != null
                                ? scheme.error
                                : scheme.primary,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              '${prog.sourceName}: ${prog.status}',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w600),
                            ),
                          ),
                          if (prog.isRunning)
                            TextButton(
                              onPressed: services.scanner.cancel,
                              child: const Text('Huỷ'),
                            ),
                        ],
                      ),
                      if (prog.isRunning) ...[
                        const SizedBox(height: 10),
                        LinearProgressIndicator(value: prog.fraction),
                      ],
                      if (prog.currentFile.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          prog.currentFile,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 12, color: scheme.onSurfaceVariant),
                        ),
                      ],
                      if (prog.error != null) ...[
                        const SizedBox(height: 6),
                        Text(prog.error!,
                            style:
                                TextStyle(fontSize: 12.5, color: scheme.error)),
                      ],
                    ],
                  ),
                ),
              ),
            ],

            const SizedBox(height: 16),
            if (configs.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Center(
                    child: Text(
                      'Chưa có nguồn nào. Hãy nhấn "Thêm NAS (SMB2/3)" hoặc "Thêm Google Drive".',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                  ),
                ),
              )
            else
              for (final c in configs) ...[
                _SourceCard(config: c),
                const SizedBox(height: 12),
              ],
          ],
        );
      },
    );
  }
  Future<void> _showLogDialog(BuildContext context) async {
    final text = await AppLog.readAll();
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Log kết nối & quét'),
        content: SizedBox(
          width: 620,
          height: 380,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (AppLog.path.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: SelectableText(
                    AppLog.path,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              Expanded(
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Theme.of(ctx).colorScheme.surfaceContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: SingleChildScrollView(
                    reverse: true,
                    child: SelectableText(
                      text,
                      style: const TextStyle(
                          fontFamily: 'monospace', fontSize: 11.5),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await AppLog.clear();
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Xoá log'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Đóng'),
          ),
        ],
      ),
    );
  }
}

class _SourceCard extends StatelessWidget {
  const _SourceCard({required this.config});
  final SourceConfig config;

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final online = services.sources.isOnline(config.id);
    final err = services.sources.errorOf(config.id);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: scheme.primary.withValues(alpha: 0.14),
                  child: Icon(
                    config.isSmb
                        ? Icons.dns_rounded
                        : Icons.add_to_drive_rounded,
                    color: scheme.primary,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              config.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.w700),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: online
                                  ? Colors.greenAccent
                                  : (err != null
                                      ? scheme.error
                                      : scheme.outline),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        config.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 13, color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (err != null) ...[
              const SizedBox(height: 8),
              Text(err, style: TextStyle(fontSize: 12, color: scheme.error)),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.sync_rounded, size: 18),
                  label: const Text('Quét lại'),
                  onPressed: services.scanner.isScanning
                      ? null
                      : () async {
                          if (config.isBuiltInPublicDrive) {
                            await services.catalog
                                .syncFromUrl([config], force: true);
                          }
                          await services.scanner.scanSource(config);
                        },
                ),
                if (!config.isBuiltInPublicDrive) ...[
                  OutlinedButton.icon(
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    label: const Text('Chỉnh sửa'),
                    onPressed: () async {
                      final updated = await showDialog<SourceConfig>(
                        context: context,
                        builder: (_) => config.isSmb
                            ? SmbSourceDialog(existing: config)
                            : GDriveSourceDialog(existing: config),
                      );
                      if (updated != null) {
                        services.scanner.scanSource(updated);
                      }
                    },
                  ),
                  OutlinedButton.icon(
                    icon: Icon(Icons.delete_outline_rounded,
                        size: 18, color: scheme.error),
                    label:
                        Text('Xoá', style: TextStyle(color: scheme.error)),
                    onPressed: () async {
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: const Text('Xoá nguồn nhạc?'),
                          content: Text(
                              'Xoá "${config.name}" và toàn bộ thông tin bài hát thuộc nguồn này khỏi thư viện?'),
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
                      if (ok == true) {
                        await services.sources.remove(config.id);
                      }
                    },
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

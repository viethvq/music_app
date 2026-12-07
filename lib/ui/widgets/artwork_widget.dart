import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../data/models.dart';

/// Hiển thị ảnh bìa từ ArtworkCache với placeholder gradient tinh tế.
class ArtworkWidget extends StatelessWidget {
  const ArtworkWidget({
    super.key,
    required this.coverKey,
    this.size = 48,
    this.radius = 10,
    this.icon = Icons.music_note_rounded,
  });

  final String? coverKey;
  final double size;
  final double radius;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final cache = AppScope.of(context).artwork;
    final file = cache.fileOf(coverKey);
    if (file == null && cache.canFetchRemote(coverKey)) {
      return ListenableBuilder(
        listenable: cache,
        builder: (context, _) {
          final loaded = cache.fileOf(coverKey);
          if (loaded == null && cache.canFetchRemote(coverKey)) {
            unawaited(cache.ensure(coverKey));
          }
          return _framed(context, loaded);
        },
      );
    }
    return _framed(context, file);
  }

  Widget _framed(BuildContext context, File? file) {
    final scheme = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: size,
        height: size,
        child: file != null
            ? Image.file(
                file,
                fit: BoxFit.cover,
                cacheWidth: (size * 2).round().clamp(96, 800),
                errorBuilder: (_, _, _) => _placeholder(scheme),
              )
            : _placeholder(scheme),
      ),
    );
  }

  Widget _placeholder(ColorScheme scheme) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            scheme.primary.withValues(alpha: 0.28),
            scheme.tertiary.withValues(alpha: 0.22),
          ],
        ),
      ),
      child: Icon(
        icon,
        size: size * 0.44,
        color: scheme.onSurface.withValues(alpha: 0.55),
      ),
    );
  }
}

/// Nhãn hiển thị định dạng âm thanh (FLAC / Hi-Res / MP3 / bitrate).
class QualityBadge extends StatelessWidget {
  const QualityBadge({super.key, required this.track});
  final Track track;

  @override
  Widget build(BuildContext context) {
    final label = track.qualityLabel;
    if (label.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final hiRes = track.isLossless && track.sampleRate >= 48000;
    final color = hiRes
        ? Colors.amber
        : (track.isLossless ? scheme.primary : scheme.onSurfaceVariant);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

File? resolveArtworkFile(BuildContext context, String? coverKey) =>
    AppScope.of(context).artwork.fileOf(coverKey);

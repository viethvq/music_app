import 'dart:io';

import 'package:audio_service/audio_service.dart';

import '../data/models.dart';

/// Cầu nối điều khiển phát nhạc nền, màn hình khoá và tai nghe Bluetooth trên Android.
class AuroraAudioHandler extends BaseAudioHandler with SeekHandler {
  Future<void> Function()? onPlay;
  Future<void> Function()? onPause;
  Future<void> Function()? onNext;
  Future<void> Function()? onPrevious;
  Future<void> Function(Duration)? onSeek;
  Future<void> Function()? onStop;

  int? _lastTrackId;
  int _lastDurationMs = -1;
  String? _lastArtPath;

  @override
  Future<void> play() async => onPlay?.call();

  @override
  Future<void> pause() async => onPause?.call();

  @override
  Future<void> skipToNext() async => onNext?.call();

  @override
  Future<void> skipToPrevious() async => onPrevious?.call();

  @override
  Future<void> seek(Duration position) async => onSeek?.call(position);

  @override
  Future<void> stop() async {
    await onStop?.call();
    return super.stop();
  }

  void syncState({
    required Track? track,
    required bool playing,
    required bool buffering,
    bool loading = false,
    required Duration position,
    required Duration duration,
    required File? artFile,
  }) {
    if (track == null) {
      playbackState.add(playbackState.value.copyWith(
        playing: false,
        processingState: AudioProcessingState.idle,
      ));
      return;
    }

    final durMs = duration.inMilliseconds;
    final artPath = artFile?.path;
    if (_lastTrackId != track.id ||
        _lastDurationMs != durMs ||
        _lastArtPath != artPath) {
      _lastTrackId = track.id;
      _lastDurationMs = durMs;
      _lastArtPath = artPath;
      mediaItem.add(MediaItem(
        id: '${track.id}',
        title: track.title,
        artist: track.displayArtist,
        album: track.displayAlbum,
        duration: duration > Duration.zero ? duration : track.duration,
        artUri: artPath != null ? Uri.file(artPath) : null,
      ));
    }

    playbackState.add(PlaybackState(
      controls: [
        MediaControl.skipToPrevious,
        playing ? MediaControl.pause : MediaControl.play,
        MediaControl.skipToNext,
        MediaControl.stop,
      ],
      systemActions: const {
        MediaAction.seek,
        MediaAction.seekForward,
        MediaAction.seekBackward,
      },
      androidCompactActionIndices: const [0, 1, 2],
      processingState: loading
          ? AudioProcessingState.loading
          : (buffering
              ? AudioProcessingState.buffering
              : AudioProcessingState.ready),
      playing: playing,
      updatePosition: position,
    ));
  }
}

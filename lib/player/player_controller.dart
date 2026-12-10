import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart' hide Track;

import '../core/app_log.dart';
import '../data/library_repository.dart';
import '../data/models.dart';
import '../services/artwork_cache.dart';
import '../services/audio_dsp_service.dart';
import '../services/battery_optimization.dart';
import '../services/settings_service.dart';
import 'audio_handler.dart';
import 'stream_proxy.dart';

enum PlayRepeatMode { off, all, one }

/// Bộ điều khiển phát nhạc trung tâm: hàng đợi, phát qua libmpv + proxy cục bộ,
/// EQ 10-band, ReplayGain, tốc độ phát, màu động, hẹn giờ tắt & Android notification.
class PlayerController extends ChangeNotifier {
  PlayerController(
    this._repo,
    this._proxy,
    this._artwork,
    this._settings,
  );

  final LibraryRepository _repo;
  final StreamProxy _proxy;
  final ArtworkCache _artwork;
  final SettingsService _settings;

  late final Player _player;
  AuroraAudioHandler? _audioHandler;
  final List<StreamSubscription<dynamic>> _subs = [];

  List<Track> _originalQueue = [];
  List<Track> _queue = [];
  int _index = -1;
  bool _shuffle = false;
  PlayRepeatMode _repeat = PlayRepeatMode.off;

  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _playing = false;
  bool _buffering = false;
  String? _error;
  bool _muted = false;
  Color? _accentColor;
  String? _accentKey;

  bool _recordedPlayForCurrent = false;
  bool _loadingTrack = false;
  bool _audioFocusHeld = false;
  bool _playlistLoaded = false;
  bool _bypassAudioFilters = false;
  UsbDacStatus _usbDacStatus = UsbDacStatus.unsupported;
  int? _retryTrackId;
  int _retryCount = 0;
  Timer? _retryTimer;
  int? _prefetchedNextId;

  /// Thời gian chờ giữa các lần thử mở lại bài khi mất mạng (tổng ~2 phút).
  static const _retryDelays = [2, 4, 8, 15, 30, 60];

  Timer? _sleepTimer;
  Duration? _sleepRemaining;
  Timer? _filterDebounce;

  List<Track> get queue => List.unmodifiable(_queue);
  int get currentIndex => _index;
  Track? get currentTrack =>
      (_index >= 0 && _index < _queue.length) ? _queue[_index] : null;
  bool get hasTrack => currentTrack != null;
  bool get shuffle => _shuffle;
  PlayRepeatMode get repeat => _repeat;
  Duration get position => _position;
  Duration get duration =>
      _duration > Duration.zero ? _duration : (currentTrack?.duration ?? Duration.zero);
  bool get isPlaying => _playing;
  bool get isBuffering => _buffering;
  String? get error => _error;
  bool get isMuted => _muted;
  double get volume => _settings.volume;
  double get speed => _settings.playbackSpeed;
  Color? get accentColor => _accentColor;
  Duration? get sleepRemaining => _sleepRemaining;
  UsbDacStatus get usbDacStatus => _usbDacStatus;

  Future<void> init() async {
    _player = Player(
      configuration: PlayerConfiguration(
        // Android dùng 8 MB (kết hợp prefetch đĩa) để giữ RSS thấp, tránh LMK kill; Windows dùng 64 MB.
        bufferSize: Platform.isAndroid ? 8 * 1024 * 1024 : 64 * 1024 * 1024,
        title: 'ViệtHVQ Music',
      ),
    );

    await _applyEffectiveVolume();
    await _player.setRate(_settings.playbackSpeed);
    await _configureNetwork();
    await applyExclusiveOutput(reloadIfPlaying: false);

    _subs.add(_player.stream.playing.listen((v) {
      _playing = v;
      _syncMediaSession();
      notifyListeners();
    }));

    _subs.add(_player.stream.position.listen((p) {
      _position = p;
      _checkRecordPlay(p);
      _maybePrefetchNext(p);
      notifyListeners();
    }));

    _subs.add(_player.stream.duration.listen((d) {
      if (d > Duration.zero) {
        _duration = d;
        _syncMediaSession();
        notifyListeners();
      }
    }));

    _subs.add(_player.stream.buffering.listen((b) {
      _buffering = b;
      _syncMediaSession();
      notifyListeners();
    }));

    _subs.add(_player.stream.playlist.listen((pl) {
      if (_loadingTrack || !_playlistLoaded) return;
      if (pl.index >= 0 && pl.index < _queue.length && pl.index != _index) {
        _onNativeTrackChanged(pl.index);
      }
    }));

    _subs.add(_player.stream.completed.listen((done) {
      if (done && !_loadingTrack) {
        AppLog.write('PLAYER',
            'playlist completed at index=$_index/${_queue.length} track=${currentTrack?.id}');
        // Khi dùng Playlist native, completed chỉ bắn khi hết toàn bộ danh sách.
        _position = Duration.zero;
        _syncMediaSession();
        notifyListeners();
      }
    }));

    _subs.add(_player.stream.error.listen(_onPlayerError));

    if (Platform.isAndroid) {
      try {
        _audioHandler = await AudioService.init(
          builder: () {
            final handler = AuroraAudioHandler();
            handler.onPlay = play;
            handler.onPause = pause;
            handler.onNext = () => next();
            handler.onPrevious = previous;
            handler.onSeek = seek;
            handler.onStop = stop;
            return handler;
          },
          config: const AudioServiceConfig(
            androidNotificationChannelId: 'com.viethvq.channel.audio',
            androidNotificationChannelName: 'ViệtHVQ Music',
            androidNotificationOngoing: true,
            androidStopForegroundOnPause: true,
          ),
        );
        _subs.add(AudioService.asyncError.listen((e) {
          AppLog.write('AUDIO_SVC', 'asyncError: $e');
        }));
        AppLog.write('PLAYER', 'AudioService initialized');
      } catch (e) {
        AppLog.write('PLAYER', 'AudioService init failed: $e');
      }
    }

    await applyAudioFilters();
  }

  /// Tăng độ bền mạng & chất lượng bộ giải mã/resampler của libmpv.
  Future<void> _configureNetwork() async {
    final platform = _player.platform;
    if (platform is! NativePlayer) return;
    try {
      await platform.setProperty('network-timeout', '60');
      await platform.setProperty('stream-lavf-o',
          'reconnect=1,reconnect_streamed=1,reconnect_on_network_error=1,reconnect_delay_max=10');
      await platform.setProperty('gapless-audio', 'yes');
      await platform.setProperty('audio-pitch-correction', 'yes');
      if (Platform.isAndroid) {
        // Mặc định libmpv giữ 50 MiB back-buffer -> hạ xuống 4 MiB để giảm RSS nền.
        await platform.setProperty('demuxer-max-back-bytes', '4MiB');
      }
    } catch (_) {}
  }

  /// Bật/tắt chế độ xuất âm Bit-Perfect:
  /// - Windows: WASAPI Exclusive (bỏ qua Windows Mixer, xuất thẳng ra DAC).
  /// - Android 14+: MIXER_BEHAVIOR_BIT_PERFECT cho USB DAC rời.
  Future<void> applyExclusiveOutput({bool reloadIfPlaying = true}) async {
    if (Platform.isWindows) {
      final platform = _player.platform;
      final needReload =
          reloadIfPlaying && _playlistLoaded && currentTrack != null;
      final resumePos = _position;
      final wasPlaying = _playing;

      if (needReload) {
        _loadingTrack = true;
      }

      try {
        // Dừng player trước để libmpv nhả hoàn toàn handle WASAPI cũ.
        if (needReload) {
          await _player.stop();
          _playlistLoaded = false;
        }

        if (platform is NativePlayer) {
          try {
            await platform.setProperty('ao', 'wasapi');
            await platform.setProperty(
                'audio-exclusive', _settings.exclusiveAudio ? 'yes' : 'no');
            await platform.setProperty('audio-channels', 'auto-safe');
            AppLog.write('AUDIO',
                'Windows WASAPI exclusive=${_settings.exclusiveAudio}');
          } catch (e) {
            AppLog.write('AUDIO', 'WASAPI exclusive error: $e');
          }
        }

        if (needReload) {
          // Chờ driver WASAPI Windows giải phóng thiết bị trước khi mở lại.
          await Future<void>.delayed(const Duration(milliseconds: 200));
          await _loadCurrent(autoPlay: wasPlaying);
          if (resumePos > const Duration(seconds: 1)) {
            await seek(resumePos);
          }
        }
      } finally {
        if (needReload) {
          _loadingTrack = false;
        }
      }
    } else if (Platform.isAndroid) {
      final sr = currentTrack?.sampleRate ?? 44100;
      _usbDacStatus = await AudioDspService.configureUsbBitPerfect(
        enabled: _settings.exclusiveAudio,
        sampleRate: sr > 0 ? sr : 44100,
      );
      AppLog.write('AUDIO',
          'Android USB DAC: connected=${_usbDacStatus.connected} active=${_usbDacStatus.active} sr=${_usbDacStatus.sampleRate} msg=${_usbDacStatus.message}');
      notifyListeners();
    }
  }

  Future<void> refreshUsbDacStatus() async {
    if (!Platform.isAndroid) return;
    _usbDacStatus = await AudioDspService.getUsbDacStatus();
    notifyListeners();
  }

  static final _fatalHttp = RegExp(r'\((400|401|403|404)\)');

  void _onPlayerError(String msg) {
    if (msg.trim().isEmpty) return;
    final track = currentTrack;
    AppLog.write('PLAYER', 'mpv error track=${track?.id}: $msg');
    if (track == null) {
      _error = msg;
      notifyListeners();
      return;
    }

    // Nếu libmpv trên Android không hỗ trợ lavfi filter (vd: khi bật EQ),
    // tự bỏ filter và mở lại bài ngay thay vì chặn phát nhạc.
    if (msg.toLowerCase().contains('audio filter') && !_bypassAudioFilters) {
      _bypassAudioFilters = true;
      AppLog.write('PLAYER',
          'audio filter unsupported for track=${track.id}, falling back without af');
      unawaited(_loadCurrent(autoPlay: true, isRetry: true));
      return;
    }

    final detail = _proxy.lastErrorFor(track.id);
    final isOpenFail = msg.contains('Failed to open') ||
        msg.contains('127.0.0.1') ||
        msg.toLowerCase().contains('network');
    final fatal = detail != null && _fatalHttp.hasMatch(detail);

    if (isOpenFail &&
        !fatal &&
        _retryTrackId == track.id &&
        _retryCount < _retryDelays.length) {
      final delay = _retryDelays[_retryCount];
      _retryCount++;
      final retryId = track.id;
      _error =
          'Đang chờ kết nối mạng… thử lại sau ${delay}s (lần $_retryCount/${_retryDelays.length})';
      notifyListeners();
      _retryTimer?.cancel();
      _retryTimer = Timer(Duration(seconds: delay), () {
        _retryTimer = null;
        if (currentTrack?.id == retryId && !_loadingTrack) {
          unawaited(_loadCurrent(autoPlay: true, isRetry: true));
        } else {
          _syncMediaSession();
        }
      });
      _syncMediaSession();
      return;
    }

    _error = _friendlyError(msg, detail);
    _syncMediaSession();
    notifyListeners();
  }

  String _friendlyError(String msg, String? detail) {
    if (detail != null && detail.isNotEmpty) {
      return '${detail.replaceFirst('SourceException: ', '')} · Bấm Phát để thử lại';
    }
    if (msg.contains('127.0.0.1') || msg.contains('Failed to open')) {
      return 'Không mở được bài hát (mất kết nối mạng hoặc nguồn nhạc không phản hồi) · Bấm Phát để thử lại';
    }
    return msg;
  }

  Track? get _upcomingTrack {
    if (_queue.isEmpty || _repeat == PlayRepeatMode.one) return null;
    if (_index + 1 < _queue.length) return _queue[_index + 1];
    if (_repeat == PlayRepeatMode.all && _queue.length > 1) return _queue.first;
    return null;
  }

  void _maybePrefetchNext(Duration pos) {
    if (!_playing || pos.inSeconds < 5) return;
    final nextTrack = _upcomingTrack;
    if (nextTrack == null || nextTrack.id == _prefetchedNextId) return;
    final id = nextTrack.id;
    _prefetchedNextId = id;
    unawaited(_proxy.prefetch(nextTrack).then((ok) {
      if (ok) return;
      // Tải trước thất bại (mất mạng) -> cho phép thử lại sau 15s.
      Future<void>.delayed(const Duration(seconds: 15), () {
        if (_prefetchedNextId == id) _prefetchedNextId = null;
      });
    }));
  }

  void _checkRecordPlay(Duration p) {
    final t = currentTrack;
    if (t == null || _recordedPlayForCurrent) return;
    final dur = duration;
    final threshold =
        dur > Duration.zero && dur.inSeconds < 30 ? dur.inSeconds ~/ 2 : 15;
    if (p.inSeconds >= max(3, threshold)) {
      _recordedPlayForCurrent = true;
      _repo.recordPlay(t.id);
    }
  }

  void _onNativeTrackChanged(int newIndex) {
    _index = newIndex;
    final track = currentTrack;
    if (track == null) return;
    _error = null;
    _bypassAudioFilters = false;
    _retryTimer?.cancel();
    _retryTimer = null;
    _retryTrackId = track.id;
    _retryCount = 0;
    _prefetchedNextId = null;
    _position = Duration.zero;
    _duration = track.duration;
    _recordedPlayForCurrent = false;
    _proxy.clearError(track.id);
    AppLog.write('PLAYER', 'native advance -> index=$_index track=${track.id}');
    unawaited(applyAudioFilters());
    unawaited(_updateAccentColor(track.coverKey));
    _syncMediaSession();
    notifyListeners();
  }

  PlaylistMode get _nativePlaylistMode => switch (_repeat) {
        PlayRepeatMode.off => PlaylistMode.none,
        PlayRepeatMode.all => PlaylistMode.loop,
        PlayRepeatMode.one => PlaylistMode.single,
      };

  Future<void> _syncPlaylistMode() async {
    try {
      await _player.setPlaylistMode(_nativePlaylistMode);
    } catch (_) {}
  }

  Future<void> _insertNativeMedia(Track track, int insertAt) async {
    try {
      await _player.add(Media(_proxy.urlFor(track).toString()));
      final last = _queue.length - 1;
      if (insertAt < last) {
        await _player.move(last, insertAt);
      }
    } catch (_) {}
  }

  // ------------------------------------------------------------ queue & play
  Future<void> playTracks(
    List<Track> tracks, {
    int initialIndex = 0,
    bool? forceShuffle,
  }) async {
    if (tracks.isEmpty) return;
    _originalQueue = List<Track>.from(tracks);
    if (forceShuffle != null) _shuffle = forceShuffle;

    final startTrack =
        tracks[initialIndex.clamp(0, tracks.length - 1)];

    if (_shuffle) {
      final rest = List<Track>.from(_originalQueue)..remove(startTrack);
      rest.shuffle();
      _queue = [startTrack, ...rest];
      _index = 0;
    } else {
      _queue = List<Track>.from(_originalQueue);
      _index = initialIndex.clamp(0, _queue.length - 1);
    }

    await _loadCurrent(autoPlay: true);
  }

  void playNext(Track track) {
    if (_queue.isEmpty) {
      unawaited(playTracks([track]));
      return;
    }
    final insertAt = (_index + 1).clamp(0, _queue.length);
    _queue.insert(insertAt, track);
    _originalQueue.add(track);
    _prefetchedNextId = null;
    if (_playlistLoaded) {
      unawaited(_insertNativeMedia(track, insertAt));
    }
    notifyListeners();
  }

  void addToQueue(List<Track> tracks) {
    if (tracks.isEmpty) return;
    if (_queue.isEmpty) {
      unawaited(playTracks(tracks));
      return;
    }
    _queue.addAll(tracks);
    _originalQueue.addAll(tracks);
    _prefetchedNextId = null;
    if (_playlistLoaded) {
      for (final t in tracks) {
        unawaited(_player.add(Media(_proxy.urlFor(t).toString())));
      }
    }
    notifyListeners();
  }

  void removeFromQueue(int index) {
    if (index < 0 || index >= _queue.length) return;
    final removed = _queue.removeAt(index);
    _originalQueue.remove(removed);
    _prefetchedNextId = null;

    if (_queue.isEmpty) {
      _index = -1;
      unawaited(stop());
      return;
    }
    if (index < _index) {
      _index--;
      if (_playlistLoaded) unawaited(_player.remove(index));
    } else if (index == _index) {
      if (_index >= _queue.length) _index = _queue.length - 1;
      unawaited(_loadCurrent(autoPlay: _playing));
    } else if (_playlistLoaded) {
      unawaited(_player.remove(index));
    }
    notifyListeners();
  }

  void reorderQueue(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= _queue.length) return;
    if (newIndex < 0 || newIndex >= _queue.length) return;

    final current = currentTrack;
    final item = _queue.removeAt(oldIndex);
    _queue.insert(newIndex, item);
    if (current != null) {
      _index = _queue.indexOf(current);
    }
    _prefetchedNextId = null;
    if (_playlistLoaded) {
      unawaited(_player.move(oldIndex, newIndex));
    }
    notifyListeners();
  }

  Future<void> jumpTo(int index) async {
    if (index < 0 || index >= _queue.length) return;
    _index = index;
    await _loadCurrent(autoPlay: true, jumpOnly: true);
  }

  Future<void> clearQueue() async {
    _queue.clear();
    _originalQueue.clear();
    _index = -1;
    await stop();
  }

  Future<void> _loadCurrent({
    required bool autoPlay,
    bool isRetry = false,
    bool jumpOnly = false,
  }) async {
    final track = currentTrack;
    if (track == null) return;
    _loadingTrack = true;
    _prefetchedNextId = null;
    final hadError = _error != null;
    if (!isRetry) {
      _error = null;
      _bypassAudioFilters = false;
      _retryTimer?.cancel();
      _retryTimer = null;
      _retryTrackId = track.id;
      _retryCount = 0;
    }
    _proxy.clearError(track.id);
    _position = Duration.zero;
    _duration = track.duration;
    _recordedPlayForCurrent = false;
    _syncMediaSession();
    notifyListeners();

    unawaited(_updateAccentColor(track.coverKey));

    try {
      await applyAudioFilters();
      AppLog.write('PLAYER',
          'load index=$_index/${_queue.length} track=${track.id} jump=$jumpOnly retry=$isRetry');
      if (jumpOnly && _playlistLoaded && !hadError && !isRetry) {
        await _player.jump(_index);
        if (autoPlay) await _player.play();
      } else {
        final medias = [
          for (final t in _queue) Media(_proxy.urlFor(t).toString()),
        ];
        await _player.open(Playlist(medias, index: _index), play: autoPlay);
        _playlistLoaded = true;
        await _syncPlaylistMode();
      }
      await _player.setRate(_settings.playbackSpeed);
      _syncMediaSession();
    } catch (e) {
      _error = 'Không phát được bài hát: $e';
      notifyListeners();
    } finally {
      _loadingTrack = false;
    }
  }

  Future<void> _updateAccentColor(String? coverKey) async {
    if (coverKey == _accentKey) return;
    _accentKey = coverKey;
    var file = _artwork.fileOf(coverKey);
    var fetchedRemote = false;
    if (file == null) {
      file = await _artwork.ensure(coverKey);
      fetchedRemote = file != null;
    }
    if (file == null) {
      if (_accentKey == coverKey) {
        _accentColor = null;
        notifyListeners();
      }
      return;
    }
    if (fetchedRemote && _accentKey == coverKey) {
      _syncMediaSession();
    }
    try {
      final scheme = await ColorScheme.fromImageProvider(
        provider: ResizeImage(FileImage(file), width: 96, height: 96),
        brightness: Brightness.dark,
      );
      if (_accentKey == coverKey) {
        _accentColor = scheme.primary;
        notifyListeners();
      }
    } catch (_) {}
  }

  // ------------------------------------------------------------ transport
  Future<void> togglePlayPause() => _playing ? pause() : play();

  Future<void> play() async {
    if (currentTrack == null && _queue.isNotEmpty) {
      _index = 0;
      await _loadCurrent(autoPlay: true);
      return;
    }
    if (_error != null && currentTrack != null) {
      // Đang lỗi / đang chờ thử lại -> mở lại bài ngay.
      await _loadCurrent(autoPlay: true);
      return;
    }
    await _player.play();
  }

  Future<void> pause() => _player.pause();

  Future<void> stop() async {
    _retryTimer?.cancel();
    _retryTimer = null;
    _playlistLoaded = false;
    await _player.stop();
    _playing = false;
    _position = Duration.zero;
    _syncMediaSession();
    notifyListeners();
  }

  Future<void> next({bool auto = false}) async {
    if (_queue.isEmpty) return;
    if (_index + 1 < _queue.length) {
      _index++;
      await _loadCurrent(autoPlay: true, jumpOnly: true);
    } else if (_repeat == PlayRepeatMode.all) {
      _index = 0;
      await _loadCurrent(autoPlay: true, jumpOnly: true);
    } else if (auto) {
      await _player.pause();
      await _player.seek(Duration.zero);
      _position = Duration.zero;
      notifyListeners();
    }
  }

  Future<void> previous() async {
    if (_queue.isEmpty) return;
    if (_position.inSeconds > 3) {
      await seek(Duration.zero);
      return;
    }
    if (_index - 1 >= 0) {
      _index--;
      await _loadCurrent(autoPlay: true, jumpOnly: true);
    } else if (_repeat == PlayRepeatMode.all) {
      _index = _queue.length - 1;
      await _loadCurrent(autoPlay: true, jumpOnly: true);
    } else {
      await seek(Duration.zero);
    }
  }

  Future<void> seek(Duration pos) async {
    _position = pos;
    notifyListeners();
    await _player.seek(pos);
    _syncMediaSession();
  }

  // ------------------------------------------------------------ options & DSP
  Future<void> setVolume(double v) async {
    final clamped = v.clamp(0.0, 1.0);
    _muted = clamped == 0;
    _settings.setVolume(clamped);
    await _applyEffectiveVolume();
    notifyListeners();
  }

  Future<void> toggleMute() async {
    _muted = !_muted;
    await _applyEffectiveVolume();
    notifyListeners();
  }

  /// Tính âm lượng thực tế: giữ nguyên 100% khi dùng EQ/MSEB (ngang bằng VLC).
  /// Với ReplayGain, dùng căn bậc 3 (gainDb / 60) vì libmpv dùng thang lập phương (vol/100)^3.
  Future<void> _applyEffectiveVolume() async {
    if (_muted) {
      await _player.setVolume(0);
      return;
    }
    var scale = 1.0;
    final rg = currentTrack?.trackGain;
    if (_settings.replayGain && rg != null && rg.abs() >= 0.1) {
      final clamped = rg.clamp(-18.0, 12.0);
      scale = pow(10.0, clamped / 60.0).toDouble();
    }
    final effective = (_settings.volume * 100.0 * scale).clamp(0.0, 100.0);
    await _player.setVolume(effective);
  }

  void toggleShuffle() {
    _shuffle = !_shuffle;
    final cur = currentTrack;
    if (_queue.isNotEmpty) {
      if (_shuffle) {
        final rest = List<Track>.from(_originalQueue);
        if (cur != null) rest.remove(cur);
        rest.shuffle();
        _queue = cur != null ? [cur, ...rest] : rest;
        _index = cur != null ? 0 : -1;
      } else {
        _queue = List<Track>.from(_originalQueue);
        _index = cur != null ? _queue.indexOf(cur) : -1;
      }
    }
    _prefetchedNextId = null;
    if (_playlistLoaded && _queue.isNotEmpty) {
      final resumePos = _position;
      final wasPlaying = _playing;
      unawaited(() async {
        await _loadCurrent(autoPlay: wasPlaying);
        if (resumePos > const Duration(seconds: 1)) {
          await seek(resumePos);
        }
      }());
    }
    notifyListeners();
  }

  void cycleRepeat() {
    _repeat = switch (_repeat) {
      PlayRepeatMode.off => PlayRepeatMode.all,
      PlayRepeatMode.all => PlayRepeatMode.one,
      PlayRepeatMode.one => PlayRepeatMode.off,
    };
    _prefetchedNextId = null;
    unawaited(_syncPlaylistMode());
    notifyListeners();
  }

  Future<void> setSpeed(double rate) async {
    _settings.setPlaybackSpeed(rate);
    await _player.setRate(_settings.playbackSpeed);
    notifyListeners();
  }

  /// Lên lịch cập nhật EQ/MSEB có debounce 80ms để không dội lệnh khi kéo Slider.
  void scheduleAudioFilters() {
    _filterDebounce?.cancel();
    _filterDebounce = Timer(const Duration(milliseconds: 80), () {
      _filterDebounce = null;
      unawaited(applyAudioFilters());
    });
  }

  /// Áp dụng Equalizer 10-band + MSEB và ReplayGain:
  /// - Android: dùng DynamicsProcessing native (API 28+) + giữ af='' để 0% lỗi lavfi,
  ///   đồng thời cập nhật sampleRate cho USB DAC Bit-Perfect (Android 14+).
  /// - Windows: dựng chuỗi lavfi=[equalizer=...] trên libmpv.
  Future<void> applyAudioFilters() async {
    await _applyEffectiveVolume();

    if (Platform.isAndroid) {
      final bands = _settings.effectiveEqBands();
      await AudioDspService.setAndroidEq(
        enabled: _settings.hasActiveDsp,
        bands: bands,
      );
      if (_settings.exclusiveAudio) {
        final sr = currentTrack?.sampleRate ?? 44100;
        _usbDacStatus = await AudioDspService.configureUsbBitPerfect(
          enabled: true,
          sampleRate: sr > 0 ? sr : 44100,
        );
      }
      final platform = _player.platform;
      if (platform is NativePlayer) {
        try {
          await platform.setProperty('af', '');
        } catch (_) {}
      }
      return;
    }

    final platform = _player.platform;
    if (platform is! NativePlayer) return;

    final filters = <String>[];
    if (_settings.hasActiveDsp && !_bypassAudioFilters) {
      final bands = _settings.effectiveEqBands();
      for (var i = 0; i < SettingsService.eqFrequencies.length; i++) {
        final g = bands[i];
        if (g.abs() >= 0.1) {
          final freq = SettingsService.eqFrequencies[i];
          filters.add('equalizer=f=$freq:t=q:w=1.4:g=${g.toStringAsFixed(1)}');
        }
      }
    }

    final af = filters.isEmpty ? '' : 'lavfi=[${filters.join(',')}]';
    try {
      await platform.setProperty('af', af);
    } catch (_) {}
  }

  void setSleepTimer(Duration? duration) {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepRemaining = duration;
    if (duration == null) {
      notifyListeners();
      return;
    }
    _sleepTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      final rem = _sleepRemaining;
      if (rem == null || rem.inSeconds <= 1) {
        t.cancel();
        _sleepTimer = null;
        _sleepRemaining = null;
        unawaited(pause());
      } else {
        _sleepRemaining = rem - const Duration(seconds: 1);
      }
      notifyListeners();
    });
    notifyListeners();
  }

  void toggleFavoriteCurrent() {
    final t = currentTrack;
    if (t == null) return;
    t.favorite = !t.favorite;
    _repo.setFavorite(t.id, t.favorite);
    notifyListeners();
  }

  void refreshCurrentFromRepo() {
    final t = currentTrack;
    if (t == null) return;
    final fresh = _repo.trackById(t.id);
    if (fresh != null && _index >= 0 && _index < _queue.length) {
      _queue[_index] = fresh;
      notifyListeners();
    }
  }

  void _syncMediaSession() {
    final t = currentTrack;
    final active = _playing || _loadingTrack || _retryTimer != null;
    if (_audioFocusHeld != active) {
      _audioFocusHeld = active;
      unawaited(BatteryOptimization.setAudioFocus(active));
    }
    _audioHandler?.syncState(
      track: t,
      playing: active,
      buffering: _buffering,
      loading: _loadingTrack,
      position: _position,
      duration: duration,
      artFile: _artwork.fileOf(t?.coverKey),
    );
  }

  @override
  void dispose() {
    _sleepTimer?.cancel();
    _retryTimer?.cancel();
    _filterDebounce?.cancel();
    if (_audioFocusHeld) {
      _audioFocusHeld = false;
      unawaited(BatteryOptimization.setAudioFocus(false));
    }
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    unawaited(_player.dispose());
    super.dispose();
  }
}

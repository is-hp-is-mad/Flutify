import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';

import '../../core/platform/flutify_platform.dart';
import '../../models/watch_feed.dart';
import '../audio/ohos_just_audio.dart';
import '../downloading_audio_source.dart';
import '../network/http2_client.dart';
import '../protocol/http_range_audio.dart';

/// Preview player for the discovery feed: independent of the main player
/// (does not enter the queue or write play history), plays the roughly
/// 30-second chorus clip bundled with each item, matching the official
/// feed's use of a separate playback pool.
///
/// - Calling [play] again on the same item just continues, without reloading;
/// - 5-second fade-in when the server asks for it (official
///   increase_volume_gradually);
/// - Mute is global (kept across items) and does not override the fade-in
///   volume, nor vice versa.
class WatchFeedPreviewPlayer extends ChangeNotifier {
  WatchFeedPreviewPlayer({AudioPlayer? player})
    : _recreateOnSwitch = player == null && FlutifyPlatform.isOhos,
      _player = player ?? _createDefaultPlayer() {
    _attachPlayer(_player);
  }

  static AudioPlayer _createDefaultPlayer() {
    if (FlutifyPlatform.isOhos) OhosJustAudio.ensureInstalled();
    return AudioPlayer();
  }

  AudioPlayer _player;
  final bool _recreateOnSwitch;
  bool _hasLoadedOnce = false;
  final Set<Future<void>> _closing = {};
  final http.Client _client = appHttpClient();
  final List<StreamSubscription<Object?>> _subscriptions = [];

  void _attachPlayer(AudioPlayer player) {
    for (final s in _subscriptions) {
      unawaited(s.cancel());
    }
    _subscriptions.clear();
    _subscriptions.addAll([
      player.positionStream.listen((p) {
        if (!_disposed && identical(_player, player)) position.value = p;
      }),
      player.durationStream.listen((d) {
        if (!_disposed && identical(_player, player)) {
          _duration = d ?? Duration.zero;
          notifyListeners();
        }
      }),
      player.playingStream.listen((_) {
        if (!_disposed && identical(_player, player)) notifyListeners();
      }),
      player.processingStateStream.listen((state) {
        if (_disposed || !identical(_player, player)) return;
        final ended = state == ProcessingState.completed && !_loops;
        if (ended == _ended) return;
        _ended = ended;
        notifyListeners();
      }),
    ]);
  }

  /// HarmonyOS `fluttertpc_just_audio` cannot reliably reuse an `AVPlayer`
  /// across `loadUri()` calls (same race as `AudioPlayerService`): swap in a
  /// fresh `idle` `AudioPlayer` for every new preview clip.
  void _swapOhosPlayer() {
    final old = _player;
    final next = _createDefaultPlayer();
    _player = next;
    _attachPlayer(next);
    final closing = old.dispose().catchError((Object _) {});
    _closing.add(closing);
    unawaited(closing.whenComplete(() => _closing.remove(closing)));
  }

  /// Playback position of the current clip (high frequency, notified
  /// separately).
  final ValueNotifier<Duration> position = ValueNotifier(Duration.zero);

  Duration _duration = Duration.zero;
  Duration get duration => _duration;

  /// URL of the currently loaded clip.
  String? _url;
  String? get currentUrl => _url;

  bool _muted = false;
  bool get muted => _muted;

  /// Volume for the fade-in progress (0~1); the actual volume is 0 when
  /// muted.
  double _fadeVolume = 1;

  /// Base volume (on desktop it follows the main player's volume, matching
  /// the official web player); actual volume = base x fade-in.
  double _baseVolume = 1;

  void setBaseVolume(double value) {
    final v = value.clamp(0.0, 1.0);
    if (v == _baseVolume) return;
    _baseVolume = v;
    unawaited(_applyVolume());
  }

  Timer? _fade;

  /// Load sequence number: during fast paging only the last load takes
  /// effect.
  int _generation = 0;
  bool _disposed = false;

  /// The clip doesn't loop and is over (the player still calls that
  /// "playing").
  bool _ended = false;
  bool _loops = true;

  bool get isPlaying => _player.playing && !_ended;

  /// Loading a new clip (loading does not count as "paused").
  bool _loading = false;
  bool get isLoading => _loading;

  /// Whether it "should be playing": if paused during loading (e.g. when
  /// going to the background), playback does not auto-start once loaded.
  bool _wantPlaying = false;

  /// Plays a preview; continues playback if it is the current clip.
  Future<void> play(WatchFeedAudio audio) async {
    if (_disposed) return;
    if (_url == audio.url) {
      await resume();
      return;
    }
    _wantPlaying = true;
    final generation = ++_generation;
    _url = audio.url;
    _loops = audio.shouldLoop;
    _ended = false;
    _duration = Duration.zero;
    _fade?.cancel();
    _fadeVolume = audio.fadeIn ? 0 : 1;
    if (_recreateOnSwitch && _hasLoadedOnce) {
      _swapOhosPlayer();
    }
    _hasLoadedOnce = true;
    // Before the first wait: at no point does the new clip look paused
    _loading = true;
    position.value = Duration.zero;
    notifyListeners();
    await _applyVolume();
    try {
      await _load(audio.url, generation);
      if (_disposed || generation != _generation) return;
      // The stream stays silent when this clip is as long as the last one
      _duration = _player.duration ?? _duration;
      await _player.setLoopMode(audio.shouldLoop ? LoopMode.one : LoopMode.off);
      if (_disposed || generation != _generation) return;
      if (_wantPlaying) unawaited(_player.play());
      if (audio.fadeIn) _startFade(generation);
    } catch (e) {
      // Clip expired / network failure: stay silent (visuals as usual)
      // without affecting paging.
      debugPrint('[watch-feed] 试听加载失败：$e');
    } finally {
      if (!_disposed && generation == _generation) {
        _loading = false;
        notifyListeners();
      }
    }
  }

  /// Reads the clip through the app's own client: the players' network stacks
  /// (ExoPlayer on Android, libmpv on desktop) only speak HTTP/1.1.
  Future<void> _load(String url, int generation) async {
    final HttpRangeAudio clip;
    try {
      clip = await HttpRangeAudio.open(_client, url);
    } catch (e) {
      debugPrint('[watch-feed] 试听改由播放器直接读取：$e');
      if (_disposed || generation != _generation) return;
      await _player.setUrl(url);
      return;
    }
    if (_disposed || generation != _generation) return;
    await _player.setAudioSource(DownloadingAudioSource(clip));
  }

  /// 5-second linear fade-in (official 5000ms).
  void _startFade(int generation) {
    const steps = 25;
    var step = 0;
    _fade = Timer.periodic(const Duration(milliseconds: 200), (timer) {
      if (_disposed || generation != _generation) {
        timer.cancel();
        return;
      }
      step++;
      _fadeVolume = (step / steps).clamp(0.0, 1.0);
      unawaited(_applyVolume());
      if (step >= steps) timer.cancel();
    });
  }

  Future<void> _applyVolume() => _player
      .setVolume(_muted ? 0 : _fadeVolume * _baseVolume)
      .catchError((_) {});

  Future<void> pause() async {
    _wantPlaying = false;
    if (_disposed) return;
    await _player.pause();
  }

  Future<void> resume() async {
    if (_disposed || _url == null) return;
    _wantPlaying = true;
    // Still loading: playback starts per _wantPlaying once loading finishes.
    if (_loading) return;
    if (_ended) await _player.seek(Duration.zero);
    unawaited(_player.play());
  }

  Future<void> toggle() =>
      isPlaying || (_loading && _wantPlaying) ? pause() : resume();

  Future<void> seek(Duration to) async {
    if (_disposed) return;
    await _player.seek(to);
  }

  void setMuted(bool value) {
    if (_muted == value) return;
    _muted = value;
    unawaited(_applyVolume());
    notifyListeners();
  }

  /// Stops and unloads the current clip (when leaving the feed).
  Future<void> stop() async {
    _wantPlaying = false;
    _generation++;
    _loading = false;
    _fade?.cancel();
    _url = null;
    if (_disposed) return;
    await _player.stop();
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _fade?.cancel();
    for (final s in _subscriptions) {
      s.cancel();
    }
    position.dispose();
    unawaited(_player.dispose());
    super.dispose();
  }
}

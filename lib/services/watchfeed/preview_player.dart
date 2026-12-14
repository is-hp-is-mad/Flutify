import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import '../../models/watch_feed.dart';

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
    : _player = player ?? AudioPlayer() {
    _subscriptions.addAll([
      _player.positionStream.listen((p) => position.value = p),
      _player.durationStream.listen((d) {
        _duration = d ?? Duration.zero;
        notifyListeners();
      }),
      _player.playingStream.listen((_) => notifyListeners()),
    ]);
  }

  final AudioPlayer _player;
  final List<StreamSubscription<Object?>> _subscriptions = [];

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

  bool get isPlaying => _player.playing;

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
    _fade?.cancel();
    _fadeVolume = audio.fadeIn ? 0 : 1;
    await _applyVolume();
    position.value = Duration.zero;
    _loading = true;
    notifyListeners();
    try {
      await _player.setUrl(audio.url);
      if (_disposed || generation != _generation) return;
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

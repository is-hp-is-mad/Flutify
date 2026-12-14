import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../models/app_preferences.dart';
import '../../models/lyrics.dart';
import '../../models/lyrics_query.dart';
import '../media_controls/system_media_controls.dart';
import 'lyric_bridge_channel.dart';

/// Sends the current lyric line to places beyond the system media info
/// (Android):
///
/// - **Bluetooth lyrics**: while a qualifying Bluetooth audio device is
///   connected (car / manually added / all, see [BluetoothLyricsMode]), the
///   title handed to the system is replaced with the current lyric line
///   (optionally with its translation), and the artist / album with "title -
///   artist". Car head units read the media info over AVRCP, so the lyrics
///   show line by line on screen.
/// - **Flyme status bar lyrics**: on Meizu Flyme, writes the current lyric
///   line into the playback notification's ticker.
///
/// Wraps the real system media controls (audio_service): tracks / playback
/// state are forwarded as usual, and the track info is only rewritten before
/// being handed to the inner layer when needed. Lyrics come from the same
/// source as taskbar lyrics ([lyricsLoader]).
class LyricMetadataControls implements SystemMediaControls {
  final SystemMediaControls _inner;
  final LyricBridgePlatform _platform;
  final DateTime Function() _now;

  LyricMetadataControls(this._inner, this._platform, {DateTime Function()? now})
    : _now = now ?? DateTime.now {
    _deviceSub = _platform.devices.listen(_onDevices, onError: (Object _) {});
    unawaited(_detectFlyme());
  }

  /// Fetches lyrics (wired to SpotifyProvider by the UI layer).
  Future<SpotifyLyrics> Function(LyricsQuery query)? lyricsLoader;

  StreamSubscription<List<BluetoothAudioDevice>>? _deviceSub;
  List<BluetoothAudioDevice> _devices = const [];
  bool _isFlyme = false;

  BluetoothLyricsMode _mode = BluetoothLyricsMode.off;
  bool _withTranslation = false;
  Set<String> _extraDevices = const {};
  bool _flymeEnabled = false;

  MediaTrackInfo? _track;
  MediaPlaybackInfo? _playback;
  DateTime _playbackAt = DateTime.now();
  List<LyricLine>? _lines;
  int _generation = 0;
  Timer? _tick;

  /// The last track info / status bar text handed to the inner layer, to
  /// avoid sending duplicates.
  MediaTrackInfo? _sentTrack;
  bool _trackSent = false;
  String? _sentTicker;
  Timer? _tickerRepost;
  bool _tickerShown = false;

  /// Currently connected Bluetooth audio devices (shown in settings / used
  /// for manually adding).
  final ValueNotifier<List<BluetoothAudioDevice>> connectedDevices =
      ValueNotifier(const []);

  /// Whether running on Flyme (settings uses this to show the toggle).
  final ValueNotifier<bool> flyme = ValueNotifier(false);

  Future<void> _detectFlyme() async {
    try {
      _isFlyme = await _platform.isFlyme();
    } catch (_) {
      _isFlyme = false;
    }
    flyme.value = _isFlyme;
    // Detection is async: with Flyme status bar lyrics on, we only know
    // lyrics are needed once detection finishes, so fetch them here
    _loadLyrics();
    _refresh();
  }

  /// Called by the UI layer when preferences change.
  void configure({
    required BluetoothLyricsMode mode,
    required bool withTranslation,
    required List<String> extraDevices,
    required bool flymeStatusBar,
  }) {
    final extra = extraDevices.toSet();
    final needLyricsBefore = _needsLyrics;
    if (mode == _mode &&
        withTranslation == _withTranslation &&
        setEquals(extra, _extraDevices) &&
        flymeStatusBar == _flymeEnabled) {
      return;
    }
    _mode = mode;
    _withTranslation = withTranslation;
    _extraDevices = extra;
    _flymeEnabled = flymeStatusBar;
    if (!needLyricsBefore && _needsLyrics) _loadLyrics();
    _refresh();
  }

  /// Only fetches lyrics when at least one output needs them.
  bool get _needsLyrics =>
      _mode != BluetoothLyricsMode.off || (_flymeEnabled && _isFlyme);

  /// Whether the media info is currently replaced with lyrics.
  @visibleForTesting
  bool get bluetoothActive {
    switch (_mode) {
      case BluetoothLyricsMode.off:
        return false;
      case BluetoothLyricsMode.all:
        return _devices.isNotEmpty;
      case BluetoothLyricsMode.car:
        return _devices.any(
          (d) => d.isCar || _extraDevices.contains(d.address),
        );
    }
  }

  void _onDevices(List<BluetoothAudioDevice> devices) {
    _devices = devices;
    connectedDevices.value = devices;
    _refresh();
  }

  /// On Android 12+, reading Bluetooth device names / classes needs the
  /// "Nearby devices" permission.
  Future<bool> hasBluetoothPermission() async {
    try {
      return await _platform.hasBluetoothPermission();
    } catch (_) {
      return false;
    }
  }

  Future<void> requestBluetoothPermission() async {
    try {
      await _platform.requestBluetoothPermission();
    } catch (_) {}
  }

  /// Refreshes connected devices (called after permission is granted in
  /// settings).
  Future<void> reloadDevices() async {
    try {
      _onDevices(await _platform.connectedDevices());
    } catch (_) {}
  }

  /// Fetches lyrics for the current track once the lyrics loader is ready
  /// (first bound by the UI layer).
  void lyricsSourceReady() => _loadLyrics();

  /// Called when the app gets lyrics for a song (including background rich
  /// sync / bilingual translation upgrades): syncs the current track's latest
  /// lyrics.
  void lyricsCached(String trackId) {
    if (_track?.id == trackId) _loadLyrics(force: true);
  }

  // ---------------------------------------------------------------------------
  // SystemMediaControls
  // ---------------------------------------------------------------------------

  @override
  Stream<MediaControlEvent> get events => _inner.events;

  @override
  bool get needsPeriodicTimeline => _inner.needsPeriodicTimeline;

  @override
  Future<void> setTrack(MediaTrackInfo? track) async {
    _track = track;
    _generation++;
    _lines = null;
    _trackSent = false;
    _loadLyrics();
    await _push();
  }

  @override
  Future<void> setPlayback(MediaPlaybackInfo info) async {
    _playback = info;
    _playbackAt = _now();
    await _inner.setPlayback(info);
    _refresh();
    _repostTicker();
  }

  /// audio_service rebuilds the playback notification on every state update,
  /// which loses the ticker and the Flyme flag: write the current lyric again
  /// after it has posted the notification.
  void _repostTicker() {
    if (!_tickerShown) return;
    _tickerRepost?.cancel();
    _tickerRepost = Timer(const Duration(milliseconds: 400), () {
      final text = _sentTicker;
      if (text != null) unawaited(_safeTicker(text));
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    _tickerRepost?.cancel();
    unawaited(_deviceSub?.cancel());
    if (_tickerShown) unawaited(_safeTicker(null));
    connectedDevices.dispose();
    flyme.dispose();
    _inner.dispose();
  }

  // ---------------------------------------------------------------------------
  // Lyrics
  // ---------------------------------------------------------------------------

  void _loadLyrics({bool force = false}) {
    final track = _track;
    final loader = lyricsLoader;
    if (track == null ||
        loader == null ||
        !_needsLyrics ||
        (!force && _lines != null)) {
      return;
    }
    final generation = _generation;
    unawaited(() async {
      SpotifyLyrics lyrics;
      try {
        lyrics = await loader(
          LyricsQuery(
            trackId: track.id,
            title: track.title,
            artist: track.artist,
            album: track.album,
            durationMs: track.duration.inMilliseconds,
          ),
        );
      } catch (_) {
        return;
      }
      if (generation != _generation ||
          !lyrics.isSynced ||
          identical(_lines, lyrics.lines)) {
        return;
      }
      _lines = lyrics.lines;
      _refresh();
    }());
  }

  Duration get _position {
    final info = _playback;
    if (info == null) return Duration.zero;
    if (!info.playing || info.buffering) return info.position;
    return info.position + _now().difference(_playbackAt);
  }

  /// Index of the current lyric line; -1 during the intro (before the first
  /// line).
  int _lineIndex(List<LyricLine> lines, int posMs) {
    var index = -1;
    for (var i = 0; i < lines.length; i++) {
      if (lines[i].startTimeMs > posMs) break;
      index = i;
    }
    return index;
  }

  void _refresh() {
    _tick?.cancel();
    _tick = null;
    unawaited(_push());
    // While playing: refresh again when the next line starts
    final lines = _lines;
    final info = _playback;
    if (lines == null || info == null || !info.playing || info.buffering) {
      return;
    }
    final posMs = _position.inMilliseconds;
    final next = lines.indexWhere((l) => l.startTimeMs > posMs);
    if (next < 0) return;
    final wait = Duration(milliseconds: lines[next].startTimeMs - posMs + 20);
    _tick = Timer(wait, _refresh);
  }

  /// Text of the current line; null when there are no synced lyrics / during
  /// the intro / on empty lines.
  LyricLine? _currentLine() {
    final lines = _lines;
    if (lines == null) return null;
    final index = _lineIndex(lines, _position.inMilliseconds);
    if (index < 0) return null;
    final line = lines[index];
    return line.words.trim().isEmpty ? null : line;
  }

  Future<void> _push() async {
    final track = _track;
    final line = _currentLine();

    // Bluetooth: replace the title; restore the original track info when the
    // conditions aren't met
    MediaTrackInfo? outgoing = track;
    if (track != null && line != null && bluetoothActive) {
      final translation = line.translation.trim();
      final title = _withTranslation && translation.isNotEmpty
          ? '${line.words.trim()} / $translation'
          : line.words.trim();
      final subtitle = track.artist.isEmpty
          ? track.title
          : '${track.title} - ${track.artist}';
      outgoing = MediaTrackInfo(
        id: track.id,
        title: title,
        artist: subtitle,
        album: subtitle,
        artUrl: track.artUrl,
        duration: track.duration,
      );
    }
    if (!_trackSent || !_sameTrack(outgoing, _sentTrack)) {
      _trackSent = true;
      _sentTrack = outgoing;
      await _inner.setTrack(outgoing);
      _repostTicker();
    }

    // Flyme: only show status bar lyrics while playing; clear them when
    // paused / without lyrics
    final playing = _playback?.playing == true;
    final ticker = _flymeEnabled && _isFlyme && playing
        ? line?.words.trim()
        : null;
    if (ticker != _sentTicker && (ticker != null || _tickerShown)) {
      _sentTicker = ticker;
      _tickerShown = ticker != null;
      await _safeTicker(ticker);
    }
  }

  Future<void> _safeTicker(String? text) async {
    try {
      await _platform.setTicker(text);
    } catch (_) {}
  }

  static bool _sameTrack(MediaTrackInfo? a, MediaTrackInfo? b) {
    if (identical(a, b)) return true;
    if (a == null || b == null) return false;
    return a.id == b.id &&
        a.title == b.title &&
        a.artist == b.artist &&
        a.album == b.album &&
        a.artUrl == b.artUrl &&
        a.duration == b.duration;
  }
}

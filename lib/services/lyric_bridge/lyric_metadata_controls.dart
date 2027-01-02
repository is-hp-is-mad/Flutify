import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../models/app_preferences.dart';
import '../../models/lyrics.dart';
import '../../models/lyrics_query.dart';
import '../media_controls/system_media_controls.dart';
import 'lyric_bridge_channel.dart';
import 'lyric_chunks.dart';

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
/// - **Live lyrics**: a live notification with the piece being sung in the
///   status bar chip (Android 16+), or a Live Activity on the lock screen and in
///   the Dynamic Island (iOS 17+).
///
/// Wraps the real system media controls (audio_service): tracks / playback
/// state are forwarded as usual, and the track info is only rewritten before
/// being handed to the inner layer when needed. Lyrics come from the same
/// source as taskbar lyrics ([lyricsLoader]).
class LyricMetadataControls implements SystemMediaControls, PositionFollower {
  final SystemMediaControls _inner;
  final LyricBridgePlatform _platform;
  final DateTime Function() _now;

  LyricMetadataControls(this._inner, this._platform, {DateTime Function()? now})
    : _now = now ?? DateTime.now {
    if (hasBluetooth) {
      _deviceSub = _platform.devices.listen(_onDevices, onError: (Object _) {});
    }
    unawaited(_detectFlyme());
    unawaited(recheckLiveLyrics());
  }

  bool get hasBluetooth => _platform.hasBluetooth;

  /// Fetches lyrics (wired to SpotifyProvider by the UI layer).
  Future<SpotifyLyrics> Function(LyricsQuery query)? lyricsLoader;

  StreamSubscription<List<BluetoothAudioDevice>>? _deviceSub;
  List<BluetoothAudioDevice> _devices = const [];
  bool _isFlyme = false;

  BluetoothLyricsMode _mode = BluetoothLyricsMode.off;
  bool _withTranslation = false;
  Set<String> _extraDevices = const {};
  bool _flymeEnabled = false;
  bool _liveEnabled = false;
  String _liveChannelName = '';
  LiveLyricsStyle _liveStyle = LiveLyrics.defaultStyle;

  MediaTrackInfo? _track;
  MediaPlaybackInfo? _playback;
  DateTime _playbackAt = DateTime.now();
  List<LyricLine>? _lines;

  /// [_lines] for [LyricBridgePlatform.keepsLiveLyrics].
  List<LiveLyricLine> _liveLines = const [];

  /// How far the last few reported positions were from [_position].
  final List<Duration> _offsets = [];
  int _generation = 0;
  Timer? _tick;

  /// The last track info / status bar text handed to the inner layer, to
  /// avoid sending duplicates.
  MediaTrackInfo? _sentTrack;
  bool _trackSent = false;
  String? _sentTicker;
  Timer? _tickerRepost;
  bool _tickerShown = false;
  LiveLyrics? _sentLive;

  /// Lyrics of the current track are on their way.
  bool _loading = false;

  /// Pieces of the line at [_chunksOf], cut once per line.
  LyricLine? _chunksOf;
  List<LyricChunk> _chunks = const [];

  /// Currently connected Bluetooth audio devices (shown in settings / used
  /// for manually adding).
  final ValueNotifier<List<BluetoothAudioDevice>> connectedDevices =
      ValueNotifier(const []);

  /// Whether running on Flyme (settings uses this to show the toggle).
  final ValueNotifier<bool> flyme = ValueNotifier(false);

  /// Whether this phone can show live lyrics (settings uses this to show the
  /// toggle).
  final ValueNotifier<LiveLyricsStatus> liveLyrics = ValueNotifier(
    LiveLyricsStatus.unsupported,
  );

  /// Reads [liveLyrics] again, e.g. on the way back from system settings.
  Future<void> recheckLiveLyrics() async {
    LiveLyricsStatus status;
    try {
      status = await _platform.liveLyricsStatus();
    } catch (_) {
      status = LiveLyricsStatus.unsupported;
    }
    if (_disposed || status == liveLyrics.value) return;
    liveLyrics.value = status;
    // Something may have been held back while it was blocked
    _sentLive = null;
    _loadLyrics();
    _refresh();
  }

  Future<void> allowLiveLyrics() async {
    try {
      await _platform.allowLiveLyrics();
    } catch (_) {}
  }

  bool get _liveActive =>
      _liveEnabled && liveLyrics.value == LiveLyricsStatus.ready;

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
    bool liveLyrics = false,
    String liveLyricsChannelName = '',
    LiveLyricsStyle liveLyricsStyle = LiveLyrics.defaultStyle,
  }) {
    final extra = extraDevices.toSet();
    final needLyricsBefore = _needsLyrics;
    if (mode == _mode &&
        withTranslation == _withTranslation &&
        setEquals(extra, _extraDevices) &&
        flymeStatusBar == _flymeEnabled &&
        liveLyrics == _liveEnabled &&
        liveLyricsChannelName == _liveChannelName &&
        liveLyricsStyle == _liveStyle) {
      return;
    }
    _mode = mode;
    _withTranslation = withTranslation;
    _extraDevices = extra;
    _flymeEnabled = flymeStatusBar;
    _liveEnabled = liveLyrics;
    _liveChannelName = liveLyricsChannelName;
    _liveStyle = liveLyricsStyle;
    if (!needLyricsBefore && _needsLyrics) _loadLyrics();
    _refresh();
  }

  /// Only fetches lyrics when at least one output needs them.
  bool get _needsLyrics =>
      _mode != BluetoothLyricsMode.off ||
      (_flymeEnabled && _isFlyme) ||
      _liveActive;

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
    _liveLines = const [];
    _loading = false;
    _trackSent = false;
    _loadLyrics();
    await _push();
  }

  @override
  Future<void> setPlayback(MediaPlaybackInfo info) async {
    _playback = info;
    _playbackAt = _now();
    _offsets.clear();
    await _inner.setPlayback(info);
    _refresh();
    _repostTicker();
  }

  /// Lyrics this far off can be noticed.
  static const Duration _driftTolerance = Duration(milliseconds: 150);

  /// This many reports in a row have to be behind before the lyrics go back:
  /// the system hands them over late while the app is in the background.
  static const int _reportsToGoBack = 4;

  /// The song starts a moment after the player says it plays, and may stall for
  /// less than what makes `MediaControlsSync` send the state again. Without
  /// this, lyrics that run on from [setPlayback] would be off by that much for
  /// the rest of the song.
  @override
  void followPosition(Duration position) {
    final info = _playback;
    if (info == null || !info.playing || info.buffering) return;
    _offsets.add(position - _position);
    if (_offsets.length > _reportsToGoBack) _offsets.removeAt(0);
    // A report can be late but not early: the one furthest ahead is the best
    final off = _offsets.reduce((a, b) => a > b ? a : b);
    if (off.abs() < _driftTolerance ||
        off.isNegative && _offsets.length < _reportsToGoBack) {
      return;
    }
    _playback = MediaPlaybackInfo(
      playing: info.playing,
      buffering: info.buffering,
      position: _position + off,
      canNext: info.canNext,
      canPrevious: info.canPrevious,
      muted: info.muted,
    );
    _playbackAt = _now();
    _offsets.clear();
    _refresh();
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

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    _tick?.cancel();
    _tickerRepost?.cancel();
    unawaited(_deviceSub?.cancel());
    if (_tickerShown) unawaited(_safeTicker(null));
    if (_sentLive != null) unawaited(_safeLive(null));
    connectedDevices.dispose();
    flyme.dispose();
    liveLyrics.dispose();
    _inner.dispose();
  }

  // ---------------------------------------------------------------------------
  // Lyrics
  // ---------------------------------------------------------------------------

  void _loadLyrics({bool force = false}) {
    final track = _track;
    final loader = lyricsLoader;
    if (track == null ||
        track.preview ||
        loader == null ||
        !_needsLyrics ||
        (!force && _lines != null)) {
      return;
    }
    final generation = _generation;
    _loading = true;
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
        if (generation != _generation) return;
        _loading = false;
        _refresh();
        return;
      }
      if (generation != _generation) return;
      _loading = false;
      if (!lyrics.isSynced || identical(_lines, lyrics.lines)) {
        _refresh();
        return;
      }
      _lines = lyrics.lines;
      _liveLines = _platform.keepsLiveLyrics ? _cutAll(lyrics.lines) : const [];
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
    if (lines == null ||
        info == null ||
        !info.playing ||
        info.buffering ||
        // The system moves on by itself, and nothing else shows lines there
        _platform.keepsLiveLyrics) {
      return;
    }
    final posMs = _position.inMilliseconds;
    final nextMs = _nextChangeMs(lines, posMs);
    if (nextMs == null) return;
    _tick = Timer(Duration(milliseconds: nextMs - posMs + 20), _refresh);
  }

  /// When the text changes next: at the next line, or earlier at the next
  /// piece of this one for live lyrics.
  int? _nextChangeMs(List<LyricLine> lines, int posMs) {
    if (_liveActive) {
      for (final chunk in _chunks) {
        if (chunk.startMs > posMs) return chunk.startMs;
      }
    }
    return lines.where((l) => l.startTimeMs > posMs).firstOrNull?.startTimeMs;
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
    _cutLine(line);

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
    await _pushLive(track, line, playing: playing);
  }

  /// Live lyrics stay up for the whole song and over to the next one, so the
  /// chip doesn't come and go. A pause or a song without synced lyrics removes
  /// them, except where [LyricBridgePlatform.keepsLiveLyrics] says otherwise.
  /// There they also stay with the queue's song during a discovery feed clip:
  /// clips only play while the app is open, where nobody sees them, and the
  /// system may refuse to change them back once it isn't.
  Future<void> _pushLive(
    MediaTrackInfo? track,
    LyricLine? line, {
    required bool playing,
  }) async {
    final lines = _lines;
    LiveLyrics? next;
    final keep = _platform.keepsLiveLyrics;
    if (keep && (track?.preview ?? false)) return;
    final has = keep || lines != null || (_loading && _sentLive != null);
    if (_liveActive && (playing || keep) && track != null && has) {
      final position = _position;
      final posMs = position.inMilliseconds;
      final nextMs = _nextChangeMs(lines ?? const [], posMs);
      final left = nextMs ?? track.duration.inMilliseconds;
      next = LiveLyrics(
        trackId: track.id,
        title: track.title,
        artist: track.artist,
        line: keep ? '' : line?.words.trim() ?? '',
        translation: keep ? '' : line?.translation.trim() ?? '',
        chip: keep || line == null
            ? ''
            : _chunks.where((c) => c.startMs <= posMs).lastOrNull?.text ?? '',
        timeout: Duration(milliseconds: (left - posMs).clamp(0, 600000) + 5000),
        // The lines stand still while the song loads
        playing: playing && !(keep && (_playback?.buffering ?? false)),
        position: position,
        duration: track.duration,
        at: _now(),
        lines: keep ? _liveLines : null,
        style: _liveStyle,
      );
    }
    if (next == null ? _sentLive == null : next.looksLike(_sentLive)) return;
    _sentLive = next;
    await _safeLive(next);
  }

  /// Keeps [_chunks] in step with the current line.
  void _cutLine(LyricLine? line) {
    if (identical(line, _chunksOf)) return;
    _chunksOf = line;
    final lines = _lines;
    if (line == null || lines == null) {
      _chunks = const [];
      return;
    }
    _chunks = LyricChunks.split(
      line,
      endMs: lines
          .where((l) => l.startTimeMs > line.startTimeMs)
          .firstOrNull
          ?.startTimeMs,
    );
  }

  static List<LiveLyricLine> _cutAll(List<LyricLine> lines) => [
    for (final (i, line) in lines.indexed)
      LiveLyricLine(
        startMs: line.startTimeMs,
        text: line.words.trim(),
        translation: line.translation.trim(),
        chunks: line.words.trim().isEmpty
            ? const []
            : LyricChunks.split(
                line,
                endMs: lines.elementAtOrNull(i + 1)?.startTimeMs,
              ),
      ),
  ];

  Future<void> _safeLive(LiveLyrics? lyrics) async {
    try {
      await _platform.setLiveLyrics(lyrics, channelName: _liveChannelName);
    } catch (_) {}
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

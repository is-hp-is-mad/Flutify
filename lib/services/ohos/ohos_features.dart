import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../models/lyrics.dart';
import '../../models/lyrics_query.dart';
import '../../models/ohos_feature_settings.dart';
import '../media_controls/system_media_controls.dart';
import 'ohos_features_channel.dart';

/// The hand the player's buttons should be close to; [none] keeps the usual
/// layout.
enum ReachHand { none, left, right }

/// Runs the features only HarmonyOS has.
///
/// A feature works only while the user wants it (see [configure]) and this
/// device can do it (see [supports]). On an older system or another device
/// it stays off without a word, and settings leave its switch out.
///
/// Attached to MediaControlsSync like the taskbar lyrics, so the lyrics it
/// hands to the system follow the track playing here or on a Connect device.
class OhosFeatures extends ChangeNotifier implements SystemMediaControls {
  OhosFeatures(
    this._platform, {
    this.settle = const Duration(milliseconds: 600),
  }) {
    _platform
      ..onHoldingHand = _onHoldingHand
      ..onStand = _onStand
      ..onHandover = (() => onHandover?.call())
      ..onHandedOver = (() => onHandedOver?.call());
    ready = _detect();
  }

  final OhosFeaturesPlatform _platform;

  /// How long a new hand must stay the same before the buttons move: passing
  /// the phone from hand to hand reports several states in a row.
  final Duration settle;

  /// Completes once [supports] is known.
  late final Future<void> ready;

  Set<OhosFeature> _supported = const {};
  OhosFeatureSettings? _settings;
  bool _disposed = false;

  bool supports(OhosFeature feature) => _supported.contains(feature);

  /// Whether settings have anything to show.
  bool get hasAny => _supported.isNotEmpty;

  /// Fetches lyrics (wired to SpotifyProvider by the UI layer).
  Future<SpotifyLyrics> Function(LyricsQuery query)? lyricsLoader;

  /// The phone was stood up (true) or taken away again (false).
  void Function(bool standing)? onStand;

  /// A track arrived from another device; see [takeHandover].
  VoidCallback? onHandover;

  /// The current track went to another device.
  VoidCallback? onHandedOver;

  Future<void> _detect() async {
    final supported = await _platform.supported();
    if (_disposed) return;
    _supported = supported;
    final settings = _settings;
    if (settings != null) _apply(null, settings);
    notifyListeners();
  }

  /// Called by the UI layer when preferences change.
  void configure(OhosFeatureSettings settings) {
    final before = _settings;
    if (before == settings) return;
    _settings = settings;
    if (_supported.isNotEmpty) _apply(before, settings);
  }

  /// The switches this device can follow, everything else off.
  bool _on(OhosFeatureSettings? settings, OhosFeature feature) =>
      settings != null &&
      supports(feature) &&
      switch (feature) {
        OhosFeature.holdingHand => settings.holdingHand,
        OhosFeature.controlCenterLyrics => settings.controlCenterLyrics,
        OhosFeature.desktopLyrics => settings.desktopLyrics,
        OhosFeature.standMode => settings.standLyrics,
        OhosFeature.continuation => settings.continuation,
      };

  void _apply(OhosFeatureSettings? before, OhosFeatureSettings after) {
    bool changed(OhosFeature feature) =>
        _on(before, feature) != _on(after, feature);

    if (changed(OhosFeature.holdingHand)) {
      final on = _on(after, OhosFeature.holdingHand);
      unawaited(_platform.watchHoldingHand(on));
      if (!on) _setHand(ReachHand.none);
    }
    if (changed(OhosFeature.standMode)) {
      unawaited(_platform.watchStand(_on(after, OhosFeature.standMode)));
    }
    if (changed(OhosFeature.desktopLyrics)) {
      unawaited(
        _platform.setDesktopLyrics(_on(after, OhosFeature.desktopLyrics)),
      );
    }
    if (_wantsLyrics(before) != _wantsLyrics(after)) {
      if (_wantsLyrics(after)) {
        _loadLyrics();
      } else {
        _sendLyrics(null);
      }
    }
    if (changed(OhosFeature.continuation)) _pushHandover();
  }

  // ---------------------------------------------------------------------------
  // Holding hand
  // ---------------------------------------------------------------------------

  /// The hand the buttons follow now.
  ReachHand get hand => _hand;
  ReachHand _hand = ReachHand.none;
  ReachHand? _nextHand;
  Timer? _settleTimer;

  void _onHoldingHand(int status) {
    if (!_on(_settings, OhosFeature.holdingHand)) return;
    final next = switch (status) {
      1 => ReachHand.left,
      2 => ReachHand.right,
      3 => ReachHand.none,
      // Put down, or not recognized: the buttons stay where they are.
      _ => _hand,
    };
    if (next == _nextHand) return;
    _settleTimer?.cancel();
    _nextHand = next;
    if (next == _hand) {
      _nextHand = null;
      return;
    }
    _settleTimer = Timer(settle, () => _setHand(next));
  }

  void _setHand(ReachHand hand) {
    _settleTimer?.cancel();
    _settleTimer = null;
    _nextHand = null;
    if (_hand == hand) return;
    _hand = hand;
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Stand
  // ---------------------------------------------------------------------------

  void _onStand(bool standing) {
    if (_on(_settings, OhosFeature.standMode)) onStand?.call(standing);
  }

  // ---------------------------------------------------------------------------
  // Continuing on another device
  // ---------------------------------------------------------------------------

  String? _session;

  /// What another device would get: a playback session as JSON, or null when
  /// nothing plays on this device.
  void updateSession(String? session) {
    if (session == _session) return;
    _session = session;
    _pushHandover();
  }

  String? _sentHandover;

  void _pushHandover() {
    final session = _on(_settings, OhosFeature.continuation) ? _session : null;
    if (session == _sentHandover) return;
    _sentHandover = session;
    unawaited(_platform.setHandover(session));
  }

  Future<OhosHandover?> takeHandover() => _platform.takeHandover();

  // ---------------------------------------------------------------------------
  // Lyrics for the system
  // ---------------------------------------------------------------------------

  MediaTrackInfo? _track;
  List<LyricLine>? _lines;
  int _generation = 0;

  bool _wantsLyrics(OhosFeatureSettings? settings) =>
      _on(settings, OhosFeature.controlCenterLyrics) ||
      _on(settings, OhosFeature.desktopLyrics);

  /// The lyrics loader was just bound.
  void lyricsSourceReady() => _loadLyrics();

  /// The app got (better) lyrics for a song.
  void lyricsCached(String trackId) {
    if (_track?.id == trackId) _loadLyrics(force: true);
  }

  void _loadLyrics({bool force = false}) {
    final track = _track;
    final loader = lyricsLoader;
    if (track == null || loader == null || !_wantsLyrics(_settings)) return;
    final lines = _lines;
    if (lines != null && !force) {
      _sendLyrics(lines);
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
      if (_disposed ||
          generation != _generation ||
          !lyrics.isSynced ||
          identical(_lines, lyrics.lines)) {
        return;
      }
      _lines = lyrics.lines;
      if (_wantsLyrics(_settings)) _sendLyrics(lyrics.lines);
    }());
  }

  void _sendLyrics(List<LyricLine>? lines) {
    final track = _track;
    if (track == null) return;
    unawaited(
      _platform.setLyrics(track.id, lines == null ? null : lrcOf(lines)),
    );
  }

  /// Lyrics as LRC, the only timed format the system reads. An empty line
  /// keeps its time, so an interlude clears the line before it.
  @visibleForTesting
  static String lrcOf(List<LyricLine> lines) {
    final out = StringBuffer();
    String two(int n) => n.toString().padLeft(2, '0');
    for (final line in lines) {
      final ms = line.startTimeMs < 0 ? 0 : line.startTimeMs;
      final text = line.words.replaceAll(RegExp(r'\s+'), ' ').trim();
      out.writeln(
        '[${two(ms ~/ 60000)}:${two(ms ~/ 1000 % 60)}.${two(ms ~/ 10 % 100)}]'
        '$text',
      );
    }
    return out.toString();
  }

  // ---------------------------------------------------------------------------
  // SystemMediaControls
  // ---------------------------------------------------------------------------

  @override
  Stream<MediaControlEvent> get events => const Stream.empty();

  @override
  bool get needsPeriodicTimeline => false;

  @override
  Future<void> setTrack(MediaTrackInfo? track) async {
    // A discovery feed clip has no lyrics; the queue's song comes back after
    // it
    if (track != null && track.preview) return;
    // The same song again (its length became known, for example): the native
    // side keeps the lyrics by track id.
    final same = track != null && track.id == _track?.id;
    _track = track;
    if (same) return;
    _generation++;
    _lines = null;
    _loadLyrics();
  }

  @override
  Future<void> setPlayback(MediaPlaybackInfo info) async {}

  @override
  void dispose() {
    _disposed = true;
    _settleTimer?.cancel();
    _platform
      ..onHoldingHand = null
      ..onStand = null
      ..onHandover = null
      ..onHandedOver = null;
    super.dispose();
  }
}

import 'dart:async';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../../models/lyrics.dart';
import '../../models/lyrics_query.dart';
import '../../models/watch_feed.dart';
import '../lyrics/lyrics_language.dart';
import '../media_controls/system_media_controls.dart';
import '../network/http2_client.dart';
import 'taskbar_lyrics_channel.dart';

/// Taskbar lyrics: attached to MediaControlsSync as yet another "system media
/// control endpoint".
///
/// This way it naturally follows the "now playing" source (this device /
/// Connect remote device, same as the system media card), and the taskbar's
/// previous / play-pause / next buttons go through the same key routing.
///
/// Responsibilities:
/// - On a new track, fetches lyrics via [lyricsLoader] (same source as the
///   in-app lyrics, including LRCLIB fill-in) and pushes only line-synced
///   lyrics to native; for plain text or no lyrics the native side shows the
///   control bar (cover + title + buttons); on a miss it retries per
///   [retryDelays], and if the app fetches them first, [lyricsCached] fills
///   them in immediately;
/// - Turning bilingual lyrics on refetches the current track's lyrics (those
///   fetched while it was off have no NetEase translation); turning it off
///   strips the translation and pushes again;
/// - When both rich lyrics and the word sweep are on and the lyrics carry a
///   word timeline, pushes the word timeline too so native draws the word
///   sweep; otherwise strips it and pushes lines only;
/// - Downloads cover bytes for native to decode (only the latest is kept);
/// - While disabled, pushes no track data to native; when enabled, pushes the
///   current state.
/// "Open Flutify" and "Close taskbar lyrics" are handled by the UI layer
/// (TaskbarLyricsBinding) through callbacks.
class TaskbarLyricsControls implements SystemMediaControls {
  final TaskbarLyricsPlatform _platform;
  final http.Client _http;

  final StreamController<MediaControlEvent> _events =
      StreamController.broadcast();
  StreamSubscription<TaskbarLyricsEvent>? _platformEvents;

  /// Fetch lyrics / force-refetch lyrics (wired to SpotifyProvider by the UI
  /// layer).
  Future<SpotifyLyrics> Function(LyricsQuery query)? lyricsLoader;
  Future<SpotifyLyrics> Function(LyricsQuery query)? lyricsReloader;

  void Function()? onOpen;
  void Function()? onDisable;

  bool _enabled = false;
  TaskbarLyricsStyle? _style;
  MediaTrackInfo? _track;
  MediaPlaybackInfo? _playback;
  DateTime _playbackAt = DateTime.now();

  /// Bilingual lyrics toggle (Settings "Lyrics -> Bilingual lyrics"): when
  /// off, strips the translation and pushes only the original to native.
  bool _bilingual = true;
  String _locale = 'zh-Hans';

  /// Word sweep toggle (Settings "Rich lyrics" and "Word-by-word karaoke
  /// sweep"): when off, strips the word timeline and pushes lines only.
  bool _karaoke = false;

  /// Lyric lines last pushed to native (with translation and word timeline);
  /// toggling bilingual / word sweep strips the relevant part and pushes
  /// again, without going back to the network.
  List<LyricLine>? _lastLines;

  /// Whether [_lastLines] are word-synced lyrics
  /// ([SpotifyLyrics.isSyllableSynced], same check as the in-app word view).
  bool _lastSyllableSynced = false;

  // Incremented on every track change to discard stale async results
  // (lyrics / cover).
  int _generation = 0;
  String? _artUrl;

  /// Cover bytes of [_artUrl], kept as the download itself so that a re-push
  /// while it is still downloading waits for this cover instead of sending
  /// the previous track's (issue #148).
  Future<Uint8List?>? _art;

  /// Retry delays when no synced lyrics came back (request failure / rate
  /// limiting / network hiccup); a definite "no lyrics" result is cached, so
  /// retries do not hit the network again.
  final List<Duration> retryDelays;

  // Whether synced lyrics have been pushed for the current track, and how
  // many retries have been made.
  bool _hasLyrics = false;
  int _retries = 0;
  Timer? _retryTimer;

  ({
    String title,
    String subtitle,
    String artUrl,
    bool muted,
    void Function()? onPrevious,
    void Function()? onToggleMute,
    void Function()? onNext,
  })?
  _watchFeedOverride;

  TaskbarLyricsControls(
    this._platform, {
    http.Client? client,
    this.retryDelays = const [
      Duration(seconds: 10),
      Duration(seconds: 30),
      Duration(seconds: 90),
    ],
  }) : _http = client ?? appHttpClient() {
    _platformEvents = _platform.events.listen(_onPlatformEvent);
  }

  bool get enabled => _enabled;

  /// Called by the UI layer on every build; only notifies native when the
  /// toggles / style actually change.
  void configure({
    required bool enabled,
    required TaskbarLyricsStyle style,
    bool bilingual = true,
    bool karaoke = false,
    String locale = 'zh-Hans',
  }) {
    final languageChanged = _locale != locale;
    final karaokeChanged = _karaoke != karaoke;
    _locale = locale;
    _karaoke = karaoke;
    if ((languageChanged || karaokeChanged) &&
        _enabled &&
        _watchFeedOverride == null &&
        _lastLines != null) {
      unawaited(_platform.setLyrics(_linesForPlatform(_lastLines!)));
    }
    if (bilingual != _bilingual) {
      _bilingual = bilingual;
      final track = _track;
      if (_enabled && _watchFeedOverride == null && track != null) {
        if (bilingual) {
          // Turned on: lyrics fetched while it was off were never checked for
          // a NetEase translation. SpotifyProvider already invalidates the
          // in-memory lyrics synchronously when the preference changes (see
          // main.dart), so this refetch returns the translated result; until
          // then native keeps showing the original.
          _resetLyricsState();
          unawaited(_pushLyrics(track, _generation));
        } else if (_hasLyrics) {
          // Turned off: just strip the translation and re-push the lyrics
          // already fetched.
          final lines = _lastLines;
          if (lines != null) {
            unawaited(_platform.setLyrics(_linesForPlatform(lines)));
          }
        }
      }
    }
    if (style != _style) {
      _style = style;
      if (_enabled) unawaited(_platform.setStyle(style));
    }
    if (enabled == _enabled) return;
    _enabled = enabled;
    if (enabled) {
      unawaited(_platform.setEnabled(true).then((_) => _pushAll()));
    } else {
      _resetLyricsState();
      unawaited(_platform.setEnabled(false));
    }
  }

  // ---------------------------------------------------------------------------
  // SystemMediaControls
  // ---------------------------------------------------------------------------

  @override
  Stream<MediaControlEvent> get events => _events.stream;

  /// Native extrapolates progress from the anchor on its own; periodic
  /// re-sends correct drift.
  @override
  bool get needsPeriodicTimeline => true;

  @override
  Future<void> setTrack(MediaTrackInfo? track) async {
    _track = track;
    if (_watchFeedOverride != null) return;
    _generation++;
    _resetLyricsState();
    if (_enabled) await _pushTrack();
  }

  @override
  Future<void> setPlayback(MediaPlaybackInfo info) async {
    _playback = info;
    _playbackAt = DateTime.now();
    if (_watchFeedOverride != null) return;
    if (_enabled) {
      final activelyPlaying = info.playing && !info.buffering;
      await _platform.setPlayback(
        playing: activelyPlaying,
        position: info.position,
      );
    }
  }

  /// Overrides taskbar lyrics during a discovery feed preview: shows the
  /// current feed track with its source label, clears the lyrics so the
  /// window stays on the control bar, and swaps the middle button for
  /// mute/unmute.
  void setWatchFeedOverride({
    required String title,
    required String subtitle,
    required String artUrl,
    required bool muted,
    void Function()? onPrevious,
    void Function()? onToggleMute,
    void Function()? onNext,
  }) {
    final prev = _watchFeedOverride;
    final trackChanged =
        prev == null ||
        prev.title != title ||
        prev.subtitle != subtitle ||
        prev.artUrl != artUrl;
    _watchFeedOverride = (
      title: title,
      subtitle: subtitle,
      artUrl: artUrl,
      muted: muted,
      onPrevious: onPrevious,
      onToggleMute: onToggleMute,
      onNext: onNext,
    );
    if (!_enabled) return;
    if (trackChanged) {
      _generation++;
      _resetLyricsState();
      unawaited(_pushWatchFeedOverride());
    } else if (prev.muted != muted) {
      unawaited(
        _platform.setPlayback(
          playing: true,
          position: Duration.zero,
          muteButton: true,
          muted: muted,
        ),
      );
    }
  }

  /// Extracts the title, source-labeled subtitle, and cover from a
  /// [WatchFeedItem] and overrides the taskbar lyrics with them.
  void setWatchFeedItem(
    WatchFeedItem item, {
    required String badge,
    required bool muted,
    String fallbackTitle = '',
    void Function()? onPrevious,
    void Function()? onToggleMute,
    void Function()? onNext,
  }) {
    final track = item.playableTrack;
    final title = item.entityRow?.title.isNotEmpty == true
        ? item.entityRow!.title
        : (track?.name.isNotEmpty == true ? track!.name : fallbackTitle);
    final artist = track != null && track.artists.isNotEmpty
        ? track.artists.map((a) => a.name).where((n) => n.isNotEmpty).join(', ')
        : (item.creator?.name ?? '');
    final subtitle = artist.isNotEmpty ? '$badge · $artist' : badge;
    final artUrl = item.entityRow?.imageUrl.isNotEmpty == true
        ? item.entityRow!.imageUrl
        : item.visual.imageUrl;
    setWatchFeedOverride(
      title: title,
      subtitle: subtitle,
      artUrl: artUrl,
      muted: muted,
      onPrevious: onPrevious,
      onToggleMute: onToggleMute,
      onNext: onNext,
    );
  }

  /// On leaving the discovery feed preview, restores the track, cover,
  /// lyrics, and playback state of the main playback in the background.
  void clearWatchFeedOverride() {
    if (_watchFeedOverride == null) return;
    _watchFeedOverride = null;
    _generation++;
    _resetLyricsState();
    if (_enabled) unawaited(_pushAll());
  }

  @override
  void dispose() {
    _retryTimer?.cancel();
    _platformEvents?.cancel();
    unawaited(_platform.setEnabled(false));
    _events.close();
  }

  // ---------------------------------------------------------------------------
  // Pushing
  // ---------------------------------------------------------------------------

  Future<void> _pushAll() async {
    final style = _style;
    if (style != null) await _platform.setStyle(style);
    if (_watchFeedOverride != null) {
      await _pushWatchFeedOverride();
      return;
    }
    await _pushTrack();
    final playback = _playback;
    if (playback != null) {
      // Some time has passed since the last push when enabling: if audio is
      // playing, advance the progress by the elapsed time.
      final activelyPlaying = playback.playing && !playback.buffering;
      final elapsed = activelyPlaying
          ? DateTime.now().difference(_playbackAt)
          : Duration.zero;
      await _platform.setPlayback(
        playing: activelyPlaying,
        position: playback.position + elapsed,
      );
    }
  }

  Future<void> _pushWatchFeedOverride() async {
    final override = _watchFeedOverride;
    if (override == null) return;
    final generation = _generation;
    await _platform.setTrack((
      title: override.title,
      artist: override.subtitle,
    ));
    await _platform.setLyrics(null);
    await _platform.setPlayback(
      playing: true,
      position: Duration.zero,
      muteButton: true,
      muted: override.muted,
    );
    await _pushArtUrl(override.artUrl, generation);
  }

  Future<void> _pushTrack() async {
    final track = _track;
    final generation = _generation;
    if (track == null) {
      await _platform.setTrack(null);
      await _platform.setLyrics(null);
      return;
    }
    await _platform.setTrack((title: track.title, artist: track.artist));
    // Clear the previous track's lyrics first; the control bar shows until
    // the new lyrics arrive, so nothing gets mismatched.
    await _platform.setLyrics(null);
    await Future.wait([
      _pushArtUrl(track.artUrl, generation),
      _pushLyrics(track, generation),
    ]);
  }

  Future<void> _pushArtUrl(String url, int generation) async {
    var pending = _art;
    if (url != _artUrl || pending == null) {
      _artUrl = url;
      pending = _art = url.isEmpty ? Future.value(null) : _download(url);
    }
    final art = await pending;
    // A failed download is not kept, so the next push of this track tries
    // again instead of showing the placeholder for the rest of the song.
    if (art == null && url.isNotEmpty && identical(_art, pending)) {
      _artUrl = null;
      _art = null;
    }
    if (generation == _generation && _enabled) await _platform.setArt(art);
  }

  Future<Uint8List?> _download(String url) async {
    try {
      final res = await _http
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 10));
      return res.statusCode == 200 ? res.bodyBytes : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _pushLyrics(
    MediaTrackInfo track,
    int generation, {
    bool reload = false,
  }) async {
    final loader = reload ? lyricsReloader : lyricsLoader;
    if (loader == null) return;
    SpotifyLyrics lyrics;
    try {
      lyrics = await loader(_query(track));
    } catch (_) {
      return;
    }
    if (generation != _generation || !_enabled) return;
    if (lyrics.isSynced) {
      _hasLyrics = true;
      _retryTimer?.cancel();
      if (identical(_lastLines, lyrics.lines)) return;
      _lastLines = lyrics.lines;
      _lastSyllableSynced = lyrics.isSyllableSynced;
      await _platform.setLyrics(_linesForPlatform(lyrics.lines));
    } else if (reload || !_hasLyrics) {
      await _platform.setLyrics(null);
      _scheduleRetry(track, generation);
    }
  }

  /// With bilingual off, strips the translation and pushes only the original;
  /// with the word sweep off or non-word-synced lyrics, strips the word
  /// timeline.
  List<LyricLine> _linesForPlatform(List<LyricLine> lines) {
    final language = LyricsLanguage.of(
      'und',
      lines.map((line) => line.translation).join('\n'),
    );
    final target = LyricsLanguage.normalize(_locale);
    final keepTranslation =
        _bilingual &&
        LyricsLanguage.matches(language, target == 'zh' ? 'zh-Hans' : target);
    final keepWords = _karaoke && _lastSyllableSynced;
    if (keepTranslation && keepWords) return lines;
    return [
      for (final l in lines)
        LyricLine(
          startTimeMs: l.startTimeMs,
          words: l.words,
          translation: keepTranslation ? l.translation : '',
          // Background vocals (x-bg) stay off the taskbar: it shows only the
          // lead vocal's full line, and the sweep follows the lead only.
          wordTimings: keepWords ? l.wordTimings : const [],
        ),
    ];
  }

  void _scheduleRetry(MediaTrackInfo track, int generation) {
    if (_retries >= retryDelays.length || (_retryTimer?.isActive ?? false)) {
      return;
    }
    _retryTimer = Timer(retryDelays[_retries++], () {
      if (generation == _generation && _enabled && !_hasLyrics) {
        unawaited(_pushLyrics(track, generation));
      }
    });
  }

  void _resetLyricsState() {
    _retryTimer?.cancel();
    _hasLyrics = false;
    _retries = 0;
    _lastLines = null;
    _lastSyllableSynced = false;
  }

  /// The app (lyrics page, right panel, or background rich-lyrics upgrade)
  /// fetched lyrics for a track: if it is the one on the taskbar, sync now
  /// (when the content is unchanged, [_pushLyrics] skips the duplicate send).
  void lyricsCached(String trackId) {
    final track = _track;
    if (!_enabled ||
        _watchFeedOverride != null ||
        track == null ||
        track.id != trackId) {
      return;
    }
    unawaited(_pushLyrics(track, _generation));
  }

  static LyricsQuery _query(MediaTrackInfo track) => LyricsQuery(
    trackId: track.id,
    title: track.title,
    artist: track.artist,
    album: track.album,
    durationMs: track.duration.inMilliseconds,
  );

  /// Once the lyrics loader is ready (first bound by the UI layer), pushes
  /// the current track's lyrics.
  void lyricsSourceReady() {
    final track = _track;
    if (_enabled && _watchFeedOverride == null && track != null) {
      unawaited(_pushLyrics(track, _generation));
    }
  }

  void _onPlatformEvent(TaskbarLyricsEvent event) {
    final override = _watchFeedOverride;
    switch (event) {
      case TaskbarLyricsEvent.previous:
        if (override != null) {
          override.onPrevious?.call();
        } else {
          _events.add(const MediaButtonEvent(MediaButton.previous));
        }
      case TaskbarLyricsEvent.toggle:
        if (override != null) {
          override.onToggleMute?.call();
        } else {
          _events.add(const MediaButtonEvent(MediaButton.toggle));
        }
      case TaskbarLyricsEvent.next:
        if (override != null) {
          override.onNext?.call();
        } else {
          _events.add(const MediaButtonEvent(MediaButton.next));
        }
      case TaskbarLyricsEvent.open:
        onOpen?.call();
      case TaskbarLyricsEvent.disable:
        onDisable?.call();
      case TaskbarLyricsEvent.refetch:
        if (override != null) return;
        final track = _track;
        if (track != null) {
          _resetLyricsState();
          unawaited(
            _platform
                .setLyrics(null)
                .then((_) => _pushLyrics(track, _generation, reload: true)),
          );
        }
    }
  }
}

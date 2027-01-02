import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../core/utils/artwork_palette.dart';
import '../../models/lyrics.dart';
import '../../models/lyrics_query.dart';
import '../../models/shortcut_settings.dart';
import '../../models/super_screen_settings.dart';
import '../lyrics/lyrics_language.dart';
import '../media_controls/system_media_controls.dart';
import '../network/http2_client.dart';
import 'super_screen_channel.dart';
import 'super_screen_state.dart';

/// Runs the super screen: keeps [state] in step with playback and shows it on
/// the chosen displays.
///
/// Attached to MediaControlsSync like the taskbar lyrics, so it follows the
/// track playing on this device or on a Connect device, also while the app's
/// own window is hidden.
///
/// - The app's own window shows [state] while the super screen page is open
///   ([enter] / [leave]);
/// - Every other display gets a view of its own; each message goes to [state]
///   and to all of them;
/// - On a computer ([separate]) the other displays are used instead of the
///   app's own window, which stays free for other work;
/// - Lyrics and cover are only loaded while something shows them.
class SuperScreenControls extends ChangeNotifier
    implements SystemMediaControls {
  SuperScreenControls(
    this._platform, {
    http.Client? client,
    SuperScreenState? state,
    this.retryDelays = const [
      Duration(seconds: 10),
      Duration(seconds: 30),
      Duration(seconds: 90),
    ],
    bool? separate,
    DateTime Function()? now,
  }) : _http = client ?? appHttpClient(),
       state = state ?? SuperScreenState(),
       separate = separate ?? _onComputer,
       _now = now ?? DateTime.now {
    _subscription = _platform.events.listen(_onEvent);
    unawaited(refreshDisplays());
  }

  final SuperScreenPlatform _platform;
  final http.Client _http;
  final SuperScreenState state;

  /// The lyrics are either in the app's own window or on other displays, never
  /// on both. True on a computer; a phone shows them on all of them.
  final bool separate;

  final DateTime Function() _now;

  /// Starting on another display takes a second or two at most.
  static const Duration openTimeout = Duration(seconds: 20);

  static bool get _onComputer =>
      !kIsWeb &&
      switch (defaultTargetPlatform) {
        TargetPlatform.windows ||
        TargetPlatform.macOS ||
        TargetPlatform.linux => true,
        _ => false,
      };

  /// Waits before asking for lyrics again when none came back.
  final List<Duration> retryDelays;

  late final StreamSubscription<SuperScreenEvent> _subscription;

  /// Fetches lyrics (wired to SpotifyProvider by the UI layer).
  set lyricsLoader(Future<SpotifyLyrics> Function(LyricsQuery query)? value) {
    _lyricsLoader = value;
    // A display opened from outside the app may already be waiting.
    if (value != null && _loaded) _load();
  }

  Future<SpotifyLyrics> Function(LyricsQuery query)? _lyricsLoader;

  /// Remembers the displays in use (wired to the preferences by the UI
  /// layer).
  void Function(List<String> ids)? onDisplaysChosen;

  /// Pauses, resumes and skips (wired to playback on this device or on the
  /// Connect device by the UI layer).
  void Function(SuperScreenCommand command)? onPlaybackCommand;

  List<SuperScreenDisplay> _displays = const [];
  final Set<String> _open = {};
  final Set<String> _opening = {};
  final Set<String> _refused = {};

  /// Turned off again while the system was still opening them.
  final Set<String> _cancelled = {};
  bool _page = false;
  bool _disposed = false;

  MediaTrackInfo? _track;
  int _generation = 0;
  bool _loaded = false;
  int _retries = 0;
  Timer? _retryTimer;
  bool _karaoke = false;
  String _artUrl = '';

  /// Displays besides the one Flutify's window is on.
  List<SuperScreenDisplay> get otherDisplays => [
    for (final display in _displays)
      if (!display.current) display,
  ];

  /// Whether display [id] shows the super screen (or is about to).
  bool isShowing(String id) => _open.contains(id) || _opening.contains(id);

  /// The system refused to show anything on display [id].
  bool isRefused(String id) => _refused.contains(id);

  /// Another display shows the super screen.
  bool get showsElsewhere => _open.isNotEmpty || _opening.isNotEmpty;

  /// The displays that really show it by now, not only about to.
  List<SuperScreenDisplay> get shown => [
    for (final display in _displays)
      if (_open.contains(display.id) && !_opening.contains(display.id)) display,
  ];

  /// The super screen page of the app's own window should be open. It turns
  /// false when the user leaves the super screen from another display.
  bool get pageOpen => _page;

  bool get active => _page || showsElsewhere;

  // ---------------------------------------------------------------------------
  // Opening and closing
  // ---------------------------------------------------------------------------

  /// The page opened: also show the displays used last time, unless they are
  /// used instead of the page ([separate]).
  Future<void> enter() async {
    _page = true;
    _activate();
    notifyListeners();
    await refreshDisplays();
    if (!_page || separate) return;
    for (final display in _chosenDisplays) {
      unawaited(_openDisplay(display.id));
    }
  }

  List<SuperScreenDisplay> get _chosenDisplays => [
    for (final display in otherDisplays)
      if (state.settings.displays.contains(display.id)) display,
  ];

  /// Shows the super screen on the displays used last time. Returns whether
  /// at least one of them shows it; false when none is connected.
  Future<bool> showOnChosen() async {
    await refreshDisplays();
    final chosen = _chosenDisplays;
    if (chosen.isEmpty || _disposed) return false;
    _activate();
    await Future.wait([for (final d in chosen) _openDisplay(d.id)]);
    return shown.isNotEmpty;
  }

  /// The page closed. The other displays close with it unless
  /// [keepDisplays].
  void leave({bool keepDisplays = false}) {
    _page = false;
    if (!keepDisplays) _closeDisplays();
    _deactivate();
    notifyListeners();
  }

  /// Shows or hides the super screen on display [id], and remembers it for
  /// the next time.
  Future<void> setDisplay(String id, {required bool on}) async {
    if (on) {
      // The app's window may have moved there in the meantime.
      await refreshDisplays();
      if (_displays.any((d) => d.id == id && d.current)) return;
    }
    final chosen = [
      for (final other in state.settings.displays)
        if (other != id) other,
      if (on) id,
    ];
    onDisplaysChosen?.call(chosen);
    if (on) {
      _activate();
      await _openDisplay(id);
    } else {
      _closeDisplay(id);
    }
  }

  Future<void> refreshDisplays() async {
    final displays = await _platform.displays();
    if (_disposed) return;
    if (displays.isNotEmpty) _known ??= {for (final d in displays) d.id};
    if (listEquals(displays, _displays)) return;
    _displays = displays;
    _refused.clear();
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Displays that were just connected
  // ---------------------------------------------------------------------------

  /// Connecting a display changes the arrangement several times in a row, and
  /// swapping two cables looks like that too.
  static const Duration settleTime = Duration(milliseconds: 1500);

  /// Monitors that sleep are disconnected for the system. The ones that are
  /// back within this time after waking up are not new.
  static const Duration wakeTime = Duration(seconds: 10);

  /// A loose cable doesn't ask again and again.
  static const Duration quietTime = Duration(seconds: 30);

  Timer? _settleTimer;
  Timer? _wakeTimer;
  bool _asleep = false;

  /// Connected when this was last looked at; null until the first list.
  Set<String>? _known;
  final List<String> _new = [];
  final Map<String, DateTime> _answered = {};

  /// A display that was connected while the app runs and that nobody has been
  /// asked about yet ([answerNewDisplay]). Never on a phone.
  SuperScreenDisplay? get newDisplay {
    for (final display in otherDisplays) {
      if (_new.contains(display.id)) return display;
    }
    return null;
  }

  /// The user was asked about display [id], or doesn't want to be.
  void answerNewDisplay(String id) {
    if (!_new.remove(id)) return;
    _answered[id] = _now();
    notifyListeners();
  }

  Future<void> _onDisplaysChanged() async {
    _settleTimer?.cancel();
    if (separate) {
      _settleTimer = Timer(settleTime, () => unawaited(_findNewDisplays()));
    }
    await refreshDisplays();
  }

  void _onSleep({required bool asleep}) {
    _wakeTimer?.cancel();
    if (asleep) {
      _asleep = true;
    } else {
      _wakeTimer = Timer(wakeTime, () => unawaited(_onAwake()));
    }
  }

  Future<void> _onAwake() async {
    await refreshDisplays();
    if (_known != null) _known = {for (final d in _displays) d.id};
    _asleep = false;
  }

  Future<void> _findNewDisplays() async {
    await refreshDisplays();
    final before = _known;
    if (_disposed || before == null) return;
    final connected = {for (final d in _displays) d.id};
    _new.removeWhere((id) => !connected.contains(id));
    if (_asleep) {
      // Keeps the ones that are gone in mind: they are only asleep.
      _known = {...before, ...connected};
    } else {
      _known = connected;
      for (final display in otherDisplays) {
        final id = display.id;
        final answered = _answered[id];
        if (before.contains(id) ||
            isShowing(id) ||
            _new.contains(id) ||
            (answered != null && _now().difference(answered) < quietTime)) {
          continue;
        }
        _new.add(id);
      }
    }
    notifyListeners();
  }

  Future<void> _openDisplay(String id) async {
    if (isShowing(id)) return;
    _opening.add(id);
    _refused.remove(id);
    notifyListeners();
    // Still being opened for an earlier request: that one takes over.
    if (_cancelled.remove(id)) return;
    final opened = await _platform
        .open(id)
        .timeout(
          openTimeout,
          onTimeout: () {
            unawaited(_platform.close(id));
            return false;
          },
        );
    if (_disposed) return;
    if (_cancelled.remove(id)) {
      if (opened) unawaited(_platform.close(id));
      return;
    }
    if (!_opening.remove(id)) return;
    if (opened) {
      _open.add(id);
    } else {
      // It may have been there for a moment and reported as ready.
      _open.remove(id);
      _refused.add(id);
      _deactivate();
    }
    notifyListeners();
  }

  void _closeDisplay(String id) {
    if (_opening.remove(id)) {
      _open.remove(id);
      _cancelled.add(id);
    } else if (_open.remove(id)) {
      unawaited(_platform.close(id));
    } else {
      return;
    }
    _deactivate();
    notifyListeners();
  }

  void _closeDisplays() {
    for (final id in {..._open, ..._opening}) {
      _closeDisplay(id);
    }
  }

  void _onEvent(SuperScreenEvent event) {
    switch (event) {
      case SuperScreenDisplaysChanged():
        unawaited(_onDisplaysChanged());
      case SuperScreenSleep(:final asleep):
        _onSleep(asleep: asleep);
      case SuperScreenReady(:final id):
        if (_cancelled.contains(id)) return;
        // Also reached when it was opened from outside the app.
        _open.add(id);
        _refused.remove(id);
        _activate();
        unawaited(_sendAll(id));
        notifyListeners();
      case SuperScreenClosed(:final id):
        if (!_open.remove(id)) return;
        _deactivate();
        notifyListeners();
      case SuperScreenCommanded(:final command):
        run(command);
    }
  }

  /// Does what the user asked for on any of the displays.
  void run(SuperScreenCommand command) {
    if (command == SuperScreenCommand.exit) {
      leave();
    } else {
      onPlaybackCommand?.call(command);
    }
  }

  Future<void> _sendAll(String id) async {
    await refreshDisplays();
    if (!_open.contains(id)) return;
    final rear = _displays.any((d) => d.id == id && d.rear);
    // All at once: nothing newer can slip in between and be undone.
    for (final message in [
      SuperScreenState.displayMessage(rear: rear),
      ...state.snapshot(),
    ]) {
      unawaited(_platform.send(id, message));
    }
  }

  // ---------------------------------------------------------------------------
  // Content
  // ---------------------------------------------------------------------------

  void _send(SuperScreenMessage message) {
    state.apply(message);
    for (final id in _open) {
      unawaited(_platform.send(id, message));
    }
  }

  /// Called by the UI layer on every build; only passes on what changed.
  void configure({
    required SuperScreenSettings settings,
    required ShortcutSettings shortcuts,
    required bool karaoke,
    required int accent,
    required String locale,
    required bool reduceMotion,
  }) {
    final languageChanged = locale != state.locale;
    if (settings != state.settings ||
        shortcuts != state.shortcuts ||
        accent != state.accent ||
        languageChanged ||
        reduceMotion != state.reduceMotion) {
      _style = (
        settings: settings,
        shortcuts: shortcuts,
        accent: accent,
        locale: locale,
        reduceMotion: reduceMotion,
      );
      _sendStyle(state.coverColor);
    }
    if (karaoke != _karaoke || languageChanged) {
      _karaoke = karaoke;
      if (_loaded) _load();
    }
  }

  ({
    SuperScreenSettings settings,
    ShortcutSettings shortcuts,
    int accent,
    String locale,
    bool reduceMotion,
  })?
  _style;

  void _sendStyle(int? coverColor) {
    final style = _style;
    _send(
      SuperScreenState.styleMessage(
        settings: style?.settings ?? state.settings,
        shortcuts: style?.shortcuts ?? state.shortcuts,
        coverColor: coverColor,
        accent: style?.accent ?? state.accent,
        locale: style?.locale ?? state.locale,
        reduceMotion: style?.reduceMotion ?? state.reduceMotion,
      ),
    );
  }

  /// Something shows the super screen from now on: load what the track needs.
  void _activate() {
    if (!_loaded) _load();
  }

  /// Nothing shows it any more: what failed to load gets another chance the
  /// next time.
  void _deactivate() {
    if (active || (state.lines.isNotEmpty && state.art != null)) return;
    _loaded = false;
    _generation++;
    _retryTimer?.cancel();
  }

  void _load() {
    final track = _track;
    final generation = ++_generation;
    _retryTimer?.cancel();
    _retries = 0;
    _loaded = true;
    if (track == null) return;
    unawaited(_loadLyrics(track, generation));
    unawaited(_loadArt(track.artUrl, generation));
  }

  Future<void> _loadLyrics(MediaTrackInfo track, int generation) async {
    final loader = _lyricsLoader;
    if (loader == null) return;
    SpotifyLyrics? lyrics;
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
    } catch (e) {
      debugPrint('[super_screen] lyrics failed: $e');
    }
    if (_disposed || generation != _generation) return;
    if (lyrics != null && lyrics.isSynced) {
      _send(
        SuperScreenState.lyricsMessage(
          _withReadableTranslation(lyrics.lines),
          karaoke: _karaoke && lyrics.isSyllableSynced,
        ),
      );
      return;
    }
    if (_retries >= retryDelays.length) return;
    _retryTimer = Timer(retryDelays[_retries++], () {
      if (generation == _generation && active) {
        unawaited(_loadLyrics(track, generation));
      }
    });
  }

  /// Drops translations into a language other than the app's.
  List<LyricLine> _withReadableTranslation(List<LyricLine> lines) {
    final language = LyricsLanguage.of(
      'und',
      lines.map((line) => line.translation).join('\n'),
    );
    final target = LyricsLanguage.normalize(state.locale);
    if (LyricsLanguage.matches(language, target == 'zh' ? 'zh-Hans' : target)) {
      return lines;
    }
    return [for (final line in lines) line.copyWith(translation: '')];
  }

  Future<void> _loadArt(String url, int generation) async {
    if (url == _artUrl && state.art != null) return;
    Uint8List? bytes;
    if (url.isNotEmpty) {
      try {
        final response = await _http
            .get(Uri.parse(url))
            .timeout(const Duration(seconds: 10));
        if (response.statusCode == 200) bytes = response.bodyBytes;
      } catch (e) {
        debugPrint('[super_screen] cover failed: $e');
      }
    }
    if (_disposed || generation != _generation) return;
    _artUrl = url;
    _send(SuperScreenState.artMessage(bytes));
    final color = await ArtworkPalette.resolve(url);
    if (_disposed || generation != _generation) return;
    _sendStyle(color?.toARGB32());
  }

  /// The lyrics of [trackId] arrived or got better elsewhere in the app.
  void lyricsCached(String trackId) {
    final track = _track;
    if (!_loaded || track == null || track.id != trackId) return;
    _retryTimer?.cancel();
    unawaited(_loadLyrics(track, _generation));
  }

  // ---------------------------------------------------------------------------
  // SystemMediaControls
  // ---------------------------------------------------------------------------

  @override
  Stream<MediaControlEvent> get events => const Stream.empty();

  /// The views extrapolate the position and [syncPosition] corrects drift. A
  /// periodic update from here would also reach the other media controls.
  @override
  bool get needsPeriodicTimeline => false;

  @override
  Future<void> setTrack(MediaTrackInfo? track) async {
    if (track != null && track.preview) {
      // A discovery feed clip has no lyrics: the queue's song stays, paused
      // behind it
      if (state.playing) {
        _send(
          SuperScreenState.playbackMessage(
            playing: false,
            positionMs: state.positionMs,
          ),
        );
      }
      return;
    }
    final same = track != null && track.id == _track?.id;
    final newArt = same && track.artUrl != _track?.artUrl;
    _track = track;
    _send(
      SuperScreenState.trackMessage(
        track == null
            ? null
            : SuperScreenTrack(
                title: track.title,
                artist: track.artist,
                durationMs: track.duration.inMilliseconds,
              ),
      ),
    );
    // Only details changed (the duration or the cover became known): keep the
    // lyrics.
    if (same) {
      if (newArt && _loaded) unawaited(_loadArt(track.artUrl, _generation));
      return;
    }
    _generation++;
    _retryTimer?.cancel();
    _loaded = false;
    _send(SuperScreenState.lyricsMessage(const []));
    if (track == null) {
      _send(SuperScreenState.playbackMessage(playing: false, positionMs: 0));
      _send(SuperScreenState.artMessage(null));
    }
    if (active) _load();
  }

  @override
  Future<void> setPlayback(MediaPlaybackInfo info) async {
    if (info.muted != null) return;
    _send(
      SuperScreenState.playbackMessage(
        playing: info.playing && !info.buffering,
        positionMs: info.position.inMilliseconds,
      ),
    );
  }

  /// Corrects the extrapolated position when it is off by more than anyone
  /// would hear.
  void syncPosition(Duration position) {
    final off = (state.positionMs - position.inMilliseconds).abs();
    if (state.track == null || off < 60) return;
    _send(
      SuperScreenState.playbackMessage(
        playing: state.playing,
        positionMs: position.inMilliseconds,
      ),
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _retryTimer?.cancel();
    _settleTimer?.cancel();
    _wakeTimer?.cancel();
    unawaited(_subscription.cancel());
    _http.close();
    state.dispose();
    super.dispose();
  }
}

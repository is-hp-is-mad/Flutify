import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/utils/artwork_palette.dart';
import '../../../l10n/l10n.dart';
import '../../../models/app_preferences.dart';
import '../../../models/lyrics.dart';
import '../../../models/lyrics_query.dart';
import '../../../models/track.dart';
import '../../../providers/connect_provider.dart';
import '../../../providers/playback_provider.dart';
import '../../../providers/preferences_provider.dart';
import '../../../providers/spotify_provider.dart';
import '../../../services/lyrics/community_lyrics.dart';
import '../../../services/lyrics/lyrics_translation.dart';
import '../../../theme/flutify_tokens.dart';
import '../../screens/player/lyrics/lyrics_download_dialog.dart';
import '../../screens/player/super_screen_page.dart';
import '../../widgets/connect/connect_actions.dart';
import '../../widgets/connect/now_playing_source.dart';
import '../../widgets/connect/playback_shortcuts.dart';
import '../../widgets/cover_image.dart';
import '../../widgets/lyrics_keep_awake.dart';
import '../tv_controls.dart';
import '../tv_menu.dart';
import '../tv_screen.dart';

/// The lyrics of what is playing, on the whole screen of a TV.
///
/// Drawn more simply than on other devices: only colors change from line to
/// line, and the list moves once per line, which a slow TV keeps up with.
class TvLyricsPage extends StatefulWidget {
  const TvLyricsPage({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(
    context,
    rootNavigator: true,
  ).push(MaterialPageRoute<void>(builder: (_) => const TvLyricsPage()));

  @override
  State<TvLyricsPage> createState() => _TvLyricsPageState();
}

class _TvLyricsPageState extends State<TvLyricsPage> {
  late final LyricsTranslationController _extra = LyricsTranslationController(
    lookup: context.read<SpotifyProvider>().fetchLyricsTranslation,
  );
  Color? _tint;
  String _tintOf = '';

  @override
  void dispose() {
    _extra.dispose();
    super.dispose();
  }

  void _resolveTint(String url) {
    if (url == _tintOf) return;
    _tintOf = url;
    _tint = url.isEmpty ? null : ArtworkPalette.cachedDominant(url);
    if (url.isEmpty || _tint != null) return;
    ArtworkPalette.resolveDominant(url).then((color) {
      if (mounted && _tintOf == url) setState(() => _tint = color);
    });
  }

  Future<void> _options(SpotifyTrack track) async {
    final l10n = context.l10n;
    final spotify = context.read<SpotifyProvider>();
    final rich =
        context.read<PreferencesProvider?>()?.prefs.richLyricsEnabled ?? false;
    final query = LyricsQuery.fromTrack(track);
    final inUse = _inUse;
    final pinned = spotify.lyricsSourceFor(track.id);
    final sources = spotify.selectableLyricsSources.length > 1;
    final action = await showTvMenu<String>(
      context,
      title: l10n.lyricsOptions,
      subtitle: track.name,
      items: [
        if (_extra.available)
          TvMenuItem(
            'translation',
            l10n.lyricsShowTranslation,
            subtitle: _extra.busy
                ? l10n.lyricsTranslating
                : _extra.failed
                ? l10n.lyricsTranslationFailed
                : _extra.unavailable
                ? l10n.lyricsTranslationUnavailable
                : '',
            icon: Icons.translate_rounded,
            selected: _extra.showTranslation,
          ),
        if (rich && _extra.pronunciationAvailable)
          TvMenuItem(
            'pronunciation',
            l10n.lyricsShowPronunciation,
            icon: Icons.abc_rounded,
            selected: _extra.showPronunciation,
          ),
        if (sources)
          TvMenuItem(
            'source',
            l10n.lyricsSource,
            subtitle: pinned != null
                ? _sourceName(l10n, pinned)
                : inUse == null
                ? l10n.lyricsSourceAuto
                : l10n.subtitleJoin(
                    l10n.lyricsSourceAuto,
                    _sourceName(l10n, inUse),
                  ),
            icon: Icons.subject_rounded,
          ),
        if (_extra.available)
          TvMenuItem(
            'download',
            l10n.tvDownloadLyrics,
            icon: Icons.download_rounded,
          ),
        if (SuperScreenPage.available(context))
          TvMenuItem(
            'super',
            l10n.superScreenOpen,
            icon: Icons.fullscreen_rounded,
          ),
      ],
      emptyMessage: l10n.lyricsUnavailableTitle,
    );
    if (action == null || !mounted) return;
    switch (action) {
      case 'translation':
        _extra.showTranslation || _extra.busy
            ? _extra.cancel()
            : unawaited(_extra.translate());
      case 'pronunciation':
        _extra.togglePronunciation();
      case 'source':
        await _pickSource(track, query);
      case 'download':
        await LyricsDownloadDialog.show(
          context,
          spotify: spotify,
          query: query,
          initialSource: inUse,
        );
      case 'super':
        await SuperScreenPage.open(context, guide: false);
    }
  }

  LyricsSource? get _inUse {
    final provider = _extra.lyricsProvider;
    return provider == null || !_extra.available
        ? null
        : LyricsSource.of(provider);
  }

  static String _sourceName(AppLocalizations l10n, LyricsSource source) =>
      switch (source) {
        LyricsSource.amllTtml => l10n.settingsLyricsSourceAmllTtml,
        LyricsSource.spotify => l10n.settingsLyricsSourceSpotify,
        LyricsSource.qqMusic => l10n.settingsLyricsSourceQqMusic,
        LyricsSource.netease => l10n.settingsLyricsSourceNetease,
        LyricsSource.lrclib => l10n.settingsLyricsSourceLrclib,
      };

  Future<void> _pickSource(SpotifyTrack track, LyricsQuery query) async {
    final l10n = context.l10n;
    final spotify = context.read<SpotifyProvider>();
    final pinned = spotify.lyricsSourceFor(track.id);
    String status(SourceLyricsLookup? found) {
      if (found == null || found.networkError) return l10n.lyricsSourceFailed;
      final lyrics = found.lyrics;
      return lyrics == null
          ? l10n.lyricsSourceNone
          : lyrics.isSyllableSynced
          ? l10n.lyricsSourceSyllable
          : lyrics.isSynced
          ? l10n.lyricsSourceLine
          : l10n.lyricsSourceUnsynced;
    }

    final picked = await showTvMenu<Object>(
      context,
      title: l10n.lyricsSource,
      items: [
        TvMenuItem(
          'auto',
          l10n.lyricsSourceAuto,
          subtitle: l10n.lyricsSourceAutoSubtitle,
          selected: pinned == null,
        ),
      ],
      // What each one has for this song is known only after asking it
      more: Future.wait([
        for (final source in spotify.selectableLyricsSources)
          spotify
              .probeLyricsSource(query, source)
              .then<SourceLyricsLookup?>((found) => found)
              .catchError((Object _) => null)
              .then(
                (found) => TvMenuItem<Object>(
                  source,
                  _sourceName(l10n, source),
                  subtitle: status(found),
                  selected: pinned == source,
                ),
              ),
      ]),
    );
    if (picked == null || !mounted) return;
    final source = picked is LyricsSource ? picked : null;
    if (source != pinned) await spotify.setLyricsSource(query, source);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final track = NowPlayingSource.track(context);
    if (track == null) {
      return TvScreen(
        child: TvMessage(
          icon: Icons.music_off_rounded,
          title: l10n.playerNothingPlayingTitle,
          buttons: [
            TvButton(
              icon: Icons.arrow_back_rounded,
              label: MaterialLocalizations.of(context).backButtonTooltip,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      );
    }
    _resolveTint(track.coverUrl);
    final playing = NowPlayingSource.isPlaying(context);
    final actions = PlaybackShortcuts.actions(context);
    return LyricsKeepAwake(
      child: TvScreen(
        tint: _tint,
        even: true,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: 272,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  TvMetrics.side,
                  TvMetrics.top,
                  16,
                  TvMetrics.bottom,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Flexible(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxHeight: 156,
                          maxWidth: 156,
                        ),
                        child: AspectRatio(
                          aspectRatio: 1,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: CoverImage(
                              url: track.coverUrl,
                              cacheSize: 156,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TvTitle(track.name, size: 20, maxLines: 2),
                    Text(
                      track.artistNames,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        height: 1.4,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 14),
                    TvButtons(
                      axis: Axis.vertical,
                      buttons: [
                        TvButton(
                          icon: playing
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          label: playing ? l10n.mediaPause : l10n.mediaPlay,
                          onPressed: () =>
                              PlaybackShortcuts.togglePlayPause(context),
                        ),
                        TvButton(
                          icon: Icons.skip_next_rounded,
                          label: l10n.playerNext,
                          onPressed: actions.next,
                        ),
                        TvButton(
                          icon: Icons.tune_rounded,
                          label: l10n.lyricsOptions,
                          onPressed: () => unawaited(_options(track)),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: TvLyrics(
                key: ValueKey(track.uri),
                track: track,
                remote: NowPlayingSource.isRemote(context),
                extra: _extra,
                background: TvScreen.evenColor(context, _tint),
                onMenu: () => unawaited(_options(track)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The lines. Up and down look around in them, OK goes on from the chosen
/// one; a few seconds later the line being sung is back in the middle.
class TvLyrics extends StatefulWidget {
  final SpotifyTrack track;
  final bool remote;
  final LyricsTranslationController extra;

  /// Of the page, for the lines to fade into.
  final Color background;
  final VoidCallback onMenu;

  const TvLyrics({
    super.key,
    required this.track,
    required this.remote,
    required this.extra,
    required this.background,
    required this.onMenu,
  });

  @override
  State<TvLyrics> createState() => _TvLyricsState();
}

class _TvLyricsState extends State<TvLyrics> {
  /// A line turns bright a little before it is sung.
  static const int _lead = 300;

  late final ValueListenable<Duration> _position = widget.remote
      ? context.read<ConnectProvider>().position
      : context.read<PlaybackProvider>().positionNotifier;
  final ScrollController _scroll = ScrollController();

  SpotifyLyrics? _lyrics;
  List<GlobalKey> _keys = const [];
  int _generation = -1;
  int _revision = 0;

  /// The line being sung, and the one the viewer has gone to.
  final ValueNotifier<int> _now = ValueNotifier(-1);
  final ValueNotifier<int?> _chosen = ValueNotifier(null);
  Timer? _return;

  /// Time within the song between two reports of the player, for the words.
  final Stopwatch _since = Stopwatch();
  final ValueNotifier<int> _clock = ValueNotifier(0);
  Timer? _ticks;
  bool _playing = false;
  bool _words = false;

  @override
  void initState() {
    super.initState();
    _position.addListener(_onPosition);
    widget.extra.addListener(_onExtra);
  }

  @override
  void dispose() {
    _position.removeListener(_onPosition);
    widget.extra.removeListener(_onExtra);
    _return?.cancel();
    _ticks?.cancel();
    _scroll.dispose();
    _now.dispose();
    _chosen.dispose();
    _clock.dispose();
    super.dispose();
  }

  void _onExtra() {
    if (!mounted) return;
    setState(() {});
    // Lines have come in between: the line being sung moves back in place
    _showSoon();
  }

  int get _ms =>
      _position.value.inMilliseconds +
      (widget.remote
          ? context.read<PreferencesProvider?>()?.prefs.remoteLyricsLeadMs ?? 0
          : 0);

  void _onPosition() {
    _since
      ..reset()
      ..start();
    _clock.value = _ms;
    _update();
  }

  void _update() {
    final lyrics = _lyrics;
    if (lyrics == null || !lyrics.isSynced) return;
    final at = _clock.value + _lead;
    final lines = lyrics.lines;
    // Mostly the same line as before, or the next
    var i = _now.value;
    if (i >= lines.length || (i >= 0 && lines[i].startTimeMs > at)) i = -1;
    while (i + 1 < lines.length && lines[i + 1].startTimeMs <= at) {
      i++;
    }
    if (i == _now.value) return;
    _now.value = i;
    if (_chosen.value == null) _show(i);
  }

  void _syncTicks() {
    final run = _words && _playing;
    if (run == (_ticks != null)) return;
    _ticks?.cancel();
    _ticks = run
        ? Timer.periodic(const Duration(milliseconds: 100), (_) {
            _clock.value = _ms + math.min(_since.elapsedMilliseconds, 1000);
            _update();
          })
        : null;
  }

  void _load() {
    final revision = ++_revision;
    final spotify = context.read<SpotifyProvider>();
    final cached = spotify.cachedLyrics(widget.track.id);
    if (cached != null) {
      _take(cached);
      return;
    }
    unawaited(
      spotify.fetchLyrics(LyricsQuery.fromTrack(widget.track)).then((lyrics) {
        if (mounted && revision == _revision) setState(() => _take(lyrics));
      }),
    );
  }

  void _take(SpotifyLyrics lyrics) {
    _lyrics = lyrics;
    _keys = [for (final _ in lyrics.lines) GlobalKey()];
    _now.value = -1;
    _chosen.value = null;
    _clock.value = _ms;
    _showSoon();
  }

  void _showSoon() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _update();
      _show(_chosen.value ?? _now.value, jump: true);
    });
  }

  void _show(int line, {bool jump = false, bool held = false}) {
    if (line < 0 || line >= _keys.length) return;
    final target = _keys[line].currentContext;
    if (target == null) return;
    unawaited(
      Scrollable.ensureVisible(
        target,
        alignment: 0.4,
        duration: jump
            ? Duration.zero
            : Duration(milliseconds: held ? 110 : 320),
        curve: held ? Curves.linear : Curves.easeOutCubic,
      ),
    );
  }

  bool _move(AxisDirection direction, {required bool held}) {
    if (axisDirectionToAxis(direction) != Axis.vertical) return false;
    final lyrics = _lyrics;
    if (lyrics == null || lyrics.lines.isEmpty) return false;
    final down = direction == AxisDirection.down;
    if (!lyrics.isSynced) {
      tvScrollTo(_scroll, _scroll.offset + (down ? 130 : -130), held: held);
      return true;
    }
    var to = (_chosen.value ?? _now.value) + (down ? 1 : -1);
    while (to >= 0 && to < lyrics.lines.length && _blank(lyrics.lines[to])) {
      to += down ? 1 : -1;
    }
    _return?.cancel();
    _return = Timer(const Duration(seconds: 5), _backToNow);
    if (to < 0 || to >= lyrics.lines.length) return true;
    _chosen.value = to;
    _show(to, held: held);
    return true;
  }

  void _backToNow() {
    _return?.cancel();
    if (!mounted || _chosen.value == null) return;
    _chosen.value = null;
    _show(_now.value);
  }

  void _ok() {
    final line = _chosen.value;
    final lyrics = _lyrics;
    if (line == null || lyrics == null) {
      PlaybackShortcuts.togglePlayPause(context);
      return;
    }
    final to = lyrics.lines[line].startTimeMs;
    _now.value = line;
    _backToNow();
    if (widget.remote) {
      final connect = context.read<ConnectProvider>();
      unawaited(ConnectActions.run(context, () => connect.seekTo(to)));
    } else {
      unawaited(
        context.read<PlaybackProvider>().seekTo(Duration(milliseconds: to)),
      );
    }
  }

  static bool _blank(LyricLine line) {
    final words = line.words.trim();
    return words.isEmpty || words == '♪';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final style = context.select<PreferencesProvider?, AppPreferences>(
      (p) => p?.prefs ?? AppPreferences.defaults,
    );
    final id = widget.track.id;
    final generation = context.select<SpotifyProvider, int>(
      (s) => s.lyricsGenerationFor(id),
    );
    if (generation != _generation) {
      _generation = generation;
      _load();
    }
    _playing = NowPlayingSource.isPlaying(context);
    final lyrics = _lyrics;
    _words =
        lyrics != null &&
        lyrics.isSyllableSynced &&
        style.richLyricsEnabled &&
        style.lyricsKaraoke &&
        !context.tokens.powerSaving;
    _syncTicks();
    final locale = Localizations.localeOf(context).toLanguageTag();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.extra.configure(
        _lyrics,
        style,
        locale,
        query: LyricsQuery.fromTrack(widget.track),
      );
    });

    return TvZone(
      column: 1,
      priority: 10,
      onMove: _move,
      onOk: _ok,
      onMenu: widget.onMenu,
      onFocus: (focused) {
        if (!focused) _backToNow();
      },
      builder: (context, _) {
        if (lyrics == null) return const TvMessage.loading();
        if (lyrics.lines.isEmpty) {
          return Padding(
            padding: const EdgeInsets.only(right: TvMetrics.side),
            child: TvMessage(
              icon: Icons.lyrics_outlined,
              title: l10n.lyricsUnavailableTitle,
              message: l10n.lyricsUnavailableMessage,
            ),
          );
        }
        return _lines(context, lyrics, style);
      },
    );
  }

  Widget _lines(
    BuildContext context,
    SpotifyLyrics lyrics,
    AppPreferences style,
  ) {
    final size = MediaQuery.sizeOf(context).height;
    final translations = widget.extra.lines;
    final pronunciation = widget.extra.showPronunciation;
    final centered = style.lyricsAlign == LyricsAlign.center;
    return Stack(
      fit: StackFit.expand,
      children: [
        SingleChildScrollView(
          controller: _scroll,
          padding: EdgeInsets.fromLTRB(
            16,
            lyrics.isSynced ? size * 0.36 : TvMetrics.top + 40,
            TvMetrics.side,
            size * 0.5,
          ),
          child: RepaintBoundary(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, line) in lyrics.lines.indexed)
                  _TvLyricLine(
                    key: _keys[i],
                    line: line,
                    index: i,
                    synced: lyrics.isSynced,
                    blank: _blank(line),
                    translation: translations != null && i < translations.length
                        ? translations[i]
                        : '',
                    pronunciation: pronunciation ? line.pronunciation : '',
                    size: 30 * style.lyricsScale,
                    centered: centered,
                    words: _words,
                    now: _now,
                    chosen: _chosen,
                    clock: _clock,
                  ),
                if (lyrics.songwriters.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 24),
                    child: Text(
                      lyrics.songwriters.join(', '),
                      textAlign: centered ? TextAlign.center : TextAlign.start,
                      style: TextStyle(
                        fontSize: 15,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        // Lines fade out at the edges instead of being cut. Drawn over them
        // and not as a mask: that needs a picture of its own in every frame
        for (final top in const [true, false])
          Align(
            alignment: top ? Alignment.topCenter : Alignment.bottomCenter,
            child: IgnorePointer(
              child: Container(
                height: size * 0.13,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: top ? Alignment.topCenter : Alignment.bottomCenter,
                    end: top ? Alignment.bottomCenter : Alignment.topCenter,
                    colors: [
                      widget.background,
                      widget.background.withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _TvLyricLine extends StatefulWidget {
  final LyricLine line;
  final int index;
  final bool synced;
  final bool blank;
  final String translation;
  final String pronunciation;
  final double size;
  final bool centered;

  /// Words turn bright one by one.
  final bool words;
  final ValueNotifier<int> now;
  final ValueNotifier<int?> chosen;
  final ValueNotifier<int> clock;

  const _TvLyricLine({
    super.key,
    required this.line,
    required this.index,
    required this.synced,
    required this.blank,
    required this.translation,
    required this.pronunciation,
    required this.size,
    required this.centered,
    required this.words,
    required this.now,
    required this.chosen,
    required this.clock,
  });

  @override
  State<_TvLyricLine> createState() => _TvLyricLineState();
}

class _TvLyricLineState extends State<_TvLyricLine> {
  bool _sung = false;
  bool _marked = false;

  @override
  void initState() {
    super.initState();
    _read();
    widget.now.addListener(_check);
    widget.chosen.addListener(_check);
  }

  @override
  void dispose() {
    widget.now.removeListener(_check);
    widget.chosen.removeListener(_check);
    super.dispose();
  }

  void _read() {
    _sung = widget.now.value == widget.index;
    _marked = widget.chosen.value == widget.index;
  }

  void _check() {
    final sung = widget.now.value == widget.index;
    final marked = widget.chosen.value == widget.index;
    if (sung != _sung || marked != _marked) setState(_read);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final line = widget.line;
    final bright = !widget.synced || _sung;
    final full = _marked ? colors.onInverseSurface : colors.onSurface;
    final dim = _marked ? full : full.withValues(alpha: 0.4);
    final color = bright ? full : dim;
    final align = widget.centered
        ? TextAlign.center
        : line.alignment == LyricAlignment.end
        ? TextAlign.end
        : TextAlign.start;
    final style = TextStyle(
      fontSize: widget.size,
      height: 1.3,
      fontWeight: FontWeight.w700,
      color: color,
    );
    final small = TextStyle(
      fontSize: widget.size * 0.6,
      height: 1.35,
      fontWeight: FontWeight.w500,
      color: color.withValues(alpha: color.a * 0.85),
    );
    return AnimatedContainer(
      duration: TvLook.time,
      margin: const EdgeInsets.symmetric(vertical: 3),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
      decoration: BoxDecoration(
        color: _marked ? colors.inverseSurface : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.pronunciation.isNotEmpty)
            Text(widget.pronunciation, textAlign: align, style: small),
          if (widget.blank)
            Text('• • •', textAlign: align, style: style)
          else if (_sung && widget.words && line.hasWordTimings && !_marked)
            ValueListenableBuilder<int>(
              valueListenable: widget.clock,
              builder: (context, now, _) => Text.rich(
                TextSpan(
                  children: [
                    for (final word in line.wordTimings)
                      TextSpan(
                        text: word.text,
                        style: TextStyle(
                          color: word.startTimeMs <= now + 60 ? full : dim,
                        ),
                      ),
                  ],
                ),
                textAlign: align,
                style: style,
              ),
            )
          else
            Text(line.words, textAlign: align, style: style),
          if (line.backgroundText.trim().isNotEmpty)
            Text(line.backgroundText, textAlign: align, style: small),
          if (widget.translation.trim().isNotEmpty && !widget.blank)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(widget.translation, textAlign: align, style: small),
            ),
        ],
      ),
    );
  }
}

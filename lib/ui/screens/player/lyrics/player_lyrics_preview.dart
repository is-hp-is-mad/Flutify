import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../l10n/l10n.dart';
import '../../../../models/app_preferences.dart';
import '../../../../models/lyrics.dart';
import '../../../../models/lyrics_query.dart';
import '../../../../models/track.dart';
import '../../../../providers/connect_provider.dart';
import '../../../../providers/playback_provider.dart';
import '../../../../providers/preferences_provider.dart';
import '../../../../providers/spotify_provider.dart';
import '../../../../theme/flutify_tokens.dart';
import '../../../widgets/text_metrics.dart';

/// A few lines of lyrics under the artwork on the Android player screen: the
/// line being sung on top, the next ones below. Tapping it opens the lyrics
/// view, so it is always there to tap: without lyrics it says so.
///
/// Shows as many lines (up to [maxLines]) as the given height allows and takes
/// that height even before the lyrics arrive, so the artwork above never moves.
/// Create it with a key made of the track and [remote]: both are fixed for the
/// lifetime of the state.
class PlayerLyricsPreview extends StatefulWidget {
  const PlayerLyricsPreview({
    super.key,
    required this.track,
    required this.remote,
    required this.onTap,
  });

  final SpotifyTrack track;

  /// Follow the remote device's position instead of local playback.
  final bool remote;
  final VoidCallback onTap;

  static const int maxLines = 3;

  /// Inset of the text from the edges of the tappable area.
  static const double horizontalInset = 12;
  static const double _verticalInset = 6;
  static const double _lineGap = 5;
  static const double minHeight = 48;

  @override
  State<PlayerLyricsPreview> createState() => _PlayerLyricsPreviewState();
}

class _PlayerLyricsPreviewState extends State<PlayerLyricsPreview> {
  /// Same lead as the classic lyrics view: position updates come about every
  /// 200 ms, and the move to the next line takes time too.
  static const int _leadMs = 300;
  static const Duration _moveDuration = Duration(milliseconds: 420);

  late final ValueListenable<Duration> _position;

  /// Null while loading.
  SpotifyLyrics? _lyrics;

  /// Lines with words; interludes are skipped.
  List<LyricLine> _lines = const [];

  /// Index into [_lines] of the line being sung; -1 before the first one and
  /// for lyrics without timing.
  int _active = -1;

  /// The last change of [_active] was a seek: don't scroll through every line
  /// in between.
  bool _jumped = false;
  int _generation = 0;
  int _revision = 0;

  @override
  void initState() {
    super.initState();
    _position = widget.remote
        ? context.read<ConnectProvider>().position
        : context.read<PlaybackProvider>().positionNotifier;
    _position.addListener(_onPosition);
    _load();
  }

  @override
  void dispose() {
    _position.removeListener(_onPosition);
    super.dispose();
  }

  void _load() {
    final spotify = context.read<SpotifyProvider>();
    final trackId = widget.track.id;
    final revision = ++_revision;
    _generation = spotify.lyricsGenerationFor(trackId);
    final cached = spotify.cachedLyrics(trackId);
    if (cached != null) {
      _apply(cached);
      return;
    }
    unawaited(
      spotify.fetchLyrics(LyricsQuery.fromTrack(widget.track)).then((lyrics) {
        if (mounted && revision == _revision) setState(() => _apply(lyrics));
      }),
    );
  }

  void _apply(SpotifyLyrics lyrics) {
    _lyrics = lyrics;
    _lines = [
      for (final line in lyrics.lines)
        if (_hasWords(line.words)) line,
    ];
    _active = _activeAt(_position.value);
    _jumped = true;
  }

  static bool _hasWords(String words) {
    final text = words.trim();
    return text.isNotEmpty && text != '♪';
  }

  int _activeAt(Duration position) {
    if (!(_lyrics?.isSynced ?? false)) return -1;
    final remoteLead = widget.remote
        ? context.read<PreferencesProvider?>()?.prefs.remoteLyricsLeadMs ?? 0
        : 0;
    final ms = position.inMilliseconds + _leadMs + remoteLead;
    var low = 0, high = _lines.length - 1, found = -1;
    while (low <= high) {
      final middle = (low + high) >> 1;
      if (_lines[middle].startTimeMs <= ms) {
        found = middle;
        low = middle + 1;
      } else {
        high = middle - 1;
      }
    }
    return found;
  }

  void _onPosition() {
    if (!mounted || _lines.isEmpty) return;
    final next = _activeAt(_position.value);
    if (next == _active) return;
    setState(() {
      _jumped = (next - _active).abs() > 2;
      _active = next;
    });
  }

  @override
  Widget build(BuildContext context) {
    final trackId = widget.track.id;
    final generation = context.select<SpotifyProvider, int>(
      (s) => s.lyricsGenerationFor(trackId),
    );
    if (generation != _generation) {
      // Another source was picked, or better lyrics arrived in the background:
      // the old lines stay until the new ones are there
      _generation = generation;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(_load);
      });
    }
    final centered = context.select<PreferencesProvider?, bool>(
      (p) => p?.prefs.lyricsAlign == LyricsAlign.center,
    );
    final style = Theme.of(context).textTheme.bodyLarge!.copyWith(
      fontSize: 15,
      height: 1.3,
      fontWeight: FontWeight.w600,
      color: Colors.white,
    );

    return MergeSemantics(
      child: Semantics(
        button: true,
        label: context.l10n.lyricsTitle,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: widget.onTap,
            borderRadius: context.tokens.radius(14),
            mouseCursor: SystemMouseCursors.click,
            child: LayoutBuilder(
              builder: (context, box) {
                const inset = PlayerLyricsPreview._verticalInset;
                final rowHeight =
                    TextMetrics.lineHeight(context, style) +
                    PlayerLyricsPreview._lineGap;
                final count = ((box.maxHeight - 2 * inset) / rowHeight)
                    .floor()
                    .clamp(1, PlayerLyricsPreview.maxLines);
                final height = math.min(
                  box.maxHeight,
                  math.max(
                    PlayerLyricsPreview.minHeight,
                    count * rowHeight + 2 * inset,
                  ),
                );
                return SizedBox(
                  width: double.infinity,
                  height: height,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: PlayerLyricsPreview.horizontalInset,
                    ),
                    child: _lines.isEmpty
                        ? _placeholder(context, style, centered)
                        : _rows(context, style, centered, rowHeight, count),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  /// Loading, or no lyrics for this track.
  Widget _placeholder(BuildContext context, TextStyle style, bool centered) {
    final l10n = context.l10n;
    final color = Colors.white.withValues(alpha: 0.6);
    return Row(
      mainAxisAlignment: centered
          ? MainAxisAlignment.center
          : MainAxisAlignment.start,
      children: [
        Icon(Icons.lyrics_outlined, size: 18, color: color),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            _lyrics == null ? l10n.lyricsTitle : l10n.lyricsUnavailableTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style.copyWith(color: color),
          ),
        ),
      ],
    );
  }

  Widget _rows(
    BuildContext context,
    TextStyle style,
    bool centered,
    double rowHeight,
    int count,
  ) {
    // At the end of the song the last lines stay put and the highlight moves
    // down instead
    final top = _active.clamp(0, math.max(0, _lines.length - count));
    final duration = _jumped ? Duration.zero : context.motion(_moveDuration);
    return Center(
      child: SizedBox(
        height: count * rowHeight,
        child: ClipRect(
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: top.toDouble()),
            duration: duration,
            curve: Curves.easeOutCubic,
            builder: (context, scroll, _) {
              final first = math.max(0, scroll.floor());
              final last = math.min(
                _lines.length - 1,
                (scroll + count - 1).ceil(),
              );
              return Stack(
                children: [
                  for (var i = first; i <= last; i++)
                    Positioned(
                      key: ValueKey(i),
                      left: 0,
                      right: 0,
                      top: (i - scroll) * rowHeight,
                      height: rowHeight,
                      child: _row(
                        style,
                        centered,
                        i,
                        // Lines leaving at the top and entering at the bottom
                        // fade with how far they are outside
                        visibility:
                            1 -
                            math
                                .max(scroll - i, i - (scroll + count - 1))
                                .clamp(0.0, 1.0),
                        duration: duration,
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _row(
    TextStyle style,
    bool centered,
    int index, {
    required double visibility,
    required Duration duration,
  }) {
    final alpha = index == _active ? 1.0 : 0.5;
    return Align(
      alignment: centered ? Alignment.center : AlignmentDirectional.centerStart,
      child: AnimatedDefaultTextStyle(
        duration: duration,
        curve: Curves.easeOutCubic,
        style: style.copyWith(color: Colors.white.withValues(alpha: alpha)),
        child: Opacity(
          opacity: visibility,
          child: Text(
            _lines[index].words.trim(),
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    );
  }
}

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/utils/artwork_palette.dart';
import '../../../l10n/formatters.dart';
import '../../../l10n/l10n.dart';
import '../../../models/playback_state.dart';
import '../../../models/track.dart';
import '../../../providers/connect_provider.dart';
import '../../../providers/library_provider.dart';
import '../../../providers/playback_provider.dart';
import '../../../providers/preferences_provider.dart';
import '../../../theme/flutify_tokens.dart';
import '../../navigation/app_routes.dart';
import '../../screens/player/super_screen_page.dart';
import '../../screens/player/widgets/canvas_artwork.dart';
import '../../widgets/connect/connect_actions.dart';
import '../../widgets/connect/connect_device_icon.dart';
import '../../widgets/connect/now_playing_source.dart';
import '../../widgets/connect/playback_shortcuts.dart';
import '../../widgets/cover_image.dart';
import '../tv_actions.dart';
import '../tv_controls.dart';
import '../tv_menu.dart';
import '../tv_screen.dart';
import 'tv_devices_menu.dart';
import 'tv_lyrics_page.dart';
import 'tv_queue_page.dart';

/// What is playing, on the whole screen of a TV: the cover, the progress, and
/// below it everything that can be done with the song.
class TvPlayerPage extends StatefulWidget {
  const TvPlayerPage({super.key});

  static bool _open = false;

  static void open(BuildContext context) {
    if (_open) return;
    _open = true;
    final route = MaterialPageRoute<void>(
      // Going on to an artist or an album closes it, as on the phone
      settings: const RouteSettings(name: AppRoutes.fullPlayerRouteName),
      builder: (_) => const TvPlayerPage(),
    );
    unawaited(Navigator.of(context, rootNavigator: true).push(route));
    unawaited(route.popped.whenComplete(() => _open = false));
  }

  /// After starting something, unless it couldn't be started.
  static void openIfPlaying(BuildContext context) {
    final playing =
        ConnectActions.isRemoteNow(context) ||
        context.read<PlaybackProvider>().currentTrack != null;
    if (playing) open(context);
  }

  @override
  State<TvPlayerPage> createState() => _TvPlayerPageState();
}

class _TvPlayerPageState extends State<TvPlayerPage> {
  Color? _tint;
  String _tintOf = '';

  /// The moving picture of the song plays only when asked for, as on the
  /// phone.
  bool _canvas = false;

  bool get _canvasOffered =>
      !context.tokens.powerSaving &&
      (context.read<PreferencesProvider?>()?.prefs.canvasEnabled ?? false);

  void _resolveTint(String url) {
    if (url == _tintOf) return;
    _tintOf = url;
    _tint = url.isEmpty ? null : ArtworkPalette.cachedDominant(url);
    if (url.isEmpty || _tint != null) return;
    ArtworkPalette.resolveDominant(url).then((color) {
      if (mounted && _tintOf == url) setState(() => _tint = color);
    });
  }

  Future<void> _more(SpotifyTrack track) => TvActions.trackMenu(
    context,
    track,
    extra: [
      if (SuperScreenPage.available(context))
        TvMenuItem(
          'super',
          context.l10n.superScreenOpen,
          icon: Icons.fullscreen_rounded,
        ),
      if (_canvasOffered)
        TvMenuItem(
          'canvas',
          _canvas
              ? context.l10n.playerCanvasStop
              : context.l10n.playerCanvasPlay,
          icon: _canvas
              ? Icons.motion_photos_pause_rounded
              : Icons.motion_photos_on_rounded,
        ),
    ],
    onExtra: (action) => action == 'super'
        ? unawaited(SuperScreenPage.open(context, guide: false))
        : setState(() => _canvas = !_canvas),
  );

  static const double _cover = 296;

  @override
  Widget build(BuildContext context) {
    final track = NowPlayingSource.track(context);
    if (track == null) {
      return TvScreen(
        child: TvMessage(
          icon: Icons.music_off_rounded,
          title: context.l10n.playerNothingPlayingTitle,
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
    final remote = NowPlayingSource.isRemote(context);
    return TvScreen(
      tint: _tint,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          TvMetrics.side,
          TvMetrics.top + 9,
          TvMetrics.side,
          TvMetrics.bottom - 9,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Row(
                children: [
                  RepaintBoundary(
                    child: _canvas && _canvasOffered
                        ? CanvasArtwork(
                            track: track,
                            size: _cover,
                            remote: remote,
                            borderRadius: BorderRadius.circular(14),
                          )
                        : CoverImage(
                            url: track.coverUrl,
                            size: _cover,
                            borderRadius: BorderRadius.circular(14),
                          ),
                  ),
                  const SizedBox(width: 40),
                  Expanded(
                    child: _About(track: track, remote: remote),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            TvSeekBar(track: track, remote: remote, row: 1),
            const SizedBox(height: 16),
            _Buttons(
              track: track,
              remote: remote,
              onMore: () => unawaited(_more(track)),
            ),
          ],
        ),
      ),
    );
  }
}

class _About extends StatelessWidget {
  final SpotifyTrack track;
  final bool remote;

  const _About({required this.track, required this.remote});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final from = remote
        ? context.select<ConnectProvider, String>((c) => c.playerContext.name)
        : context.select<PlaybackProvider, String>(
            (p) => p.displayContext.name,
          );
    final device = remote
        ? context.select<ConnectProvider, ConnectDeviceLabel?>((c) {
            final device = c.activeDevice;
            return device == null
                ? null
                : (name: device.name, icon: connectDeviceIcon(device.type));
          })
        : null;
    final album = track.album?.name ?? '';
    final faint = TextStyle(
      fontSize: 17,
      height: 1.4,
      color: colors.onSurfaceVariant,
    );
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (from.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              from,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: faint,
            ),
          ),
        TvTitle(track.name, size: 36, maxLines: 3),
        const SizedBox(height: 10),
        Text(
          track.artistNames,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 22,
            height: 1.35,
            color: colors.onSurface.withValues(alpha: 0.85),
          ),
        ),
        if (album.isNotEmpty && album != from)
          Text(
            album,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: faint,
          ),
        if (device != null)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Row(
              children: [
                Icon(device.icon, size: 22, color: colors.primary),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    device.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: faint.copyWith(color: colors.primary),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

typedef ConnectDeviceLabel = ({String name, IconData icon});

class _Buttons extends StatelessWidget {
  final SpotifyTrack track;
  final bool remote;
  final VoidCallback onMore;

  const _Buttons({
    required this.track,
    required this.remote,
    required this.onMore,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final liked = context.select<LibraryProvider, bool>(
      (l) => l.isLiked(track.id),
    );
    final playing = NowPlayingSource.isPlaying(context);
    final (shuffle, repeat, busy) = remote
        ? context.select<ConnectProvider, (bool, SpotifyRepeatMode, bool)>(
            (c) => (
              c.player.shuffle,
              c.player.repeatTrack
                  ? SpotifyRepeatMode.track
                  : c.player.repeatContext
                  ? SpotifyRepeatMode.context
                  : SpotifyRepeatMode.off,
              false,
            ),
          )
        : context.select<PlaybackProvider, (bool, SpotifyRepeatMode, bool)>(
            (p) => (p.shuffle, p.repeatMode, p.isLoadingTrack),
          );
    final actions = PlaybackShortcuts.actions(context);
    return TvButtons(
      row: 2,
      priority: 10,
      initial: 3,
      alignment: MainAxisAlignment.center,
      buttons: [
        TvButton(
          icon: liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
          label: liked ? l10n.likeRemove : l10n.likeAdd,
          active: liked,
          iconOnly: true,
          onPressed: () => context.read<LibraryProvider>().toggleLike(track),
        ),
        TvButton(
          icon: Icons.shuffle_rounded,
          label: shuffle ? l10n.playerShuffleOff : l10n.playerShuffleOn,
          active: shuffle,
          iconOnly: true,
          onPressed: actions.shuffle,
        ),
        TvButton(
          icon: Icons.skip_previous_rounded,
          label: l10n.playerPrevious,
          iconOnly: true,
          onPressed: actions.previous,
        ),
        TvButton(
          icon: playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
          label: playing ? l10n.mediaPause : l10n.mediaPlay,
          busy: busy,
          iconOnly: true,
          large: true,
          onPressed: () => PlaybackShortcuts.togglePlayPause(context),
        ),
        TvButton(
          icon: Icons.skip_next_rounded,
          label: l10n.playerNext,
          iconOnly: true,
          onPressed: actions.next,
        ),
        TvButton(
          icon: repeat == SpotifyRepeatMode.track
              ? Icons.repeat_one_rounded
              : Icons.repeat_rounded,
          label: switch (repeat) {
            SpotifyRepeatMode.off => l10n.playerRepeatOn,
            SpotifyRepeatMode.context => l10n.playerRepeatOneOn,
            SpotifyRepeatMode.track => l10n.playerRepeatOff,
          },
          active: repeat != SpotifyRepeatMode.off,
          iconOnly: true,
          onPressed: actions.repeat,
        ),
        TvButton(
          icon: Icons.lyrics_rounded,
          label: l10n.lyricsTitle,
          iconOnly: true,
          onPressed: () => unawaited(TvLyricsPage.open(context)),
        ),
        // What another device plays next is its own business
        if (!remote)
          TvButton(
            icon: Icons.queue_music_rounded,
            label: l10n.queueTitle,
            iconOnly: true,
            onPressed: () => unawaited(TvQueuePage.open(context)),
          ),
        TvButton(
          icon: Icons.speaker_group_rounded,
          label: l10n.deviceConnectTitle,
          active: remote,
          iconOnly: true,
          onPressed: () => unawaited(showTvDevices(context)),
        ),
        TvButton(
          icon: Icons.more_horiz_rounded,
          label: l10n.tvMore,
          iconOnly: true,
          onPressed: onMore,
        ),
      ],
    );
  }
}

/// How far the song is. Left and right go back and forward in it, faster
/// while held; the song follows once the key is let go.
class TvSeekBar extends StatefulWidget {
  final SpotifyTrack track;
  final bool remote;
  final int column;
  final int row;

  const TvSeekBar({
    super.key,
    required this.track,
    required this.remote,
    this.column = 0,
    this.row = 0,
  });

  @override
  State<TvSeekBar> createState() => _TvSeekBarState();
}

class _TvSeekBarState extends State<TvSeekBar> {
  static const Duration _step = Duration(seconds: 10);

  /// Where the song should go on, until it does.
  Duration? _target;
  Timer? _commit;
  int _held = 0;

  @override
  void didUpdateWidget(TvSeekBar old) {
    super.didUpdateWidget(old);
    if (old.track.uri != widget.track.uri || old.remote != widget.remote) {
      _commit?.cancel();
      _target = null;
    }
  }

  @override
  void dispose() {
    _commit?.cancel();
    super.dispose();
  }

  ValueListenable<Duration> get _position => widget.remote
      ? context.read<ConnectProvider>().position
      : context.read<PlaybackProvider>().positionNotifier;

  Duration get _total {
    final known = widget.remote
        ? Duration.zero
        : context.read<PlaybackProvider>().duration;
    return known > Duration.zero
        ? known
        : Duration(milliseconds: widget.track.durationMs);
  }

  bool _move(AxisDirection direction, {required bool held}) {
    if (axisDirectionToAxis(direction) != Axis.horizontal) return false;
    final total = _total;
    if (total <= Duration.zero) return true;
    _held = held ? _held + 1 : 0;
    final step = _step * (_held > 24 ? 3 : 1);
    final from = _target ?? _position.value;
    var to = direction == AxisDirection.right ? from + step : from - step;
    // Not quite to the end, which would skip to the next song
    final last = total - const Duration(seconds: 2);
    if (to > last) to = last;
    if (to < Duration.zero) to = Duration.zero;
    setState(() => _target = to);
    _commit?.cancel();
    _commit = Timer(const Duration(milliseconds: 450), _seek);
    return true;
  }

  Future<void> _seek() async {
    final target = _target;
    if (target == null) return;
    if (widget.remote) {
      final connect = context.read<ConnectProvider>();
      await ConnectActions.run(
        context,
        () => connect.seekTo(target.inMilliseconds),
      );
    } else {
      await context.read<PlaybackProvider>().seekTo(target);
    }
    if (mounted && _target == target) setState(() => _target = null);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return TvZone(
      column: widget.column,
      row: widget.row,
      onMove: _move,
      onOk: () => PlaybackShortcuts.togglePlayPause(context),
      builder: (context, focused) => ValueListenableBuilder<Duration>(
        valueListenable: _position,
        builder: (context, now, _) {
          final total = _total;
          final at = _target ?? now;
          final value = total <= Duration.zero
              ? 0.0
              : (at.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);
          final time = TextStyle(
            fontSize: 16,
            height: 1.2,
            fontWeight: focused ? FontWeight.w700 : FontWeight.w500,
            fontFeatures: const [FontFeature.tabularFigures()],
            color: focused ? colors.onSurface : colors.onSurfaceVariant,
          );
          return RepaintBoundary(
            child: Row(
              children: [
                SizedBox(
                  width: 62,
                  child: Text(Formatters.formatDuration(at), style: time),
                ),
                Expanded(
                  child: SizedBox(
                    height: 28,
                    child: CustomPaint(
                      painter: _BarPainter(
                        value: value,
                        focused: focused,
                        color: focused
                            ? colors.inverseSurface
                            : colors.onSurface.withValues(alpha: 0.8),
                        rest: colors.onSurface.withValues(alpha: 0.2),
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  width: 62,
                  child: Text(
                    Formatters.formatDuration(total),
                    textAlign: TextAlign.end,
                    style: time,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _BarPainter extends CustomPainter {
  final double value;
  final bool focused;
  final Color color;
  final Color rest;

  const _BarPainter({
    required this.value,
    required this.focused,
    required this.color,
    required this.rest,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final height = focused ? 9.0 : 5.0;
    final top = (size.height - height) / 2;
    final radius = Radius.circular(height / 2);
    canvas.drawRRect(
      RRect.fromLTRBR(0, top, size.width, top + height, radius),
      Paint()..color = rest,
    );
    final x = size.width * value;
    if (x > 0) {
      canvas.drawRRect(
        RRect.fromLTRBR(0, top, x, top + height, radius),
        Paint()..color = color,
      );
    }
    if (focused) {
      canvas.drawCircle(Offset(x, size.height / 2), 12, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_BarPainter old) =>
      old.value != value ||
      old.focused != focused ||
      old.color != color ||
      old.rest != rest;
}

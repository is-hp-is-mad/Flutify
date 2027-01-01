import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../l10n/added_date_format.dart';
import '../../l10n/formatters.dart';
import '../../l10n/l10n.dart';
import '../../models/playback_context.dart';
import '../../models/track.dart';
import '../../providers/connect_provider.dart';
import '../../providers/library_provider.dart';
import '../../providers/playback_provider.dart';
import '../../theme/flutify_tokens.dart';
import '../../theme/md3e_shapes.dart';
import '../shell/shell_breakpoints.dart';
import 'connect/connect_actions.dart';
import 'connect/now_playing_source.dart';
import 'cover_image.dart';
import 'hover_builder.dart';
import 'menu/apple_more_menu_route.dart';
import 'menu/desktop_menu.dart';
import 'track_download_status.dart';
import 'track_hotkeys.dart';
import 'track_menu.dart';
import 'track_table/track_table_columns.dart';
import 'waveform_visualizer.dart';

/// A track row.
///
/// Uses `context.select` to subscribe only to "is current track / is playing
/// / is liked", so progress updates and other track changes do not rebuild
/// the whole list.
///
/// Desktop hover (Spotify desktop behavior): the index / cover becomes ▶ (⏸
/// while the current track is playing), and the unliked heart and ⋯ appear
/// only on hover; right click opens the track menu. On mobile, long press
/// opens the bottom sheet.
class TrackTile extends StatelessWidget {
  final SpotifyTrack track;
  final int? index;
  final bool showCover;
  final List<SpotifyTrack>? contextQueue;
  final PlaybackContext? playbackContext;
  final VoidCallback? onTap;

  /// Context-specific second line, e.g. album and year in an artist's catalog.
  final String? subtitle;

  /// Keep the menu discoverable in catalog lists even before pointer hover.
  final bool alwaysShowMore;

  /// Desktop table columns (playlist page): when given, artist / album / date
  /// added are shown as columns and compact view hides the cover;
  /// when null it is a plain track row (cover + title / artist on two lines).
  final TrackTableColumns? columns;

  /// Inline heart. Turned off on album pages, as in Apple Music track rows.
  final bool showLike;

  /// Inline duration. Turned off on album pages, as in Apple Music track
  /// rows.
  final bool showDuration;

  /// Thin divider at the bottom of the row: from the title's left edge to
  /// 16dp from the row's right edge, 0.5 tall.
  final bool showDivider;

  /// Max lines for the title. Album pages wrap long titles (up to 3 lines);
  /// other lists keep 1 line.
  final int titleMaxLines;

  const TrackTile({
    super.key,
    required this.track,
    this.index,
    this.showCover = true,
    this.contextQueue,
    this.playbackContext,
    this.onTap,
    this.subtitle,
    this.alwaysShowMore = false,
    this.columns,
    this.showLike = true,
    this.showDuration = true,
    this.showDivider = false,
    this.titleMaxLines = 1,
  });

  void _play(BuildContext context) {
    context.read<PlaybackProvider>().playTrack(
      track,
      contextQueue: contextQueue,
      context: playbackContext,
    );
  }

  /// Hover play button: current track → toggles play / pause (toggles the
  /// remote device in remote mode); other tracks → start playing from this
  /// one.
  void _playOrToggle(BuildContext context, bool isCurrent) {
    if (isCurrent && ConnectActions.isRemoteNow(context)) {
      final connect = context.read<ConnectProvider>();
      ConnectActions.run(context, connect.togglePlayPause);
    } else if (isCurrent) {
      context.read<PlaybackProvider>().togglePlayPause();
    } else if (onTap != null) {
      onTap!();
    } else {
      _play(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Once the menu opens the mouse leaves the row and the hover buttons
    // unmount. Later share actions / submenus must use the track row's
    // context; the button context is only used to compute the anchor
    // synchronously.
    final actionContext = context;
    final colorScheme = theme.colorScheme;
    final hoverCapable = ShellBreakpoints.isDesktop(
      MediaQuery.sizeOf(context).width,
    );

    // When controlling a remote device, highlight by the remote track (same
    // as the player bar)
    final (isCurrent, isPlaying) = NowPlayingSource.trackState(
      context,
      track.id,
    );
    final isLiked = showLike
        ? context.select<LibraryProvider, bool>((l) => l.isLiked(track.id))
        : false;
    final columns = this.columns;
    final showCover = columns != null ? !columns.compact : this.showCover;
    // Compact view with artist in its own column: the title takes one line
    final artistInline = !(columns?.artist ?? false);

    final tile = HoverBuilder(
      cursor: SystemMouseCursors.click,
      builder: (context, hovered) {
        final revealed = hovered || !hoverCapable;
        final playIcon = isPlaying
            ? Icons.pause_rounded
            : Icons.play_arrow_rounded;
        final secondary = theme.textTheme.bodySmall?.copyWith(
          color: hovered ? colorScheme.onSurface : colorScheme.onSurfaceVariant,
        );

        final row = InkWell(
          mouseCursor: SystemMouseCursors.click,
          onTap: onTap ?? () => _play(context),
          onLongPress: () => TrackMenu.show(context, track),
          onSecondaryTapUp: (details) =>
              TrackMenu.show(context, track, position: details.globalPosition),
          borderRadius: context.tokens.radius(MD3EShapes.radiusMedium),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: TrackTableColumns.horizontalPadding,
              vertical: (columns?.compact ?? false) ? 4.0 : 8.0,
            ),
            child: Row(
              children: [
                // Index / waveform / hover play button
                if (index != null && !showCover)
                  SizedBox(
                    width: 32,
                    child: Center(
                      child: hovered
                          ? _HoverPlayIcon(
                              icon: playIcon,
                              color: colorScheme.onSurface,
                              onTap: () => _playOrToggle(context, isCurrent),
                            )
                          : isCurrent
                          ? WaveformVisualizer(
                              isPlaying: isPlaying,
                              color: colorScheme.primary,
                            )
                          : Text(
                              '$index',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                    ),
                  )
                else if (showCover)
                  SizedBox(
                    width: 48,
                    height: 48,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        CoverImage(
                          url: track.coverUrl,
                          size: 48,
                          borderRadius: context.tokens.radius(8),
                        ),
                        if (isCurrent || hovered)
                          DecoratedBox(
                            decoration: BoxDecoration(
                              color: Colors.black54,
                              borderRadius: context.tokens.radius(8),
                            ),
                            child: Center(
                              child: hovered
                                  ? _HoverPlayIcon(
                                      icon: playIcon,
                                      color: Colors.white,
                                      onTap: () =>
                                          _playOrToggle(context, isCurrent),
                                    )
                                  : WaveformVisualizer(
                                      isPlaying: isPlaying,
                                      color: colorScheme.primary,
                                    ),
                            ),
                          ),
                      ],
                    ),
                  ),

                const SizedBox(width: TrackTableColumns.leadGap),

                // Title and artist (only the title line when the artist has
                // its own column)
                Expanded(
                  flex: TrackTableColumns.titleFlex,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          if (track.explicit && !artistInline)
                            const _ExplicitBadge(),
                          Flexible(
                            child: Text(
                              track.name,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w500,
                                color: isCurrent
                                    ? colorScheme.primary
                                    : colorScheme.onSurface,
                              ),
                              maxLines: titleMaxLines,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      if (artistInline) ...[
                        const SizedBox(height: 3),
                        Row(
                          children: [
                            if (track.explicit) const _ExplicitBadge(),
                            Expanded(
                              child: Text(
                                subtitle ?? track.artistNames,
                                style: secondary,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),

                if (columns != null) ...[
                  if (columns.artist)
                    _TextCell(
                      flex: TrackTableColumns.artistFlex,
                      text: track.artistNames,
                      style: secondary,
                    ),
                  if (columns.album)
                    _TextCell(
                      flex: TrackTableColumns.albumFlex,
                      text: track.album?.name ?? '',
                      style: secondary,
                      // Tapping the album name opens the album page (as in
                      // the official app)
                      onTap:
                          TrackMenu.isAvailable(
                            context,
                            track,
                            TrackAction.album,
                          )
                          ? () => TrackMenu.perform(
                              context,
                              track,
                              TrackAction.album,
                            )
                          : null,
                    ),
                  if (columns.addedAt)
                    SizedBox(
                      width: TrackTableColumns.addedAtWidth,
                      child: Text(
                        track.addedAt == null
                            ? ''
                            : AddedDateFormat.format(
                                context.l10n,
                                track.addedAt!,
                              ),
                        style: secondary,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],

                // Liked hearts are always shown; unliked ones appear only on
                // hover or on mobile (a 40dp slot is always reserved so the
                // hearts on every row line up exactly)
                if (showLike)
                  _Reveal(
                    visible: revealed,
                    fixedExtent: true,
                    idle: isLiked
                        ? Icon(
                            Icons.favorite_rounded,
                            color: colorScheme.primary,
                            size: 22,
                          )
                        : null,
                    child: IconButton(
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 40,
                        minHeight: 40,
                      ),
                      icon: Icon(
                        isLiked
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,
                        color: isLiked
                            ? colorScheme.primary
                            : colorScheme.onSurfaceVariant,
                        size: 22,
                      ),
                      tooltip: isLiked
                          ? context.l10n.likeRemove
                          : context.l10n.likeAdd,
                      onPressed: () =>
                          context.read<LibraryProvider>().toggleLike(track),
                    ),
                  ),

                if (showDuration)
                  SizedBox(
                    width:
                        TrackTableColumns.durationWidth +
                        TrackDownloadStatus.width,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        // 4dp internal right padding + 10dp gap = 14dp visual
                        // spacing, matching the gap between duration and ⋯.
                        TrackDownloadStatus(track: track, endGap: 10),
                        Flexible(
                          child: Text(
                            Formatters.formatDurationMs(track.durationMs),
                            textAlign: TextAlign.right,
                            maxLines: 1,
                            softWrap: false,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                              fontWeight: FontWeight.w500,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  SizedBox(
                    width: showLike || columns != null
                        ? TrackDownloadStatus.width
                        : null,
                    child: TrackDownloadStatus(track: track),
                  ),
                _Reveal(
                  visible: revealed || alwaysShowMore,
                  fixedExtent: true,
                  child: AppleMoreMenuSource(
                    child: Builder(
                      // Separate context: the desktop menu anchors below the
                      // button
                      builder: (buttonContext) => IconButton(
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 40,
                          minHeight: 40,
                        ),
                        icon: Icon(
                          hoverCapable
                              ? Icons.more_horiz_rounded
                              : Icons.more_vert_rounded,
                          size: 20,
                        ),
                        color: colorScheme.onSurfaceVariant,
                        tooltip: context.l10n.commonMoreOptions,
                        onPressed: () => hoverCapable
                            ? TrackMenu.show(
                                actionContext,
                                track,
                                position: DesktopMenu.anchorOf(buttonContext),
                              )
                            // Touch: a context menu morphs out of the ⋯
                            // button (anchored on the button itself)
                            : TrackMenu.show(buttonContext, track, morph: true),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
        if (!hoverCapable) return row;
        // The hovered row receives track hotkeys (Q add to queue, P add to
        // playlist...)
        return MouseRegion(
          onHover: (e) => TrackHotkeys.hover(context, track, e.position),
          onExit: (_) => TrackHotkeys.leave(context),
          child: row,
        );
      },
    );
    if (!showDivider) return tile;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        tile,
        _TrackDivider(indent: _titleIndent(coverShown: showCover)),
      ],
    );
  }

  /// Title left edge: row padding + track number or cover + gap. The divider
  /// starts here.
  double _titleIndent({required bool coverShown}) {
    final lead = coverShown
        ? TrackTableColumns.coverWidth
        : (index != null ? TrackTableColumns.indexWidth : 0);
    return TrackTableColumns.horizontalPadding +
        lead +
        TrackTableColumns.leadGap;
  }
}

/// Apple Music track divider: 0.5 tall, ending 16 from the row edge.
/// The color is the foreground at 22% opacity, which on white or black comes
/// close to `#4A3C3C43` in light mode and `#A6545458` in dark mode.
class _TrackDivider extends StatelessWidget {
  final double indent;

  const _TrackDivider({required this.indent});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(left: indent, right: 16),
      child: ColoredBox(
        color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.22),
        child: const SizedBox(width: double.infinity, height: 0.5),
      ),
    );
  }
}

/// A text column in the table (artist / album): single line with ellipsis
/// and a column gap on the right; when [onTap] is non-null it is underlined
/// on hover and tappable.
class _TextCell extends StatelessWidget {
  final int flex;
  final String text;
  final TextStyle? style;
  final VoidCallback? onTap;

  const _TextCell({
    required this.flex,
    required this.text,
    this.style,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final label = Text(
      text,
      style: style,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    final tap = onTap;
    return Expanded(
      flex: flex,
      child: Padding(
        padding: const EdgeInsets.only(right: 16),
        child: tap == null
            ? label
            : Align(
                alignment: Alignment.centerLeft,
                child: HoverBuilder(
                  cursor: SystemMouseCursors.click,
                  builder: (context, hovered) => GestureDetector(
                    onTap: tap,
                    child: Text(
                      text,
                      style: style?.copyWith(
                        decoration: hovered ? TextDecoration.underline : null,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

/// Inline buttons that appear on hover.
///
/// Performance: IconButton brings twenty-odd widgets (Tooltip / Focus / Ink /
/// Theme, etc.), and long playlists have two per row, so almost all the cost
/// of rows scrolling into view lands here. So no button is built when not
/// hovered, only a same-size placeholder ([idle] is an always-shown static
/// icon, e.g. a liked heart); the real button replaces it on hover.
/// The mouse always hovers before clicking, so the static icon need not
/// respond to taps.
///
/// [fixedExtent] (desktop): both states sit in a fixed 40×40 cell, so the
/// duration column does not jump sideways when switching.
class _Reveal extends StatelessWidget {
  static const double _extent = 40;

  final bool visible;
  final bool fixedExtent;
  final Widget? idle;
  final Widget child;

  const _Reveal({
    required this.visible,
    required this.fixedExtent,
    required this.child,
    this.idle,
  });

  @override
  Widget build(BuildContext context) {
    if (!fixedExtent) return visible ? child : const SizedBox.shrink();
    return SizedBox.square(
      dimension: _extent,
      child: visible ? child : Center(child: idle),
    );
  }
}

/// Small play button in the index / cover slot (tapping it does not trigger
/// the row's onTap).
class _HoverPlayIcon extends StatelessWidget {
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _HoverPlayIcon({
    required this.icon,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Icon(icon, color: color, size: 24),
      ),
    );
  }
}

/// The "E" explicit-content badge.
class _ExplicitBadge extends StatelessWidget {
  const _ExplicitBadge();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4.0, vertical: 1.0),
      margin: const EdgeInsets.only(right: 6.0),
      decoration: BoxDecoration(
        color: colorScheme.onSurfaceVariant.withAlpha(60),
        borderRadius: BorderRadius.circular(3.0),
      ),
      child: Text(
        'E',
        style: TextStyle(
          fontSize: 9,
          fontWeight: FontWeight.w600,
          color: colorScheme.onSurface,
        ),
      ),
    );
  }
}

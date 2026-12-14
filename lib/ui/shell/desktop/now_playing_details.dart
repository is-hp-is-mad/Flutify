import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../l10n/formatters.dart';
import '../../../l10n/l10n.dart';
import '../../../models/artist.dart';
import '../../../models/track.dart';
import '../../../providers/playback_provider.dart';
import '../../../services/spotify_api_service.dart';
import '../../navigation/app_routes.dart';
import '../../screens/player/widgets/canvas_artwork.dart';
import '../../widgets/app_button.dart';
import '../../widgets/artist_links.dart';
import '../../widgets/cover_image.dart';
import '../../widgets/player_controls.dart';
import '../shell_layout_controller.dart';
import 'panel_lyrics_card.dart';

/// Right panel "Now playing" details (when the lyrics card isn't expanded):
/// large cover → track title / artist / like → lyrics card → about the artist →
/// next up.
///
/// Artist details (avatar, follower count) are fetched on demand, once per
/// artist (the Future is memoized by id).
class NowPlayingDetails extends StatelessWidget {
  final SpotifyTrack track;

  /// Shows a remote track being controlled: lyrics scroll by the remote
  /// position, and "Next up" is hidden (that is the local queue).
  final bool remote;

  /// Height of the inline lyrics card: shows about 6-7 lines without pushing
  /// the cards below out of view.
  static const double lyricsCardHeight = 340;

  const NowPlayingDetails({
    super.key,
    required this.track,
    this.remote = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return ListView(
      // Bottom padding follows the player bar's reserved space (MediaQuery
      // bottom padding) so the last card isn't hidden by the floating capsule.
      padding: EdgeInsets.fromLTRB(
        16,
        4,
        16,
        24 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        // Large cover: square, scales with the panel width.
        AspectRatio(
          aspectRatio: 1,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withAlpha(60),
                  blurRadius: 24,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: LayoutBuilder(
              builder: (context, constraints) => CanvasArtwork(
                track: track,
                remote: remote,
                size: constraints.maxWidth,
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  InkWell(
                    mouseCursor: track.album == null
                        ? MouseCursor.defer
                        : SystemMouseCursors.click,
                    onTap: track.album == null
                        ? null
                        : () => AppRoutes.openAlbum(context, track.album!),
                    child: Text(
                      track.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  ArtistLinks(
                    artists: track.artists,
                    hoverUnderline: true,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            LikeButton(
              track: track,
              size: 22,
              inactiveColor: colorScheme.onSurfaceVariant,
            ),
          ],
        ),
        const SizedBox(height: 20),
        SizedBox(
          height: lyricsCardHeight,
          child: PanelLyricsCard(track: track, remote: remote, expanded: false),
        ),
        if (track.artists.isNotEmpty) ...[
          const SizedBox(height: 16),
          _AboutArtistCard(artist: track.artists.first),
        ],
        if (!remote) ...[const SizedBox(height: 16), const _NextUpCard()],
      ],
    );
  }
}

/// "About the artist" card: the artist image across the top + name + follower
/// count; tapping opens the artist page.
class _AboutArtistCard extends StatefulWidget {
  final SpotifyArtist artist;

  const _AboutArtistCard({required this.artist});

  @override
  State<_AboutArtistCard> createState() => _AboutArtistCardState();
}

class _AboutArtistCardState extends State<_AboutArtistCard> {
  static final Map<String, Future<SpotifyArtist>> _cache = {};

  late Future<SpotifyArtist> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  @override
  void didUpdateWidget(_AboutArtistCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.artist.id != widget.artist.id) _future = _load();
  }

  Future<SpotifyArtist> _load() {
    final id = widget.artist.id;
    final api = context.read<SpotifyApiService>();
    // Failed requests aren't cached, so switching to this artist again retries.
    return _cache[id] ??= api.getArtist(id).catchError((Object e) {
      _cache.remove(id);
      return widget.artist;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final l10n = context.l10n;

    return FutureBuilder<SpotifyArtist>(
      future: _future,
      initialData: widget.artist,
      builder: (context, snapshot) {
        final artist = snapshot.data ?? widget.artist;
        final followers = artist.followers;
        return Material(
          color: colorScheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            mouseCursor: SystemMouseCursors.click,
            onTap: () => AppRoutes.openArtist(context, artist),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Stack(
                  children: [
                    AspectRatio(
                      aspectRatio: 16 / 10,
                      child: CoverImage(
                        url: artist.avatarUrl,
                        placeholderIcon: Icons.person_rounded,
                      ),
                    ),
                    // Darken the top so the white title stays readable on any
                    // image.
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.center,
                            colors: [
                              Colors.black.withAlpha(140),
                              Colors.transparent,
                            ],
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 14,
                      top: 12,
                      child: Text(
                        l10n.shellAboutArtist,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        artist.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (followers != null && followers > 0) ...[
                        const SizedBox(height: 4),
                        Text(
                          l10n.shellMonthlyFollowers(
                            Formatters.formatCompactNumber(l10n, followers),
                          ),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// "Next up" card: the next track in the queue (the user queue first), with an
/// "Open queue" link.
class _NextUpCard extends StatelessWidget {
  const _NextUpCard();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final l10n = context.l10n;
    // Only take the first item of upcomingTracks: upNext allocates a list for
    // the whole playlist, and this runs on every notification.
    final next = context.select<PlaybackProvider, SpotifyTrack?>(
      (p) => p.upcomingTracks(1).firstOrNull,
    );
    if (next == null) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 6, 8),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.queueNextUp,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              AppButton.text(
                onPressed: () => context
                    .read<ShellLayoutController>()
                    .switchPanel(RightPanel.queue),
                child: Text(l10n.queueTitle),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              CoverImage(
                url: next.coverUrl,
                size: 44,
                borderRadius: BorderRadius.circular(6),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      next.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      next.artistNames,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
            ],
          ),
          const SizedBox(height: 6),
        ],
      ),
    );
  }
}

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/render/clip_safe_fill.dart';
import '../../../l10n/formatters.dart';
import '../../../l10n/l10n.dart';
import '../../../models/playback_context.dart';
import '../../../models/podcast.dart';
import '../../../models/track.dart';
import '../../../providers/playback_provider.dart';
import '../../../services/spotify_api_service.dart';
import '../../../theme/flutify_tokens.dart';
import '../../widgets/content_bottom_spacer.dart';
import '../../widgets/hover_builder.dart';
import 'widgets/collection_hero.dart';
import 'widgets/collection_widgets.dart';

/// Podcast show detail page: cover + publisher + description + latest
/// episode list.
///
/// Data comes from the open.spotify.com show page
/// ([SpotifyApiService.getPodcastShow]) and loads without sign-in; tapping
/// an episode plays it (see the episode branch of EmeTrackAudioSource).
class PodcastDetailScreen extends StatefulWidget {
  /// Show id (the xxx in `spotify:show:xxx`).
  final String showId;

  /// Show title / cover carried over from the card (shown before loading
  /// completes).
  final String initialTitle;
  final String initialCover;

  const PodcastDetailScreen({
    super.key,
    required this.showId,
    this.initialTitle = '',
    this.initialCover = '',
  });

  @override
  State<PodcastDetailScreen> createState() => _PodcastDetailScreenState();
}

class _PodcastDetailScreenState extends State<PodcastDetailScreen> {
  PodcastShow? _show;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  Future<void> _fetch() async {
    setState(() => _error = null);
    try {
      final show = await context.read<SpotifyApiService>().getPodcastShow(
        widget.showId,
      );
      if (mounted) setState(() => _show = show);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final show = _show;
    final title = show?.name ?? widget.initialTitle;
    final cover = show?.coverUrl ?? widget.initialCover;
    final episodes = show?.episodes ?? const <PodcastEpisode>[];
    final tracks = [for (final e in episodes) e.toTrack()];
    final playbackContext = PlaybackContext.podcast(
      title,
      uri: show?.uri ?? 'spotify:show:${widget.showId}',
    );

    return Scaffold(
      body: CollectionTintScope(
        imageUrl: cover,
        fallback: const Color(0xFF3A3A48),
        child: CustomScrollView(
          slivers: [
            CollectionHero(
              typeLabel: l10n.typePodcast,
              title: title,
              imageUrl: cover,
              meta: _PodcastMeta(show: show),
              collapsedAction: ContextPlayButton(
                tracks: tracks,
                playbackContext: playbackContext,
                size: 44,
                elevated: false,
              ),
            ),
            SliverToBoxAdapter(
              child: CollectionHeroFade(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                  child: CollectionActionRow(
                    tracks: tracks,
                    playbackContext: playbackContext,
                    leading: const [],
                  ),
                ),
              ),
            ),
            if (show == null && _error == null)
              const CollectionPlaceholder(loading: true)
            else if (_error != null)
              CollectionErrorPlaceholder(signedOut: false, onRetry: _fetch)
            else if (episodes.isEmpty)
              CollectionPlaceholder(
                message: l10n.podcastEmpty,
                icon: Icons.podcasts_rounded,
              )
            else
              SliverList.builder(
                itemCount: episodes.length,
                itemBuilder: (context, index) => _EpisodeTile(
                  episode: episodes[index],
                  queue: tracks,
                  playbackContext: playbackContext,
                ),
              ),
            const ContentBottomSpacer(),
          ],
        ),
      ),
    );
  }
}

/// Header meta info: publisher · episode count + description (one line).
class _PodcastMeta extends StatelessWidget {
  final PodcastShow? show;

  const _PodcastMeta({required this.show});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    final show = this.show;
    if (show == null) return const SizedBox.shrink();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (show.description.isNotEmpty) ...[
          Text(
            show.description,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 6),
        ],
        Row(
          children: [
            CircleAvatar(
              radius: 12,
              backgroundColor: context.tokens.accent,
              child: Icon(
                Icons.podcasts_rounded,
                color: context.tokens.onAccent,
                size: 14,
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                show.publisher,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            if (show.episodes.isNotEmpty)
              Flexible(
                child: Text(
                  ' · ${l10n.podcastEpisodeCount(show.episodes.length)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: colorScheme.onSurfaceVariant),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// Episode row: cover (with playback state overlay) + title + description +
/// "date · duration · playback progress".
class _EpisodeTile extends StatelessWidget {
  final PodcastEpisode episode;
  final List<SpotifyTrack> queue;
  final PlaybackContext playbackContext;

  const _EpisodeTile({
    required this.episode,
    required this.queue,
    required this.playbackContext,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final l10n = context.l10n;

    // Current playback state (matched by uri; episodes and tracks never
    // collide on id)
    final (isCurrent, isPlaying) = context
        .select<PlaybackProvider, (bool, bool)>(
          (p) => (
            p.currentTrack?.uri == episode.uri,
            p.currentTrack?.uri == episode.uri && p.isPlaying,
          ),
        );

    // Meta row: date · duration (· played to mm:ss / finished)
    final parts = <String>[
      if (episode.releaseDate.isNotEmpty)
        Formatters.formatReleaseDate(
          l10n,
          episode.releaseDate.split('T').first,
        ),
      if (episode.durationMs > 0)
        Formatters.formatDurationMs(episode.durationMs),
      if (episode.played)
        l10n.podcastPlayed
      else if (episode.resumeMs > 0)
        l10n.podcastResumeFrom(Formatters.formatDurationMs(episode.resumeMs)),
    ];

    return HoverBuilder(
      cursor: SystemMouseCursors.click,
      builder: (context, hovered) => GestureDetector(
        onTap: () => _play(context),
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: context.motion(const Duration(milliseconds: 150)),
          color: hovered
              ? colorScheme.surfaceContainerHighest.withAlpha(120)
              : Colors.transparent,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Cover(episode: episode, playing: isPlaying, hovered: hovered),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      episode.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: isCurrent ? context.tokens.accent : null,
                      ),
                    ),
                    if (episode.description.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        episode.description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        Icon(
                          episode.played
                              ? Icons.check_circle_rounded
                              : Icons.play_circle_outline_rounded,
                          size: 16,
                          color: episode.played
                              ? context.tokens.accent
                              : colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            parts.join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                    // Resume progress bar
                    if (!episode.played &&
                        episode.resumeMs > 0 &&
                        episode.durationMs > 0) ...[
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: LinearProgressIndicator(
                          value: (episode.resumeMs / episode.durationMs).clamp(
                            0.0,
                            1.0,
                          ),
                          minHeight: 3,
                          backgroundColor: colorScheme.surfaceContainerHighest,
                          valueColor: AlwaysStoppedAnimation(
                            context.tokens.accent,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _play(BuildContext context) {
    final playback = context.read<PlaybackProvider>();
    if (playback.currentTrack?.uri == episode.uri) {
      playback.togglePlayPause();
    } else {
      playback.playTrack(
        episode.toTrack(),
        contextQueue: queue,
        context: playbackContext,
      );
    }
  }
}

/// Episode cover: overlays a play icon on hover / while playing.
class _Cover extends StatelessWidget {
  final PodcastEpisode episode;
  final bool playing;
  final bool hovered;

  const _Cover({
    required this.episode,
    required this.playing,
    required this.hovered,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: SizedBox(
        width: 56,
        height: 56,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (episode.coverUrl.isNotEmpty)
              // Podcast covers are often ~3000px originals; decode the 56px
              // thumbnail at display size so each does not take tens of MB
              CachedNetworkImage(
                imageUrl: episode.coverUrl,
                fit: BoxFit.cover,
                memCacheWidth:
                    (56 * MediaQuery.devicePixelRatioOf(context) * 1.5 / 64)
                        .ceil() *
                    64,
              )
            else
              ColoredBox(
                color: clipSafeFill(colorScheme.surfaceContainerHigh),
                child: Icon(
                  Icons.podcasts_rounded,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            if (hovered || playing)
              ColoredBox(
                color: Colors.black.withAlpha(90),
                child: Icon(
                  playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  color: Colors.white,
                  size: 28,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

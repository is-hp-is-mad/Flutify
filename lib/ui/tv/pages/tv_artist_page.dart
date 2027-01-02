import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../l10n/formatters.dart';
import '../../../l10n/l10n.dart';
import '../../../models/album.dart';
import '../../../models/artist.dart';
import '../../../models/artist_overview.dart';
import '../../../models/playback_context.dart';
import '../../../models/share_target.dart';
import '../../../models/track.dart';
import '../../../providers/library_provider.dart';
import '../../../providers/playback_provider.dart';
import '../../../services/spotify_api_service.dart';
import '../../navigation/app_routes.dart';
import '../tv_actions.dart';
import '../tv_collection.dart';
import '../tv_controls.dart';
import '../tv_lists.dart';
import '../tv_menu.dart';
import 'tv_player_page.dart';
import 'tv_watch_feed_page.dart';

/// An artist on a TV.
class TvArtistPage extends StatefulWidget {
  final SpotifyArtist artist;

  const TvArtistPage({super.key, required this.artist});

  @override
  State<TvArtistPage> createState() => _TvArtistPageState();
}

class _TvArtistPageState extends State<TvArtistPage> {
  late SpotifyArtist _artist = widget.artist;
  List<SpotifyTrack>? _tracks;
  List<SpotifyAlbum> _albums = const [];
  ArtistOverview _overview = const ArtistOverview();
  bool _failed = false;
  List<TvShelf>? _shelves;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final api = context.read<SpotifyApiService>();
    final id = widget.artist.id;
    void got(VoidCallback change) {
      if (!mounted) return;
      setState(() {
        change();
        _shelves = null;
      });
    }

    unawaited(
      api
          .getArtistTopTracks(id)
          .then(
            (tracks) => got(() => _tracks = tracks),
            onError: (Object _) => got(() {
              _tracks = const [];
              _failed = true;
            }),
          ),
    );
    unawaited(
      api
          .getArtistAlbums(id)
          .then((a) => got(() => _albums = a), onError: (Object _) {}),
    );
    unawaited(
      api
          .getArtistOverview(id)
          .then((o) => got(() => _overview = o), onError: (Object _) {}),
    );
    if (_artist.images.isEmpty || _artist.name.isEmpty) {
      unawaited(
        api.getArtist(id).then((full) {
          if (full.id == id) got(() => _artist = full);
        }, onError: (Object _) {}),
      );
    }
  }

  void _play({SpotifyTrack? start, bool? shuffle}) {
    final tracks = _tracks;
    if (tracks == null || tracks.isEmpty) return;
    final playback = context.read<PlaybackProvider>();
    if (shuffle != null && playback.shuffle != shuffle) {
      playback.setShuffle(shuffle);
    }
    final source = PlaybackContext.artist(
      _artist.name,
      uri: _artist.contextUri,
    );
    unawaited(
      start == null
          ? playback.playContext(tracks, source)
          : playback.playTrack(start, contextQueue: tracks, context: source),
    );
    TvPlayerPage.open(context);
  }

  List<TvShelf> _buildShelves(BuildContext context) {
    final l10n = context.l10n;
    final tracks = _tracks ?? const <SpotifyTrack>[];
    final latest = _overview.latestRelease;
    final albums = _albums.isNotEmpty ? _albums : _overview.albums;
    TvCard all(VoidCallback onOpen) => TvCard(
      title: l10n.commonShowAll,
      icon: Icons.arrow_forward_rounded,
      color: const Color(0xFF3A3F47),
      onOpen: onOpen,
    );
    return [
      if (tracks.isNotEmpty)
        TvShelf(
          id: 'songs',
          title: l10n.artistPopular,
          cards: [
            for (final track in tracks)
              TvActions.track(
                context,
                track,
                onPlay: () => _play(start: track),
              ),
            all(
              () => AppRoutes.openArtistSongs(
                context,
                _artist,
                initialTracks: tracks,
              ),
            ),
          ],
        ),
      if (latest != null)
        TvShelf(
          id: 'latest',
          title: l10n.artistLatestRelease,
          cards: [TvActions.album(context, latest, year: true)],
        ),
      if (albums.isNotEmpty)
        TvShelf(
          id: 'albums',
          title: l10n.artistDiscography,
          cards: [
            for (final album in albums)
              TvActions.album(context, album, year: true),
            all(() => AppRoutes.openArtistAlbums(context, _artist)),
          ],
        ),
      if (_overview.singles.isNotEmpty)
        TvShelf(
          id: 'singles',
          title: l10n.artistSingles,
          cards: [
            for (final album in _overview.singles)
              TvActions.album(context, album, year: true),
          ],
        ),
      if (_overview.featuringPlaylists.isNotEmpty)
        TvShelf(
          id: 'featuring',
          title: l10n.artistFeaturing(_artist.name),
          cards: [
            for (final p in _overview.featuringPlaylists)
              TvActions.playlist(context, p),
          ],
        ),
      if (_overview.discoveredOnPlaylists.isNotEmpty)
        TvShelf(
          id: 'discovered',
          title: l10n.artistDiscoveredOn,
          cards: [
            for (final p in _overview.discoveredOnPlaylists)
              TvActions.playlist(context, p),
          ],
        ),
      if (_overview.relatedArtists.isNotEmpty)
        TvShelf(
          id: 'related',
          title: l10n.artistRelated,
          cards: [
            for (final a in _overview.relatedArtists)
              TvActions.artist(context, a),
          ],
        ),
    ];
  }

  Future<void> _more() async {
    final l10n = context.l10n;
    final share = ShareTarget.artist(_artist);
    final action = await showTvMenu<String>(
      context,
      title: _artist.name,
      imageUrl: _artist.avatarUrl,
      items: [
        TvMenuItem('radio', l10n.artistGoToRadio, icon: Icons.sensors_rounded),
        TvMenuItem('songs', l10n.filterSongs, icon: Icons.music_note_rounded),
        TvMenuItem('albums', l10n.filterAlbums, icon: Icons.album_rounded),
        if (_overview.biography.isNotEmpty)
          TvMenuItem(
            'about',
            l10n.artistAbout,
            icon: Icons.info_outline_rounded,
          ),
        TvMenuItem(
          'feed',
          l10n.watchFeedDiscoverTitle,
          icon: Icons.smart_display_outlined,
        ),
        if (share.isShareable)
          TvMenuItem('share', l10n.commonShare, icon: Icons.ios_share_rounded),
      ],
    );
    if (action == null || !mounted) return;
    switch (action) {
      case 'radio':
        unawaited(TvActions.artistRadio(context, _artist));
      case 'songs':
        AppRoutes.openArtistSongs(
          context,
          _artist,
          initialTracks: _tracks ?? const [],
        );
      case 'albums':
        AppRoutes.openArtistAlbums(context, _artist);
      case 'about':
        await showTvPanel<Object>(
          context,
          (context) => TvTextPanel(
            title: _artist.name,
            subtitle: _listeners(context),
            imageUrl: _artist.avatarUrl,
            text: _overview.biography,
          ),
        );
      case 'feed':
        unawaited(
          TvWatchFeedPage.open(
            context,
            'spotify:watch-feed:artist:${_artist.id}',
            title: _artist.name,
          ),
        );
      case 'share':
        await showTvShare(context, share);
    }
  }

  String _listeners(BuildContext context) {
    final count = _overview.monthlyListeners;
    return count == null
        ? ''
        : context.l10n.artistMonthlyListeners(
            Formatters.formatCompactNumber(context.l10n, count),
          );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final library = context.read<LibraryProvider>();
    final following = context.select<LibraryProvider, bool>(
      (l) => l.isFollowing(_artist.id),
    );
    final shelves = _shelves ??= _buildShelves(context);
    return TvCollection(
      imageUrl: _artist.avatarUrl,
      circular: true,
      icon: Icons.person_rounded,
      kind: l10n.typeArtist,
      title: _artist.name,
      details: [_listeners(context)],
      buttons: [
        TvButton(
          icon: Icons.play_arrow_rounded,
          label: l10n.mediaPlay,
          onPressed: () => _play(shuffle: false),
        ),
        TvButton(
          icon: Icons.shuffle_rounded,
          label: l10n.tvShufflePlay,
          onPressed: () => _play(shuffle: true),
        ),
        TvButton(
          icon: following
              ? Icons.check_circle_rounded
              : Icons.add_circle_outline_rounded,
          label: following ? l10n.artistFollowing : l10n.artistFollow,
          active: following,
          onPressed: () => library.toggleFollowArtist(_artist),
        ),
        TvButton(
          icon: Icons.more_horiz_rounded,
          label: l10n.tvMore,
          onPressed: () => unawaited(_more()),
        ),
      ],
      builder: (_, _, _) => const SizedBox.shrink(),
      onOk: (_) {},
      content: shelves.isNotEmpty
          ? TvShelves(shelves: shelves, priority: 5)
          : _tracks == null
          ? const TvMessage.loading()
          : _failed
          ? tvLoadFailed(context, () {
              setState(() {
                _failed = false;
                _tracks = null;
              });
              _load();
            })
          : TvMessage(message: l10n.artistNoPopular),
    );
  }
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../l10n/formatters.dart';
import '../../../l10n/l10n.dart';
import '../../../models/album.dart';
import '../../../models/playback_context.dart';
import '../../../models/share_target.dart';
import '../../../models/track.dart';
import '../../../providers/library_provider.dart';
import '../../../providers/playback_provider.dart';
import '../../../services/spotify_api_service.dart';
import '../../navigation/app_routes.dart';
import '../../screens/auth/login_screen.dart';
import '../tv_actions.dart';
import '../tv_collection.dart';
import '../tv_controls.dart';
import '../tv_menu.dart';
import 'tv_player_page.dart';
import 'tv_watch_feed_page.dart';

/// An album on a TV.
class TvAlbumPage extends StatefulWidget {
  final SpotifyAlbum album;

  /// The song the frame starts on.
  final SpotifyTrack? focusTrack;

  const TvAlbumPage({super.key, required this.album, this.focusTrack});

  @override
  State<TvAlbumPage> createState() => _TvAlbumPageState();
}

class _TvAlbumPageState extends State<TvAlbumPage> {
  late SpotifyAlbum _album = widget.album;
  List<SpotifyTrack>? _tracks;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    if (_album.artists.isEmpty || _album.releaseDate.isEmpty) {
      unawaited(_fillAlbum());
    }
  }

  Future<void> _load() async {
    final api = context.read<SpotifyApiService>();
    var tracks = const <SpotifyTrack>[];
    try {
      tracks = await api.getAlbumTracks(_album);
    } catch (_) {
      // Shown like an album without songs, with a way to try again
    }
    if (mounted) setState(() => _tracks = tracks);
  }

  /// Links and the discovery feed bring no more than a name.
  Future<void> _fillAlbum() async {
    try {
      final full = await context.read<SpotifyApiService>().getAlbum(_album.id);
      if (!mounted || full.id != widget.album.id) return;
      setState(
        () => _album = full.images.isNotEmpty
            ? full
            : SpotifyAlbum(
                id: full.id,
                name: full.name,
                uri: full.uri,
                albumType: full.albumType,
                releaseDate: full.releaseDate,
                totalTracks: full.totalTracks,
                images: widget.album.images,
                artists: full.artists,
              ),
      );
    } catch (_) {
      // Stays as it came
    }
  }

  void _play({SpotifyTrack? start, bool? shuffle}) {
    final tracks = _tracks;
    if (tracks == null || tracks.isEmpty) return;
    final playback = context.read<PlaybackProvider>();
    if (shuffle != null && playback.shuffle != shuffle) {
      playback.setShuffle(shuffle);
    }
    final source = PlaybackContext.album(_album.name, uri: _album.contextUri);
    unawaited(
      start == null
          ? playback.playContext(tracks, source)
          : playback.playTrack(start, contextQueue: tracks, context: source),
    );
    TvPlayerPage.open(context);
  }

  Future<void> _more() async {
    final l10n = context.l10n;
    final album = _album;
    final share = ShareTarget.album(album);
    final tracks = _tracks ?? const <SpotifyTrack>[];
    final artist = album.artists.where((a) => a.id.isNotEmpty).firstOrNull;
    final action = await showTvMenu<String>(
      context,
      title: album.name,
      subtitle: [
        if (album.releaseDate.isNotEmpty)
          Formatters.formatReleaseDate(l10n, album.releaseDate),
        if (tracks.isNotEmpty) l10n.songCount(tracks.length),
      ].join(' · '),
      imageUrl: album.coverUrl,
      items: [
        if (artist != null)
          TvMenuItem(
            'artist',
            artist.name,
            subtitle: l10n.albumMoreBy(artist.name),
            icon: Icons.person_rounded,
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
      case 'artist':
        AppRoutes.openArtist(context, artist!);
      case 'feed':
        unawaited(
          TvWatchFeedPage.open(
            context,
            'spotify:watch-feed:album:${album.id}',
            title: album.name,
          ),
        );
      case 'share':
        await showTvShare(context, share);
    }
  }

  /// By id, or by name where another region has another copy of the song.
  int _focusIndex(List<SpotifyTrack> tracks) {
    final focus = widget.focusTrack;
    if (focus == null) return 0;
    var index = tracks.indexWhere((t) => t.id == focus.id);
    if (index < 0) {
      final name = focus.name.trim().toLowerCase();
      index = tracks.indexWhere((t) => t.name.trim().toLowerCase() == name);
    }
    return index < 0 ? 0 : index;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final album = _album;
    final library = context.read<LibraryProvider>();
    final saved = context.select<LibraryProvider, bool>(
      (l) => l.isAlbumSaved(album.id),
    );
    final shuffle = context.select<PlaybackProvider, bool>((p) => p.shuffle);
    final tracks = _tracks ?? const <SpotifyTrack>[];
    final length = tracks.fold<int>(0, (sum, t) => sum + t.durationMs);
    final signedOut = !context.read<SpotifyApiService>().isConfigured;
    return TvCollection(
      imageUrl: album.coverUrl,
      icon: Icons.album_rounded,
      kind: l10n.albumType(album),
      title: album.name,
      details: [
        album.artistNames,
        [
          if (album.releaseYear.isNotEmpty) album.releaseYear,
          if (tracks.isNotEmpty)
            l10n.countAndDuration(
              l10n.songCount(tracks.length),
              Formatters.formatLongDuration(l10n, length),
            ),
        ].join(' · '),
      ],
      buttons: [
        TvButton(
          icon: Icons.play_arrow_rounded,
          label: l10n.mediaPlay,
          onPressed: () => _play(shuffle: false),
        ),
        TvButton(
          icon: Icons.shuffle_rounded,
          label: l10n.tvShufflePlay,
          active: shuffle,
          onPressed: () => _play(shuffle: true),
        ),
        TvButton(
          icon: saved
              ? Icons.check_circle_rounded
              : Icons.add_circle_outline_rounded,
          label: saved ? l10n.tvSaved : l10n.libraryAdd,
          active: saved,
          onPressed: () => library.toggleAlbumSaved(album),
        ),
        TvButton(
          icon: Icons.more_horiz_rounded,
          label: l10n.tvMore,
          onPressed: () => unawaited(_more()),
        ),
      ],
      listFirst: widget.focusTrack != null,
      initial: _focusIndex(tracks),
      count: tracks.length,
      hint: l10n.tvHoldForMore,
      placeholder: _tracks == null
          ? const TvMessage.loading()
          : TvMessage(
              icon: Icons.album_rounded,
              message: signedOut
                  ? l10n.detailSignInRequired
                  : l10n.albumNoTracks,
              buttons: [
                TvButton(
                  icon: signedOut ? Icons.login_rounded : Icons.refresh_rounded,
                  label: signedOut ? l10n.shellSignIn : l10n.commonRetry,
                  onPressed: () async {
                    if (signedOut && !await LoginScreen.open(context)) return;
                    if (!mounted) return;
                    setState(() => _tracks = null);
                    unawaited(_load());
                  },
                ),
              ],
            ),
      builder: (context, i, selected) => TvTrackRow(
        track: tracks[i],
        index: i + 1,
        selected: selected,
        showCover: false,
      ),
      onOk: (i) => _play(start: tracks[i]),
      onMenu: (i) =>
          unawaited(TvActions.trackMenu(context, tracks[i], hideAlbum: true)),
    );
  }
}

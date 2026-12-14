import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../l10n/l10n.dart';
import '../../../models/home_feed.dart';
import '../../../models/playback_context.dart';
import '../../../models/track.dart';
import '../../../providers/library_provider.dart';
import '../../../providers/playback_provider.dart';
import '../../../providers/preferences_provider.dart';
import '../../../services/spotify_api_service.dart';
import '../../navigation/app_routes.dart';
import '../../widgets/toast/app_toast.dart';
import '../../widgets/track_table/track_sort.dart';

/// Taps and playback for home items (cards / shortcuts / recommendation
/// feed).
///
/// - Tap: opens the matching detail page; a podcast opens its show page, an
///   episode opens its show (resolving through the episode page first when
///   the show URI is missing);
/// - Play button: fetches the tracks first, then plays the whole thing;
///   playlists / Liked Songs play in the sort the user picked on the playlist
///   page; when tracks cannot be fetched (not signed in / network failure),
///   falls back to opening the detail page, which explains why.
class HomeItemActions {
  HomeItemActions._();

  static void open(BuildContext context, HomeItem item) {
    switch (item.kind) {
      case HomeItemKind.likedSongs:
        AppRoutes.openPlaylist(
          context,
          context.read<LibraryProvider>().likedSongsPlaylist,
        );
      case HomeItemKind.playlist:
        AppRoutes.openPlaylist(context, item.playlist!);
      case HomeItemKind.album:
        AppRoutes.openAlbum(context, item.album!);
      case HomeItemKind.artist:
        AppRoutes.openArtist(context, item.artist!);
      case HomeItemKind.podcast:
        AppRoutes.openPodcast(
          context,
          item.uri,
          initialTitle: item.title,
          initialCover: item.imageUrl,
        );
      case HomeItemKind.episode:
        _openEpisode(context, item);
    }
  }

  /// Episode -> its show page. Opens directly when home parsing already
  /// carries the show URI; otherwise fetches the episode page to resolve it
  /// first.
  static void _openEpisode(BuildContext context, HomeItem item) {
    if (item.parentUri.isNotEmpty) {
      AppRoutes.openPodcast(
        context,
        item.parentUri,
        initialCover: item.imageUrl,
      );
      return;
    }
    final api = context.read<SpotifyApiService>();
    final episodeId = item.uri.startsWith('spotify:episode:')
        ? item.uri.substring(16)
        : item.uri;
    api
        .getPodcastEpisode(episodeId)
        .then((episode) {
          if (context.mounted && episode.showUri.isNotEmpty) {
            AppRoutes.openPodcast(
              context,
              episode.showUri,
              initialTitle: episode.showName,
              initialCover: episode.coverUrl,
            );
          }
        })
        .catchError((Object _) {
          if (context.mounted) {
            AppToast.show(
              context,
              context.l10n.detailLoadFailed,
              icon: Icons.podcasts_rounded,
              tone: ToastTone.warning,
            );
          }
        });
  }

  /// Whether the card shows a play button (podcasts / episodes have no
  /// prefetchable track queue, so it is hidden).
  static bool canPlay(HomeItem item) =>
      item.kind != HomeItemKind.podcast && item.kind != HomeItemKind.episode;

  static Future<void> play(BuildContext context, HomeItem item) async {
    final api = context.read<SpotifyApiService>();
    final playback = context.read<PlaybackProvider>();
    final library = context.read<LibraryProvider>();
    final prefs = context.read<PreferencesProvider?>();

    // Liked Songs come from the library: if the library is refreshing from
    // the account, wait for it to finish so playback does not use the old
    // pre-refresh list (the cache is used as usual on failure). Playlists
    // are fetched from the server on the spot, so they are already current.
    if (item.kind == HomeItemKind.likedSongs) {
      await library.whenLoaded();
      if (!context.mounted) return;
    }

    final (
      List<SpotifyTrack> tracks,
      PlaybackContext playContext,
    ) = switch (item.kind) {
      HomeItemKind.likedSongs => (
        library.likedTracks,
        PlaybackContext.collection(
          context.l10n.likedSongs,
          uri: LibraryProvider.likedSongsUri,
        ),
      ),
      HomeItemKind.playlist => (
        await _guard(
          () async => (await api.getPlaylist(item.playlist!.id)).tracks,
        ),
        PlaybackContext.playlist(item.title, uri: item.uri),
      ),
      HomeItemKind.album => (
        await _guard(() => api.getAlbumTracks(item.album!)),
        PlaybackContext.album(item.title, uri: item.uri),
      ),
      HomeItemKind.artist => (
        await _guard(() => api.getArtistTopTracks(item.artist!.id)),
        PlaybackContext.artist(item.title, uri: item.uri),
      ),
      HomeItemKind.podcast ||
      HomeItemKind.episode => (const <SpotifyTrack>[], PlaybackContext.none),
    };

    if (!context.mounted) return;
    if (tracks.isEmpty) {
      open(context, item);
      return;
    }
    // Playlists / Liked Songs: play in the sort the user saved on the
    // playlist page (same as tapping play inside the playlist page)
    final playlistId = switch (item.kind) {
      HomeItemKind.likedSongs => LibraryProvider.likedSongsId,
      HomeItemKind.playlist => item.playlist!.id,
      _ => null,
    };
    final sort = playlistId == null
        ? TrackSort.custom
        : TrackSort.decode(
            prefs?.prefs.playlistTrackSorts[playlistId],
          ).availableFor(tracks);
    await playback.playContext(
      sort.apply(tracks),
      sort.mark(playContext, tracks),
    );
  }

  static Future<List<SpotifyTrack>> _guard(
    Future<List<SpotifyTrack>> Function() load,
  ) async {
    try {
      return await load();
    } catch (_) {
      return const [];
    }
  }
}

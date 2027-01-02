import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/utils/qr_code.dart';
import '../../l10n/l10n.dart';
import '../../models/album.dart';
import '../../models/artist.dart';
import '../../models/editable_playlist.dart';
import '../../models/home_feed.dart';
import '../../models/playlist.dart';
import '../../models/podcast.dart';
import '../../models/share_target.dart';
import '../../models/track.dart';
import '../../models/track_credits.dart';
import '../../providers/library_provider.dart';
import '../../providers/playback_provider.dart';
import '../../providers/sleep_timer_provider.dart';
import '../../services/spotify_api_service.dart';
import '../navigation/app_routes.dart';
import '../screens/home/home_item_actions.dart';
import '../widgets/sleep_timer/sleep_timer_menu.dart';
import '../widgets/toast/app_toast.dart';
import '../widgets/track_actions/artist_radio.dart';
import '../widgets/track_menu.dart';
import 'pages/tv_player_page.dart';
import 'tv_controls.dart';
import 'tv_menu.dart';

/// What can be done with the things shown on a TV. The same as on the phone,
/// with menus made for the remote control.
abstract final class TvActions {
  // ---------------------------------------------------------------------------
  // Cards
  // ---------------------------------------------------------------------------

  static TvCard homeItem(BuildContext context, HomeItem item) => TvCard(
    title: item.kind == HomeItemKind.likedSongs
        ? context.l10n.likedSongs
        : item.title,
    subtitle: item.subtitle.isNotEmpty ? item.subtitle : item.reason,
    imageUrl: item.imageUrl,
    circular: item.isCircular,
    icon: switch (item.kind) {
      HomeItemKind.likedSongs => Icons.favorite_rounded,
      HomeItemKind.artist => Icons.person_rounded,
      HomeItemKind.podcast || HomeItemKind.episode => Icons.podcasts_rounded,
      HomeItemKind.album => Icons.album_rounded,
      HomeItemKind.playlist => Icons.queue_music_rounded,
    },
    color: item.kind == HomeItemKind.likedSongs ? likedColor : null,
    onOpen: () => HomeItemActions.open(context, item),
    onMenu: () => unawaited(homeItemMenu(context, item)),
  );

  static const Color likedColor = Color(0xFF5B3FD6);

  static TvCard playlist(BuildContext context, SpotifyPlaylist playlist) =>
      TvCard(
        title: playlist.name,
        subtitle: playlist.ownerName,
        imageUrl: playlist.coverUrl,
        icon: Icons.queue_music_rounded,
        onOpen: () => AppRoutes.openPlaylist(context, playlist),
        onMenu: () => unawaited(
          homeItemMenu(
            context,
            HomeItem(
              kind: HomeItemKind.playlist,
              uri: playlist.contextUri,
              title: playlist.name,
              images: playlist.images,
              playlist: playlist,
            ),
          ),
        ),
      );

  static TvCard album(
    BuildContext context,
    SpotifyAlbum album, {
    bool year = false,
  }) => TvCard(
    title: album.name,
    subtitle: year && album.releaseYear.isNotEmpty
        ? context.l10n.subtitleJoin(
            album.releaseYear,
            context.l10n.albumType(album),
          )
        : album.artistNames,
    imageUrl: album.coverUrl,
    icon: Icons.album_rounded,
    onOpen: () => AppRoutes.openAlbum(context, album),
    onMenu: () => unawaited(
      homeItemMenu(
        context,
        HomeItem(
          kind: HomeItemKind.album,
          uri: album.contextUri,
          title: album.name,
          images: album.images,
          album: album,
        ),
      ),
    ),
  );

  static TvCard artist(BuildContext context, SpotifyArtist artist) => TvCard(
    title: artist.name,
    subtitle: context.l10n.typeArtist,
    imageUrl: artist.avatarUrl,
    circular: true,
    icon: Icons.person_rounded,
    onOpen: () => AppRoutes.openArtist(context, artist),
    onMenu: () => unawaited(
      homeItemMenu(
        context,
        HomeItem(
          kind: HomeItemKind.artist,
          uri: artist.contextUri,
          title: artist.name,
          images: artist.images,
          artist: artist,
        ),
      ),
    ),
  );

  static TvCard podcast(BuildContext context, PodcastShow show) => TvCard(
    title: show.name,
    subtitle: show.publisher,
    imageUrl: show.coverUrl,
    icon: Icons.podcasts_rounded,
    onOpen: () => AppRoutes.openPodcast(
      context,
      show.uri,
      initialTitle: show.name,
      initialCover: show.coverUrl,
    ),
  );

  /// A song as a card. [onPlay] plays it with what belongs to it.
  static TvCard track(
    BuildContext context,
    SpotifyTrack track, {
    required VoidCallback onPlay,
  }) => TvCard(
    title: track.name,
    subtitle: track.artistNames,
    imageUrl: track.coverUrl,
    onOpen: onPlay,
    onMenu: () => unawaited(trackMenu(context, track)),
  );

  /// Held down on a card: play, or keep in the library, without opening it.
  static Future<void> homeItemMenu(BuildContext context, HomeItem item) async {
    final l10n = context.l10n;
    final library = context.read<LibraryProvider>();
    final saved = switch (item.kind) {
      HomeItemKind.playlist => library.isPlaylistSaved(item.playlist!.id),
      HomeItemKind.album => library.isAlbumSaved(item.album!.id),
      HomeItemKind.artist => library.isFollowing(item.artist!.id),
      _ => null,
    };
    final share = switch (item.kind) {
      HomeItemKind.playlist => ShareTarget.playlist(item.playlist!),
      HomeItemKind.album => ShareTarget.album(item.album!),
      HomeItemKind.artist => ShareTarget.artist(item.artist!),
      _ => null,
    };
    final action = await showTvMenu<String>(
      context,
      title: item.kind == HomeItemKind.likedSongs
          ? l10n.likedSongs
          : item.title,
      imageUrl: item.imageUrl.isEmpty ? null : item.imageUrl,
      items: [
        if (HomeItemActions.canPlay(item))
          TvMenuItem('play', l10n.mediaPlay, icon: Icons.play_arrow_rounded),
        TvMenuItem('open', l10n.tvOpen, icon: Icons.open_in_full_rounded),
        if (saved != null)
          TvMenuItem(
            'save',
            switch ((item.kind, saved)) {
              (HomeItemKind.artist, false) => l10n.artistFollow,
              (HomeItemKind.artist, true) => l10n.tvUnfollow,
              (_, false) => l10n.libraryAdd,
              (_, true) => l10n.libraryRemove,
            },
            icon: saved
                ? Icons.remove_circle_outline_rounded
                : Icons.add_circle_outline_rounded,
          ),
        if (share != null && share.isShareable)
          TvMenuItem('share', l10n.commonShare, icon: Icons.ios_share_rounded),
      ],
    );
    if (action == null || !context.mounted) return;
    switch (action) {
      case 'play':
        await HomeItemActions.play(context, item);
        if (context.mounted) TvPlayerPage.openIfPlaying(context);
      case 'open':
        HomeItemActions.open(context, item);
      case 'save':
        switch (item.kind) {
          case HomeItemKind.playlist:
            library.togglePlaylistSaved(item.playlist!);
          case HomeItemKind.album:
            library.toggleAlbumSaved(item.album!);
          case HomeItemKind.artist:
            library.toggleFollowArtist(item.artist!);
          default:
        }
      case 'share':
        await showTvShare(context, share!);
    }
  }

  // ---------------------------------------------------------------------------
  // Songs
  // ---------------------------------------------------------------------------

  /// The menu of a song. [extra] are lines of the page it is on, [onExtra]
  /// gets the chosen one.
  static Future<void> trackMenu(
    BuildContext context,
    SpotifyTrack track, {
    List<TvMenuItem<Object>> extra = const [],
    ValueChanged<Object>? onExtra,
    bool hideAlbum = false,
  }) async {
    final l10n = context.l10n;
    final liked = context.read<LibraryProvider>().isLiked(track.id);
    final timer = context.read<SleepTimerProvider?>();
    final credits = track.id.isNotEmpty && !track.uri.contains(':episode:');
    bool has(TrackAction a) => TrackMenu.isAvailable(context, track, a);

    final action = await showTvMenu<Object>(
      context,
      title: track.name,
      subtitle: track.artistNames,
      imageUrl: track.coverUrl,
      items: [
        ...extra,
        TvMenuItem(
          TrackAction.like,
          liked ? l10n.likeRemove : l10n.likeAdd,
          icon: liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
        ),
        TvMenuItem(
          _next,
          l10n.toastPlayNext,
          icon: Icons.playlist_play_rounded,
        ),
        TvMenuItem(
          TrackAction.queue,
          l10n.trackAddToQueue,
          icon: Icons.queue_music_rounded,
        ),
        TvMenuItem(
          TrackAction.addToPlaylist,
          l10n.trackAddToPlaylist,
          icon: Icons.playlist_add_rounded,
        ),
        if (track.artists.any((a) => a.id.isNotEmpty))
          TvMenuItem(
            TrackAction.artist,
            l10n.trackGoToArtist(track.artists.length),
            icon: Icons.person_rounded,
          ),
        if (!hideAlbum && has(TrackAction.album))
          TvMenuItem(
            TrackAction.album,
            l10n.trackGoToAlbum,
            icon: Icons.album_rounded,
          ),
        if (credits) ...[
          TvMenuItem(
            TrackAction.radio,
            l10n.trackGoToRadio,
            icon: Icons.sensors_rounded,
          ),
          TvMenuItem(
            TrackAction.credits,
            l10n.trackViewCredits,
            icon: Icons.groups_rounded,
          ),
        ],
        if (timer != null)
          TvMenuItem(
            TrackAction.sleepTimer,
            l10n.sleepTimer,
            icon: timer.active ? Icons.bedtime_rounded : Icons.bedtime_outlined,
          ),
        if (has(TrackAction.download))
          TvMenuItem(
            TrackAction.download,
            l10n.tvDownloadSong,
            icon: Icons.download_rounded,
          ),
        if (has(TrackAction.share))
          TvMenuItem(
            TrackAction.share,
            l10n.commonShare,
            icon: Icons.ios_share_rounded,
          ),
      ],
    );
    if (action == null || !context.mounted) return;
    switch (action) {
      case _next:
        context.read<PlaybackProvider>().playNext(track);
        AppToast.show(
          context,
          l10n.toastPlayNext,
          icon: Icons.playlist_play_rounded,
          tone: ToastTone.success,
        );
      case TrackAction.addToPlaylist:
        await addToPlaylist(context, track);
      case TrackAction.artist:
        await openArtistOf(context, track);
      case TrackAction.sleepTimer:
        await sleepTimer(context);
      case TrackAction.share:
        await showTvShare(context, ShareTarget.track(track));
      case TrackAction.credits:
        await showCredits(context, track);
      case TrackAction():
        await TrackMenu.perform(context, track, action);
      default:
        onExtra?.call(action);
    }
  }

  static const Object _next = 'next';

  static Future<void> openArtistOf(
    BuildContext context,
    SpotifyTrack track,
  ) async {
    final artists = [
      for (final a in track.artists)
        if (a.id.isNotEmpty) a,
    ];
    if (artists.isEmpty) return;
    final artist = artists.length == 1
        ? artists.first
        : await showTvMenu<SpotifyArtist>(
            context,
            title: context.l10n.trackGoToArtist(artists.length),
            items: [
              for (final a in artists)
                TvMenuItem(a, a.name, icon: Icons.person_rounded),
            ],
          );
    if (artist != null && context.mounted) {
      AppRoutes.openArtist(context, artist);
    }
  }

  static Future<void> addToPlaylist(
    BuildContext context,
    SpotifyTrack track,
  ) async {
    final l10n = context.l10n;
    final library = context.read<LibraryProvider>();
    final picked = await showTvMenu<Object>(
      context,
      title: l10n.trackAddToPlaylist,
      subtitle: track.name,
      imageUrl: track.coverUrl,
      items: [
        TvMenuItem('new', l10n.trackNewPlaylist, icon: Icons.add_rounded),
        for (final playlist in library.ownPlaylists)
          TvMenuItem(
            playlist,
            playlist.name,
            icon: Icons.queue_music_rounded,
            selected: playlist.tracks.any((t) => t.id == track.id),
          ),
      ],
      // Which ones of the account can be changed only the server knows
      more: library
          .editablePlaylistsFor(track)
          .then(
            (lists) => [
              for (final playlist in lists)
                TvMenuItem<Object>(
                  playlist,
                  playlist.name,
                  icon: Icons.queue_music_rounded,
                  selected: playlist.containsTrack,
                ),
            ],
          ),
    );
    if (picked == null || !context.mounted) return;
    if (picked is EditablePlaylist) {
      await TrackMenu.addToAccountPlaylist(context, library, picked, track);
      return;
    }
    var target = picked is SpotifyPlaylist ? picked : null;
    if (target == null) {
      target = await createPlaylist(context);
      if (target == null || !context.mounted) return;
    }
    final added = library.addTrackToPlaylist(target.id, track);
    AppToast.show(
      context,
      added ? l10n.toastAddedTo(target.name) : l10n.toastAlreadyIn(target.name),
      icon: added
          ? Icons.playlist_add_check_rounded
          : Icons.playlist_play_rounded,
      tone: ToastTone.success,
    );
  }

  /// A new playlist, or null when it got no name.
  static Future<SpotifyPlaylist?> createPlaylist(BuildContext context) async {
    final library = context.read<LibraryProvider>();
    final l10n = context.l10n;
    final name = await showTvTextPrompt(
      context,
      title: l10n.createPlaylistTitle,
      hint: l10n.createPlaylistHint,
      initial: l10n.libraryNewPlaylistName(library.ownPlaylists.length + 1),
    );
    if (name == null || name.isEmpty) return null;
    return library.createPlaylist(name);
  }

  static Future<void> sleepTimer(BuildContext context) async {
    final timer = context.read<SleepTimerProvider?>();
    if (timer == null) return;
    final l10n = context.l10n;
    final picked = await showTvMenu<Object>(
      context,
      title: l10n.sleepTimer,
      subtitle: SleepTimerMenu.statusLabel(l10n, timer) ?? '',
      items: [
        for (final preset in SleepTimerPreset.values)
          TvMenuItem(
            preset,
            SleepTimerMenu.presetLabel(l10n, preset),
            selected: timer.preset == preset,
          ),
        if (timer.active)
          TvMenuItem('off', l10n.sleepTimerOff, icon: Icons.timer_off_outlined),
      ],
    );
    if (picked == null || !context.mounted) return;
    if (picked is SleepTimerPreset) {
      timer.start(picked);
      AppToast.show(
        context,
        l10n.toastSleepTimerSet(SleepTimerMenu.presetLabel(l10n, picked)),
        icon: Icons.bedtime_rounded,
        tone: ToastTone.success,
      );
    } else {
      timer.cancel();
      AppToast.show(
        context,
        l10n.toastSleepTimerOff,
        icon: Icons.bedtime_off_rounded,
      );
    }
  }

  /// Who made the song; OK on a name opens that artist.
  static Future<void> showCredits(
    BuildContext context,
    SpotifyTrack track,
  ) async {
    final l10n = context.l10n;
    final api = context.read<SpotifyApiService>();
    final person = await showTvMenu<CreditPerson>(
      context,
      title: l10n.creditsTitle,
      subtitle: track.name,
      imageUrl: track.coverUrl,
      items: const [],
      emptyMessage: l10n.creditsEmpty,
      failedMessage: l10n.creditsFailed,
      more: api
          .getTrackCredits(track.id)
          .then(
            (credits) => [
              for (final group in credits.groups)
                for (final person in group.people)
                  TvMenuItem(
                    person,
                    person.name,
                    subtitle: person.roles.isEmpty
                        ? group.name
                        : person.roles.join(', '),
                    icon: person.hasArtistPage
                        ? Icons.person_rounded
                        : Icons.person_outline_rounded,
                  ),
            ],
          ),
    );
    if (person != null && person.hasArtistPage && context.mounted) {
      AppRoutes.openArtist(
        context,
        SpotifyArtist(id: person.artistId, name: person.name),
      );
    }
  }

  static Future<void> artistRadio(BuildContext context, SpotifyArtist artist) =>
      ArtistRadio.open(context, artist);
}

/// Sharing from a TV: a code for the phone, which has the apps to send it on.
Future<void> showTvShare(BuildContext context, ShareTarget target) =>
    showTvPanel<Object>(context, (context) {
      final code = QrCode.encode(target.webUrl);
      return Column(
        children: [
          TvPanelHeader(
            title: target.title,
            subtitle: target.subtitle,
            imageUrl: target.imageUrl,
          ),
          const SizedBox(height: 12),
          if (code != null) TvQrCode(code: code, size: 236),
          Padding(
            padding: const EdgeInsets.fromLTRB(28, 20, 28, 20),
            child: Text(
              context.l10n.tvShareHint,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 17,
                height: 1.4,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ),
          TvButtons(
            buttons: [
              TvButton(
                icon: Icons.check_rounded,
                label: context.l10n.commonDone,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ],
      );
    });

/// Black on white in every theme, or cameras miss it.
class TvQrCode extends StatelessWidget {
  final QrCode code;
  final double size;

  const TvQrCode({super.key, required this.code, required this.size});

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    padding: EdgeInsets.all(size / 12),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
    ),
    child: CustomPaint(painter: _QrPainter(code)),
  );
}

class _QrPainter extends CustomPainter {
  final QrCode code;

  const _QrPainter(this.code);

  @override
  void paint(Canvas canvas, Size size) {
    // Without anti-aliasing there are no lines between the modules
    final paint = Paint()
      ..color = Colors.black
      ..isAntiAlias = false;
    final module = size.width / code.size;
    for (var row = 0; row < code.size; row++) {
      for (var column = 0; column < code.size; column++) {
        if (!code.isDark(row, column)) continue;
        canvas.drawRect(
          Rect.fromLTWH(column * module, row * module, module, module),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter old) => !identical(old.code, code);
}

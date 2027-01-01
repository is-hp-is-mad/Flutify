import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/platform/tv_mode.dart';
import '../../l10n/l10n.dart';
import '../../models/editable_playlist.dart';
import '../../models/share_target.dart';
import '../../models/track.dart';
import '../../providers/library_provider.dart';
import '../../providers/playback_provider.dart';
import '../../providers/sleep_timer_provider.dart';
import '../../theme/flutify_tokens.dart';
import '../navigation/app_routes.dart';
import '../shell/shell_breakpoints.dart';
import 'cover_image.dart';
import 'create_playlist_dialog.dart';
import 'keyboard_shortcuts.dart';
import 'menu/apple_more_menu_route.dart';
import 'menu/desktop_menu.dart';
import 'menu/menu_line.dart';
import 'menu/mobile_menu.dart';
import 'share/share_sheet.dart';
import 'sleep_timer/sleep_timer_menu.dart';
import 'toast/app_toast.dart';
import 'track_actions/song_radio.dart';
import 'track_actions/track_credits_view.dart';
import 'track_actions/track_download_dialog.dart';
import 'track_options_sheet.dart';

/// Track actions (shared by menu items and hover hotkeys).
enum TrackAction {
  addToPlaylist(SingleActivator(LogicalKeyboardKey.keyP), 'P'),
  like(
    SingleActivator(LogicalKeyboardKey.keyB, alt: true, shift: true),
    'Alt+Shift+B',
  ),
  queue(SingleActivator(LogicalKeyboardKey.keyQ), 'Q'),
  sleepTimer(null, null),
  artist(SingleActivator(LogicalKeyboardKey.keyA, alt: true), 'Alt+A'),
  album(SingleActivator(LogicalKeyboardKey.keyA), 'A'),
  radio(SingleActivator(LogicalKeyboardKey.keyR), 'R'),
  credits(null, null),
  download(null, null),
  share(SingleActivator(LogicalKeyboardKey.keyS), 'S');

  /// Hotkey while hovering a track row; null for none.
  final SingleActivator? activator;

  /// Shortcut hint on the right of the menu.
  final String? hint;

  const TrackAction(this.activator, this.hint);
}

/// Single entry point for track actions.
///
/// - Desktop: opens a menu at the mouse position (right click) or below the
///   button (⋯), as in the Spotify desktop app; `加入歌单`, `睡眠定时器` and
///   `前往艺人（多位）` open submenus at the same spot; menu items show their
///   hotkeys on the right (press the key while hovering a track row, see
///   [TrackHotkeys]);
/// - Mobile: the bottom action sheet [TrackOptionsSheet].
class TrackMenu {
  TrackMenu._();

  /// [position] is global; when null, opens at the bottom-left corner of the
  /// widget for [context] (for button triggers).
  ///
  /// When [morph] is true (the ⋯ button), at phone widths an Apple Music
  /// style context menu ([AppleMoreMenu]) morphs out of the button, and
  /// `加入歌单` / `前往艺人（多位）` switch to a second level within the same
  /// menu.
  static Future<void> show(
    BuildContext context,
    SpotifyTrack track, {
    Offset? position,
    VoidCallback? onConnect,
    bool morph = false,
  }) {
    if (morph &&
        !ShellBreakpoints.isDesktop(MediaQuery.sizeOf(context).width)) {
      return _showMorph(context, track, onConnect);
    }
    // Soft-glass theme: all sizes use the floating jelly menu (quick actions
    // on top + large grouped menu items)
    if (context.tokens.hyperMaterial) {
      return _showMobile(
        context,
        track,
        position ?? DesktopMenu.anchorOf(context),
        onConnect,
      );
    }
    if (!GlassMenuScope.of(context) &&
        !ShellBreakpoints.isDesktop(MediaQuery.sizeOf(context).width)) {
      return TrackOptionsSheet.show(context, track);
    }
    return _showDesktop(
      context,
      track,
      position ?? DesktopMenu.anchorOf(context),
      onConnect,
    );
  }

  static void _toast(BuildContext context, String message, IconData icon) {
    if (!context.mounted) return;
    AppToast.show(context, message, icon: icon, tone: ToastTone.success);
  }

  /// Actions available in the current context (the menu and hotkeys share
  /// the same check).
  static bool isAvailable(
    BuildContext context,
    SpotifyTrack track,
    TrackAction action,
  ) => switch (action) {
    TrackAction.artist =>
      track.artists.isNotEmpty && !TrackMenuScope.hidesNavigation(context),
    TrackAction.album =>
      track.album != null &&
          track.album!.id.isNotEmpty &&
          !TrackMenuScope.hidesNavigation(context),
    TrackAction.share => ShareTarget.track(track).isShareable,
    TrackAction.download => TrackDownloadDialog.isAvailable(context, track),
    TrackAction.sleepTimer => context.read<SleepTimerProvider?>() != null,
    _ => true,
  };

  static Future<void> _showDesktop(
    BuildContext context,
    SpotifyTrack track,
    Offset position,
    VoidCallback? onConnect,
  ) async {
    final l10n = context.l10n;
    final liked = context.read<LibraryProvider>().isLiked(track.id);
    final timerOn = context.read<SleepTimerProvider?>()?.active ?? false;
    final primary = Theme.of(context).colorScheme.primary;
    const connectId = '\u0000connect';

    PopupMenuItem<Object> item(
      TrackAction action,
      IconData icon,
      String label, {
      Color? color,
      bool sub = false,
    }) => DesktopMenu.item<Object>(
      action,
      icon,
      label,
      iconColor: color,
      // Shortcut hints render per platform (compact ⌥⇧B on macOS,
      // Alt+Shift+B elsewhere)
      shortcut: action.hint == null || TvMode.isActive
          ? null
          : PlatformShortcuts.hintText(action.hint!),
      submenu: sub,
    );
    bool has(TrackAction a) => isAvailable(context, track, a);

    final action = await DesktopMenu.show<Object>(context, position, [
      item(
        TrackAction.addToPlaylist,
        Icons.add_rounded,
        l10n.trackAddToPlaylist,
        sub: true,
      ),
      item(
        TrackAction.like,
        liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
        liked ? l10n.likeRemove : l10n.likeAdd,
        color: liked ? primary : null,
      ),
      item(TrackAction.queue, Icons.queue_music_rounded, l10n.trackAddToQueue),
      if (has(TrackAction.sleepTimer))
        item(
          TrackAction.sleepTimer,
          timerOn ? Icons.bedtime_rounded : Icons.bedtime_outlined,
          l10n.sleepTimer,
          color: timerOn ? primary : null,
          sub: true,
        ),
      DesktopMenu.divider,
      item(TrackAction.radio, Icons.sensors_rounded, l10n.trackGoToRadio),
      if (has(TrackAction.artist))
        item(
          TrackAction.artist,
          Icons.person_outline_rounded,
          l10n.trackGoToArtist(track.artists.length),
        ),
      if (has(TrackAction.album))
        item(TrackAction.album, Icons.album_outlined, l10n.trackGoToAlbum),
      item(TrackAction.credits, Icons.groups_outlined, l10n.trackViewCredits),
      if (has(TrackAction.download))
        item(
          TrackAction.download,
          Icons.download_rounded,
          Localizations.localeOf(context).languageCode == 'zh'
              ? '下载歌曲和歌词'
              : 'Download song & lyrics',
        ),
      if (has(TrackAction.share)) ...[
        DesktopMenu.divider,
        item(TrackAction.share, Icons.ios_share_rounded, l10n.commonShare),
      ],
      if (onConnect != null) ...[
        DesktopMenu.divider,
        DesktopMenu.item<Object>(
          connectId,
          Icons.cast_connected_rounded,
          l10n.deviceConnectShort,
        ),
      ],
    ]);
    if (action == null || !context.mounted) return;
    if (action == connectId) {
      onConnect?.call();
      return;
    }
    if (action is! TrackAction) return;
    await perform(context, track, action, position: position);
  }

  /// Mobile soft-glass menu: `添加 / 点赞 / 分享` quick actions on top,
  /// grouped below, with `添加到播放队列`, `前往专辑` and `前往艺人` carrying a
  /// subtitle line.
  static Future<void> _showMobile(
    BuildContext context,
    SpotifyTrack track,
    Offset position,
    VoidCallback? onConnect,
  ) async {
    final l10n = context.l10n;
    final liked = context.read<LibraryProvider>().isLiked(track.id);
    final timerOn = context.read<SleepTimerProvider?>()?.active ?? false;
    final primary = Theme.of(context).colorScheme.primary;
    const connectId = '\u0000connect';
    bool has(TrackAction a) => isAvailable(context, track, a);

    var openingSubmenu = false;
    Future<void> openSubmenu(
      BuildContext itemContext,
      Future<void> Function(
        BuildContext menuContext,
        Offset anchor,
        VoidCallback closeParent,
      )
      open,
    ) async {
      if (openingSubmenu) return;
      openingSubmenu = true;
      try {
        await open(itemContext, DesktopMenu.anchorOf(itemContext), () {
          if (itemContext.mounted) Navigator.of(itemContext).pop();
        });
      } finally {
        openingSubmenu = false;
      }
    }

    final action = await DesktopMenu.show<Object>(context, position, [
      MobileMenuActionRow<Object>([
        MobileMenuAction(
          TrackAction.addToPlaylist,
          Icons.add_circle_outline_rounded,
          l10n.trackQuickAdd,
          onTap: (c) => openSubmenu(
            c,
            (menuCtx, anchor, closeParent) => _addToPlaylist(
              context,
              track,
              anchor,
              menuContext: menuCtx,
              onPicked: closeParent,
            ),
          ),
        ),
        MobileMenuAction(
          TrackAction.like,
          liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
          liked ? l10n.trackQuickLiked : l10n.trackQuickLike,
          color: liked ? primary : null,
        ),
        if (has(TrackAction.share))
          MobileMenuAction(
            TrackAction.share,
            Icons.ios_share_rounded,
            l10n.commonShare,
          ),
      ]),
      MobileMenu.divider,
      MobileMenu.item(
        TrackAction.addToPlaylist,
        Icons.playlist_add_rounded,
        l10n.trackAddToPlaylist,
        submenu: true,
        onTap: (c) => openSubmenu(
          c,
          (menuCtx, anchor, closeParent) => _addToPlaylist(
            context,
            track,
            anchor,
            menuContext: menuCtx,
            onPicked: closeParent,
          ),
        ),
      ),
      MobileMenu.divider,
      MobileMenu.item(
        TrackAction.queue,
        Icons.queue_music_rounded,
        l10n.trackAddToQueue,
        subtitle: track.name,
      ),
      MobileMenu.item(
        TrackAction.radio,
        Icons.sensors_rounded,
        l10n.trackGoToRadio,
      ),
      if (has(TrackAction.sleepTimer))
        MobileMenu.item(
          TrackAction.sleepTimer,
          timerOn ? Icons.bedtime_rounded : Icons.bedtime_outlined,
          l10n.sleepTimer,
          iconColor: timerOn ? primary : null,
          submenu: true,
          onTap: (c) => openSubmenu(c, (menuCtx, anchor, closeParent) async {
            final picked = await SleepTimerMenu.show(menuCtx, position: anchor);
            if (picked) closeParent();
          }),
        ),
      MobileMenu.divider,
      if (has(TrackAction.album))
        MobileMenu.item(
          TrackAction.album,
          Icons.album_outlined,
          l10n.trackGoToAlbum,
          subtitle: track.album!.name,
        ),
      if (has(TrackAction.artist))
        MobileMenu.item(
          TrackAction.artist,
          Icons.person_outline_rounded,
          l10n.trackGoToArtist(track.artists.length),
          subtitle: track.artistNames,
          submenu: track.artists.length > 1,
          onTap: track.artists.length > 1
              ? (c) => openSubmenu(
                  c,
                  (menuCtx, anchor, closeParent) => _goToArtist(
                    context,
                    track,
                    anchor,
                    menuContext: menuCtx,
                    onPicked: closeParent,
                  ),
                )
              : null,
        ),
      MobileMenu.item(
        TrackAction.credits,
        Icons.info_outline_rounded,
        l10n.trackViewCredits,
      ),
      if (has(TrackAction.download))
        MobileMenu.item(
          TrackAction.download,
          Icons.download_rounded,
          Localizations.localeOf(context).languageCode == 'zh'
              ? '下载歌曲和歌词'
              : 'Download song & lyrics',
        ),
      if (onConnect != null) ...[
        MobileMenu.divider,
        MobileMenu.item<Object>(
          connectId,
          Icons.cast_connected_rounded,
          l10n.deviceConnectShort,
        ),
      ],
    ]);
    if (action == null || !context.mounted) return;
    if (action == connectId) {
      onConnect?.call();
      return;
    }
    if (action is! TrackAction) return;
    await perform(context, track, action, position: position);
  }

  /// Morphing menu for the ⋯ button: same layout as the mobile soft-glass
  /// menu, with submenus switching in place.
  static Future<void> _showMorph(
    BuildContext context,
    SpotifyTrack track,
    VoidCallback? onConnect,
  ) async {
    final l10n = context.l10n;
    final library = context.read<LibraryProvider>();
    final liked = library.isLiked(track.id);
    final timerOn = context.read<SleepTimerProvider?>()?.active ?? false;
    final primary = Theme.of(context).colorScheme.primary;
    const connectId = '\u0000connect';
    const createId = _PlaylistPick('\u0000new');
    final hyper = context.tokens.hyperMaterial;
    bool has(TrackAction a) => isAvailable(context, track, a);
    final multipleArtists = has(TrackAction.artist) && track.artists.length > 1;

    // Account playlists need a server round trip: only asked for when the
    // submenu opens, once per menu
    var account = const <EditablePlaylist>[];
    Future<void>? accountRead;
    Future<void> readAccount() async =>
        account = await library.editablePlaylistsFor(track);

    PopupMenuEntry<Object> playlistItem(
      Object pick,
      String name, {
      required bool contains,
    }) => hyper
        // Soft glass: playlists that already contain this track are shown in
        // blue text, with no check mark
        ? MobileMenu.item<Object>(
            pick,
            Icons.queue_music_rounded,
            name,
            selected: contains,
          )
        : MobileMenu.item<Object>(
            pick,
            contains ? Icons.check_circle_rounded : Icons.queue_music_rounded,
            name,
            iconColor: contains ? primary : null,
          );

    final action = await AppleMoreMenu.show<Object>(
      context,
      [
        MobileMenuActionRow<Object>([
          MobileMenuAction(
            TrackAction.addToPlaylist,
            Icons.add_circle_outline_rounded,
            l10n.trackQuickAdd,
          ),
          MobileMenuAction(
            TrackAction.like,
            liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
            liked ? l10n.trackQuickLiked : l10n.trackQuickLike,
            color: liked ? primary : null,
          ),
          if (has(TrackAction.share))
            MobileMenuAction(
              TrackAction.share,
              Icons.ios_share_rounded,
              l10n.commonShare,
            ),
        ]),
        MobileMenu.divider,
        MobileMenu.item(
          TrackAction.addToPlaylist,
          Icons.playlist_add_rounded,
          l10n.trackAddToPlaylist,
          submenu: true,
        ),
        MobileMenu.divider,
        MobileMenu.item(
          TrackAction.queue,
          Icons.queue_music_rounded,
          l10n.trackAddToQueue,
          subtitle: track.name,
        ),
        MobileMenu.item(
          TrackAction.radio,
          Icons.sensors_rounded,
          l10n.trackGoToRadio,
        ),
        if (has(TrackAction.sleepTimer))
          MobileMenu.item(
            TrackAction.sleepTimer,
            timerOn ? Icons.bedtime_rounded : Icons.bedtime_outlined,
            l10n.sleepTimer,
            iconColor: timerOn ? primary : null,
          ),
        MobileMenu.divider,
        if (has(TrackAction.album))
          MobileMenu.item(
            TrackAction.album,
            Icons.album_outlined,
            l10n.trackGoToAlbum,
            subtitle: track.album!.name,
          ),
        if (has(TrackAction.artist))
          MobileMenu.item(
            TrackAction.artist,
            Icons.person_outline_rounded,
            l10n.trackGoToArtist(track.artists.length),
            subtitle: track.artistNames,
            submenu: multipleArtists,
          ),
        MobileMenu.item(
          TrackAction.credits,
          Icons.info_outline_rounded,
          l10n.trackViewCredits,
        ),
        if (has(TrackAction.download))
          MobileMenu.item(
            TrackAction.download,
            Icons.download_rounded,
            Localizations.localeOf(context).languageCode == 'zh'
                ? '下载歌曲和歌词'
                : 'Download song & lyrics',
          ),
        if (onConnect != null) ...[
          MobileMenu.divider,
          MobileMenu.item<Object>(
            connectId,
            Icons.cast_connected_rounded,
            l10n.deviceConnectShort,
          ),
        ],
      ],
      submenus: {
        TrackAction.addToPlaylist: AppleSubmenu(
          title: l10n.trackAddToPlaylist,
          load: () => accountRead ??= readAccount(),
          items: () => [
            MobileMenu.item<Object>(
              createId,
              Icons.add_rounded,
              l10n.trackNewPlaylist,
            ),
            if (library.ownPlaylists.isNotEmpty) MobileMenu.divider,
            for (final playlist in library.ownPlaylists)
              playlistItem(
                _PlaylistPick(playlist.id),
                playlist.name,
                contains: playlist.tracks.any((t) => t.id == track.id),
              ),
            if (account.isNotEmpty) MobileMenu.divider,
            for (final playlist in account)
              playlistItem(
                _AccountPlaylistPick(playlist),
                playlist.name,
                contains: playlist.containsTrack,
              ),
          ],
        ),
        if (multipleArtists)
          TrackAction.artist: AppleSubmenu(
            title: l10n.trackGoToArtist(track.artists.length),
            items: () => [
              for (var i = 0; i < track.artists.length; i++)
                MobileMenu.item<Object>(
                  _ArtistPick(i),
                  Icons.person_outline_rounded,
                  track.artists[i].name,
                ),
            ],
          ),
      },
    );
    if (action == null || !context.mounted) return;
    switch (action) {
      case connectId:
        onConnect?.call();
      case _ArtistPick(:final index):
        AppRoutes.openArtist(context, track.artists[index]);
      case _PlaylistPick(:final id):
        await _addPicked(context, track, id == createId.id ? null : id);
      case _AccountPlaylistPick(:final playlist):
        await addToAccountPlaylist(context, library, playlist, track);
      case TrackAction():
        await perform(context, track, action);
    }
  }

  /// Runs an action; [position] is where submenus open (the mouse position
  /// when triggered by a hotkey).
  static Future<void> perform(
    BuildContext context,
    SpotifyTrack track,
    TrackAction action, {
    Offset? position,
  }) async {
    if (!isAvailable(context, track, action)) return;
    final l10n = context.l10n;
    final anchor = position ?? DesktopMenu.anchorOf(context);
    switch (action) {
      case TrackAction.like:
        final library = context.read<LibraryProvider>();
        final liked = library.isLiked(track.id);
        library.toggleLike(track);
        _toast(
          context,
          liked ? l10n.toastLikeRemoved : l10n.toastLikeAdded,
          liked ? Icons.heart_broken_rounded : Icons.favorite_rounded,
        );
      case TrackAction.queue:
        context.read<PlaybackProvider>().addToQueue(track);
        _toast(context, l10n.toastAddedToQueue, Icons.queue_music_rounded);
      case TrackAction.sleepTimer:
        await SleepTimerMenu.show(context, position: anchor);
      case TrackAction.album:
        AppRoutes.openAlbum(context, track.album!);
      case TrackAction.artist:
        await _goToArtist(context, track, anchor);
      case TrackAction.addToPlaylist:
        await _addToPlaylist(context, track, anchor);
      case TrackAction.radio:
        await SongRadio.open(context, track);
      case TrackAction.credits:
        await TrackCreditsView.show(context, track);
      case TrackAction.download:
        await TrackDownloadDialog.show(context, track);
      case TrackAction.share:
        await ShareSheet.show(context, ShareTarget.track(track));
    }
  }

  static Future<void> _goToArtist(
    BuildContext context,
    SpotifyTrack track,
    Offset position, {
    BuildContext? menuContext,
    VoidCallback? onPicked,
  }) async {
    if (track.artists.length == 1) {
      AppRoutes.openArtist(context, track.artists.first);
      return;
    }
    final picked = await DesktopMenu.show<int>(
      menuContext ?? context,
      position,
      [
        for (var i = 0; i < track.artists.length; i++)
          PopupMenuItem<int>(
            value: i,
            height: 44,
            child: MenuLineView(
              line: MenuLine(
                icon: Icons.person_outline_rounded,
                label: track.artists[i].name,
              ),
              builder: (_) => Row(
                children: [
                  CoverImage(
                    url: track.artists[i].avatarUrl,
                    size: 28,
                    circular: true,
                    placeholderIcon: Icons.person_rounded,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      track.artists[i].name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
    if (picked == null) return;
    onPicked?.call();
    if (context.mounted) AppRoutes.openArtist(context, track.artists[picked]);
  }

  /// Submenu: `新建歌单` + local playlists + editable playlists in the
  /// account (checked if they already contain the track).
  static Future<void> _addToPlaylist(
    BuildContext context,
    SpotifyTrack track,
    Offset position, {
    BuildContext? menuContext,
    VoidCallback? onPicked,
  }) async {
    final l10n = context.l10n;
    final library = context.read<LibraryProvider>();
    final primary = Theme.of(context).colorScheme.primary;
    const createId = '\u0000new';

    // Account playlists need a server round trip first (which are editable,
    // whether they already contain the track); if that is slow or fails, list
    // only local playlists so the menu does not hang
    final account = await library
        .editablePlaylistsFor(track)
        .timeout(const Duration(seconds: 4), onTimeout: () => const []);
    final showContext = menuContext ?? context;
    if (!context.mounted || !showContext.mounted) return;

    final mobile = context.tokens.hyperMaterial;
    final item = mobile ? MobileMenu.item<String> : DesktopMenu.item<String>;
    final id = await DesktopMenu.show<String>(showContext, position, [
      item(createId, Icons.add_rounded, l10n.trackNewPlaylist),
      if (library.ownPlaylists.isNotEmpty)
        mobile ? MobileMenu.divider : DesktopMenu.divider,
      for (final playlist in library.ownPlaylists)
        if (mobile)
          // Soft glass: playlists that already contain this track are shown
          // in blue text, with no check mark
          MobileMenu.item<String>(
            playlist.id,
            Icons.queue_music_rounded,
            playlist.name,
            selected: playlist.tracks.any((t) => t.id == track.id),
          )
        else
          item(
            playlist.id,
            playlist.tracks.any((t) => t.id == track.id)
                ? Icons.check_circle_rounded
                : Icons.queue_music_rounded,
            playlist.name,
            iconColor: playlist.tracks.any((t) => t.id == track.id)
                ? primary
                : null,
          ),
      if (account.isNotEmpty) mobile ? MobileMenu.divider : DesktopMenu.divider,
      for (final playlist in account)
        if (mobile)
          MobileMenu.item<String>(
            playlist.uri,
            Icons.queue_music_rounded,
            playlist.name,
            selected: playlist.containsTrack,
          )
        else
          item(
            playlist.uri,
            playlist.containsTrack
                ? Icons.check_circle_rounded
                : Icons.queue_music_rounded,
            playlist.name,
            iconColor: playlist.containsTrack ? primary : null,
          ),
    ]);
    if (id == null) return;
    onPicked?.call();
    if (!context.mounted) return;

    final remote = account.where((p) => p.uri == id).firstOrNull;
    if (remote != null) {
      await addToAccountPlaylist(context, library, remote, track);
      return;
    }
    await _addPicked(context, track, id == createId ? null : id);
  }

  /// Adds the track to the playlist [id]; when [id] is null, creates a
  /// playlist first.
  static Future<void> _addPicked(
    BuildContext context,
    SpotifyTrack track,
    String? id,
  ) async {
    final l10n = context.l10n;
    final library = context.read<LibraryProvider>();
    if (id == null) {
      final name = await CreatePlaylistDialog.show(context);
      if (name == null || !context.mounted) return;
      final created = library.createPlaylist(name);
      library.addTrackToPlaylist(created.id, track);
      _toast(
        context,
        l10n.toastAddedTo(created.name),
        Icons.playlist_add_check_rounded,
      );
      return;
    }
    final playlist = library.findPlaylist(id);
    if (playlist == null) return;
    final added = library.addTrackToPlaylist(id, track);
    _toast(
      context,
      added
          ? l10n.toastAddedTo(playlist.name)
          : l10n.toastAlreadyIn(playlist.name),
      added ? Icons.playlist_add_check_rounded : Icons.playlist_play_rounded,
    );
  }

  /// Adds tracks to an account playlist and reports the result; tracks
  /// already in it are not added again.
  static Future<void> addToAccountPlaylist(
    BuildContext context,
    LibraryProvider library,
    EditablePlaylist playlist,
    SpotifyTrack track,
  ) async {
    final l10n = context.l10n;
    if (playlist.containsTrack) {
      _toast(
        context,
        l10n.toastAlreadyIn(playlist.name),
        Icons.playlist_play_rounded,
      );
      return;
    }
    final ok = await library.addTrackToAccountPlaylist(playlist, track);
    if (!context.mounted) return;
    if (ok) {
      _toast(
        context,
        l10n.toastAddedTo(playlist.name),
        Icons.playlist_add_check_rounded,
      );
    } else {
      AppToast.show(
        context,
        l10n.toastAddToPlaylistFailed(playlist.name),
        tone: ToastTone.warning,
      );
    }
  }
}

/// The playlist picked in the morphing menu's second level.
class _PlaylistPick {
  const _PlaylistPick(this.id);

  final String id;

  @override
  bool operator ==(Object other) => other is _PlaylistPick && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// The account playlist picked in the morphing menu's second level.
class _AccountPlaylistPick {
  const _AccountPlaylistPick(this.playlist);

  final EditablePlaylist playlist;

  @override
  bool operator ==(Object other) =>
      other is _AccountPlaylistPick && other.playlist.uri == playlist.uri;

  @override
  int get hashCode => playlist.uri.hashCode;
}

/// The artist picked in the morphing menu's second level (for multiple
/// artists).
class _ArtistPick {
  const _ArtistPick(this.index);

  final int index;

  @override
  bool operator ==(Object other) =>
      other is _ArtistPick && other.index == index;

  @override
  int get hashCode => index.hashCode;
}

/// Wraps a group of track rows and adjusts their "more" menu.
///
/// When [hideNavigation] is true, `前往专辑` and `前往艺人` are omitted: all
/// tracks on an album page belong to that album and the artist link is in
/// the page header, so repeating them in the menu is redundant (Apple Music
/// album pages omit them too).
class TrackMenuScope extends InheritedWidget {
  const TrackMenuScope({
    super.key,
    this.hideNavigation = false,
    required super.child,
  });

  final bool hideNavigation;

  static bool hidesNavigation(BuildContext context) =>
      context.getInheritedWidgetOfExactType<TrackMenuScope>()?.hideNavigation ??
      false;

  @override
  bool updateShouldNotify(TrackMenuScope oldWidget) =>
      hideNavigation != oldWidget.hideNavigation;
}

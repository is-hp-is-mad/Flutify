import 'dart:async';
import 'package:flutter/material.dart';

import '../../models/album.dart';
import '../../models/artist.dart';
import '../../models/category.dart';
import '../../models/home_feed.dart';
import '../../models/playlist.dart';
import '../../models/track.dart';
import '../../models/watch_feed.dart';
import '../screens/detail/album_detail_screen.dart';
import '../screens/detail/artist_catalog_screen.dart';
import '../screens/detail/artist_detail_screen.dart';
import '../screens/detail/playlist_detail_screen.dart';
import '../screens/detail/podcast_detail_screen.dart';
import '../screens/home/home_section_screen.dart';
import '../screens/library/downloaded_songs_screen.dart';
import '../screens/search/category_screen.dart';
import '../screens/watchfeed/desktop/desktop_watch_feed.dart';
import '../screens/watchfeed/watch_feed_screen.dart';
import '../shell/desktop/desktop_window.dart';
import '../shell/shell_breakpoints.dart';

/// Navigation entry points for detail pages.
///
/// - Detail pages are pushed onto the "current tab's nested Navigator"
///   (registered by MainShell), so the player stays visible.
/// - When navigating from the player, root-level overlays and the player page
///   are closed, but the content area's back history is kept, matching
///   Spotify's "Go to album / Go to artist" behavior.
class AppRoutes {
  AppRoutes._();

  // The player's PageRoute is also an overlay, so checking PopupRoute alone
  // is not enough.
  static const fullPlayerRouteName = '/player';
  static const immersiveLyricsRouteName = '/immersive-lyrics';
  static const superScreenRouteName = '/super-screen';

  /// Registered by MainShell: returns the current tab's NavigatorState.
  static NavigatorState? Function()? contentNavigator;

  /// Registered by MainShell: back / forward for the current tab (shared by
  /// the top bar ‹ ›, shortcuts, and mouse side buttons).
  static VoidCallback? navigateBack;
  static VoidCallback? navigateForward;

  static void openDownloads(BuildContext context) =>
      _push(context, const DownloadedSongsScreen());

  /// Playlist page; when [radioSeedName] is non-empty this is a radio
  /// playlist (track radio or artist radio), and playing from it shows
  /// "Playing radio · seed name" in the top bar.
  static void openPlaylist(
    BuildContext context,
    SpotifyPlaylist playlist, {
    String? radioSeedName,
  }) => _push(
    context,
    PlaylistDetailScreen(playlist: playlist, radioSeedName: radioSeedName),
  );

  /// Album page; when [focusTrack] is non-empty, scrolls to that track on
  /// entry and briefly highlights it.
  static void openAlbum(
    BuildContext context,
    SpotifyAlbum album, {
    SpotifyTrack? focusTrack,
  }) => _push(context, AlbumDetailScreen(album: album, focusTrack: focusTrack));

  static void openArtist(BuildContext context, SpotifyArtist artist) =>
      _push(context, ArtistDetailScreen(artist: artist));

  static void openArtistAlbums(BuildContext context, SpotifyArtist artist) =>
      _push(
        context,
        ArtistCatalogScreen(artist: artist, kind: ArtistCatalogKind.albums),
      );

  static void openArtistSongs(
    BuildContext context,
    SpotifyArtist artist, {
    List<SpotifyTrack> initialTracks = const [],
  }) => _push(
    context,
    ArtistCatalogScreen(
      artist: artist,
      kind: ArtistCatalogKind.songs,
      initialTracks: initialTracks,
    ),
  );

  /// Official vertical-swipe discovery feed; [feedUri] is
  /// `spotify:watch-feed:…`, [title] is the entry card title (shown before
  /// loading).
  ///
  /// On mobile it is pushed into the tab content area like other detail
  /// pages, and while it is the current page the shell hides the bottom
  /// navigation and the mini player bar (see ShellChrome); on desktop it is a
  /// modal layer covering the whole window instead (matching the official
  /// desktop web player, see DesktopWatchFeed).
  static void openWatchFeed(
    BuildContext context,
    String feedUri, {
    String title = '',
    WatchFeedEntityPage? initialPage,
  }) {
    if (ShellBreakpoints.isDesktop(MediaQuery.sizeOf(context).width)) {
      DesktopWatchFeed.open(
        context,
        feedUri: feedUri,
        title: title,
        initialPage: initialPage,
      );
      return;
    }
    _push(context, WatchFeedScreen(feedUri: feedUri, title: title));
  }

  /// Podcast show page. [showUri] is `spotify:show:xxx`; [initialTitle] /
  /// [initialCover] come from the card and are shown before loading.
  static void openPodcast(
    BuildContext context,
    String showUri, {
    String initialTitle = '',
    String initialCover = '',
  }) => _push(
    context,
    PodcastDetailScreen(
      showId: showUri.startsWith('spotify:show:')
          ? showUri.substring(13)
          : showUri,
      initialTitle: initialTitle,
      initialCover: initialCover,
    ),
  );

  /// "Show all" for a home section.
  static void openHomeSection(
    BuildContext context,
    HomeSection section, {
    String facet = '',
  }) => _push(context, HomeSectionScreen(section: section, facet: facet));

  /// Category page (browsePage).
  static void openCategory(BuildContext context, SpotifyCategory category) =>
      _push(context, CategoryScreen(category: category));

  static bool _isPlayerOverlay(Route<dynamic> route) =>
      !route.isFirst &&
      (route is PopupRoute ||
          route.settings.name == fullPlayerRouteName ||
          route.settings.name == immersiveLyricsRouteName ||
          route.settings.name == superScreenRouteName);

  static Future<void> _push(BuildContext context, Widget page) async {
    // Grab both Navigators first: the context may be invalid after the
    // overlays close
    final root = Navigator.of(context, rootNavigator: true);
    final target = contentNavigator?.call() ?? Navigator.of(context);
    Route<dynamic>? immersive;
    root.popUntil((route) {
      if (!route.isFirst && route.settings.name == immersiveLyricsRouteName) {
        immersive = route;
        return true;
      }
      return !_isPlayerOverlay(route);
    });
    if (immersive != null) {
      // Same as the close button on immersive pages: remove the glass blur
      // first, then fade out, to protect the desktop compositor.
      await DesktopWindow.dropGlassForExit();
      if (!root.mounted || !target.mounted || !immersive!.isCurrent) return;
      root.popUntil((route) => !_isPlayerOverlay(route));
    }
    // A full-screen page is still on the root Navigator (the mobile
    // discovery feed, settings): keep pushing on top of it; otherwise the
    // new page would go into the tab content area, hidden under the
    // full-screen page. Going back also returns to the full-screen page.
    unawaited(
      (root.canPop() ? root : target).push(
        MaterialPageRoute(builder: (_) => page),
      ),
    );
  }
}

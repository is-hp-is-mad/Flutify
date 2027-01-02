import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/platform/flutify_platform.dart';
import '../../core/platform/tv_mode.dart';
import '../../core/render/ui_scale.dart';
import '../../l10n/l10n.dart';
import '../../models/album.dart';
import '../../models/app_command.dart';
import '../../models/app_preferences.dart';
import '../../models/artist.dart';
import '../../models/playback_context.dart';
import '../../models/playlist.dart';
import '../../models/share_target.dart';
import '../../models/shortcut_settings.dart';
import '../../models/track.dart';
import '../../providers/appearance_provider.dart';
import '../../providers/library_provider.dart';
import '../../providers/playback_provider.dart';
import '../../providers/preferences_provider.dart';
import '../../providers/spotify_provider.dart';
import '../../services/auth/playplay_desktop_auth_service.dart';
import '../../services/deep_link/spotify_link_handler.dart';
import '../../services/display/ohos_display_service.dart';
import '../../services/storage/preferences_store.dart';
import '../../services/tv_sign_in/tv_sign_in_link.dart';
import '../../theme/artist_artwork_scheme.dart';
import '../../theme/back_gesture_transitions.dart';
import '../navigation/app_routes.dart';
import '../navigation/content_history.dart';
import '../navigation/tab_navigator.dart';
import '../shell/desktop/desktop_integration.dart';
import '../shell/desktop/desktop_shell.dart';
import '../shell/desktop/desktop_top_bar.dart';
import '../shell/desktop/desktop_window.dart';
import '../shell/desktop/mac_menu_bar.dart';
import '../shell/mobile/android_floating_bar.dart';
import '../shell/mobile/mobile_bottom_bar.dart';
import '../shell/ohos/ohos_cover_screen.dart';
import '../shell/shell_breakpoints.dart';
import '../shell/shell_chrome.dart';
import '../shell/shell_layout_controller.dart';
import '../tv/pages/tv_settings_page.dart';
import '../tv/pages/tv_shell.dart';
import '../widgets/connect/playback_shortcuts.dart';
import '../widgets/freeze_when_covered.dart';
import '../widgets/keyboard_shortcuts.dart';
import '../widgets/playback_error_listener.dart';
import '../widgets/toast/app_toast.dart';
import '../widgets/track_hotkeys.dart';
import 'auth/desktop_oauth_screen.dart';
import 'auth/tv_sign_in_sharing.dart';
import 'home/home_screen.dart';
import 'library/library_screen.dart';
import 'player/immersive_lyrics_screen.dart';
import 'player/super_screen_page.dart';
import 'search/search_screen.dart';
import 'settings/settings_screen.dart';
import 'settings/widgets/shortcuts_dialog.dart';

/// Responsive main frame: holds the three tabs' nested Navigators, navigation
/// history, the global search query, and desktop layout state, and hands off
/// by window width to the desktop three-column frame ([DesktopShell]) or the
/// mobile bottom-navigation layout.
///
/// Both layouts share the same Navigators and root pages, so the browsing
/// position survives the window crossing a breakpoint.
class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  static const int _home = 0;
  static const int _search = 1;
  static const int _library = 2;

  /// The initial tab is decided by the Settings "Open on startup" option
  /// (read in initState).
  late int _currentIndex;

  final List<GlobalKey<NavigatorState>> _navigatorKeys = List.generate(
    3,
    (_) => GlobalKey<NavigatorState>(),
  );

  /// Keeps the three tabs' whole page group as the same subtree when it moves
  /// between the two layouts across a breakpoint.
  ///
  /// Giving only each tab's Navigator a GlobalKey is not enough: the outer
  /// back handling (NavigatorPopHandler) gets rebuilt, and the new one does
  /// not know a detail page is already pushed in the tab, so after rotating a
  /// tablet the system back button skips the playlist and sends the whole app
  /// to the background.
  final GlobalKey _pagesKey = GlobalKey(debugLabel: 'tab-pages');

  final List<ContentHistory> _histories = List.generate(
    3,
    (_) => ContentHistory(),
  );

  /// The search query is shared between the desktop top bar and the search
  /// page.
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode(debugLabel: 'desktop-search');

  final ShellLayoutController _layout = ShellLayoutController();

  /// Scroll position of mobile pages drives the floating bottom bar.
  final FloatingBarFold _barFold = FloatingBarFold();

  /// Whether the user explicitly expanded the full shell while on a HarmonyOS
  /// outer/cover screen; resets automatically when unfolding back to the inner
  /// screen.
  bool _ohosCoverExpanded = false;

  // Each tab's root page is created once and not rebuilt on tab switches or
  // window size changes
  late final List<Widget> _roots = [
    HomeScreen(onOpenSettings: _openSettings),
    SearchScreen(controller: _searchController),
    LibraryScreen(onOpenSettings: _openSettings),
  ];

  @override
  void initState() {
    super.initState();
    _currentIndex = _startIndex();
    TvMode.active.addListener(_onTv);
    AppRoutes.contentNavigator = _contentNavigator;
    AppRoutes.navigateBack = _navigateBack;
    AppRoutes.navigateForward = _navigateForward;
    BackGesturePreview.nestedNavigatorAccepts = _acceptsBackGesture;
    // The macOS menu bar lives at the app root (see MacMenuBar); only the
    // actions that depend on the main UI are registered here
    _menuActions = MacMenuActions(
      onSearch: _searchFocus.requestFocus,
      onBack: _navigateBack,
      onForward: _navigateForward,
      onHome: () => _select(_home),
      onOpenSettings: _openSettings,
      onImmersive: () => ImmersiveLyricsScreen.open(context),
      onTogglePlayPause: () => PlaybackShortcuts.togglePlayPause(context),
      playback: PlaybackShortcuts.actions(context),
    );
    MacMenuBar.actions.value = _menuActions;
    // spotify: links opened from the system: accept them after the first
    // frame (once the navigator is ready)
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(SpotifyLinkHandler.attach(_onExternalLink));
      _desktopAuth = context.read<PlayPlayDesktopAuthService?>();
      _desktopAuth?.lostGrant.addListener(_showWebFallback);
      if (_desktopAuth?.fellBackToWeb == true) {
        // A restored fallback is already visible in Settings. Only announce
        // a grant that expired during this launch.
        if (_desktopAuth?.lostGrant.value != null) _showWebFallback();
        return;
      }
      // An upgrade can restore a Web login with Desktop enabled but no
      // verified grant for this account.
      if (_canNavigateContent) {
        unawaited(DesktopOAuthScreen.authorizeIfNeeded(context));
      }
    });
    if (FlutifyPlatform.isOhos) {
      OhosDisplayService.instance.ensureStarted();
    }
  }

  void _onTv() => setState(() {});

  late final MacMenuActions _menuActions;
  PlayPlayDesktopAuthService? _desktopAuth;

  Future<void> _showWebFallback() async {
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || _desktopAuth?.fellBackToWeb != true) return;
    AppToast.show(
      context,
      context.l10n.desktopGrantFallback,
      tone: ToastTone.warning,
      maxLines: 3,
    );
  }

  /// On a TV every page covers the whole screen.
  NavigatorState? _contentNavigator() => TvMode.isActive
      ? Navigator.of(context, rootNavigator: true)
      : _navigatorKeys[_currentIndex].currentState;

  void _onExternalLink(String link) {
    if (!mounted) return;
    if (TvSignInLink.parse(link) case final tv?) {
      unawaited(shareSignInWithTv(context, tv));
      return;
    }
    final command = AppCommand.parse(link);
    if (command == null) {
      unawaited(_tryOpenSpotifyLink(link));
      return;
    }
    // Chosen in the app icon's menu: same routing as the keyboard shortcuts,
    // so it also controls another device that is playing
    switch (command) {
      case AppCommand.toggle:
        PlaybackShortcuts.togglePlayPause(context);
      case AppCommand.next:
        PlaybackShortcuts.actions(context).next();
      case AppCommand.previous:
        PlaybackShortcuts.actions(context).previous();
      case AppCommand.resume:
        PlaybackShortcuts.resume(context);
      case AppCommand.search:
        // Back from the player, settings or a dialog
        Navigator.of(context, rootNavigator: true).popUntil((r) => r.isFirst);
        if (_currentIndex != _search) _setIndex(_search);
        _histories[_search].popToRoot();
      case AppCommand.likedSongs:
        AppRoutes.openPlaylist(
          context,
          context.read<LibraryProvider>().likedSongsPlaylist,
        );
    }
  }

  // Root mouse listeners and native menus are not protected by modal routes'
  // focus isolation.
  // While a dialog, the player, or full-screen lyrics covers the main UI,
  // keep the content history underneath.
  bool get _canNavigateContent =>
      mounted && ModalRoute.of(context)?.isCurrent == true;

  /// The back gesture belongs to the current tab, and only while nothing
  /// (the player, settings, a dialog) covers it.
  bool _acceptsBackGesture(NavigatorState navigator) =>
      _canNavigateContent && navigator == _contentNavigator();

  void _navigateBack() {
    if (!_canNavigateContent) return;
    _histories[_currentIndex].back();
  }

  void _navigateForward() {
    if (!_canNavigateContent) return;
    _histories[_currentIndex].forward();
  }

  /// Startup page: home / library / last tab (tests without an injected
  /// Provider always use home).
  int _startIndex() {
    final prefs = Provider.of<PreferencesProvider?>(
      context,
      listen: false,
    )?.prefs;
    final storage = Provider.of<PreferencesStore?>(context, listen: false);
    return switch (prefs?.startPage) {
      StartPage.library => _library,
      StartPage.last => (storage?.lastTab ?? _home).clamp(_home, _library),
      _ => _home,
    };
  }

  /// Switches tab and records it (for "last location").
  void _setIndex(int index) {
    setState(() => _currentIndex = index);
    Provider.of<PreferencesStore?>(context, listen: false)?.setLastTab(index);
  }

  @override
  void dispose() {
    TvMode.active.removeListener(_onTv);
    _desktopAuth?.lostGrant.removeListener(_showWebFallback);
    SpotifyLinkHandler.detach(_onExternalLink);
    // A new main UI may be built before the old one goes away (e.g. signing
    // in again), so only clear the entries that still belong to this one
    if (AppRoutes.contentNavigator == _contentNavigator) {
      AppRoutes.contentNavigator = null;
    }
    if (AppRoutes.navigateBack == _navigateBack) {
      AppRoutes.navigateBack = null;
    }
    if (AppRoutes.navigateForward == _navigateForward) {
      AppRoutes.navigateForward = null;
    }
    if (BackGesturePreview.nestedNavigatorAccepts == _acceptsBackGesture) {
      BackGesturePreview.nestedNavigatorAccepts = null;
    }
    if (identical(MacMenuBar.actions.value, _menuActions)) {
      MacMenuBar.actions.value = null;
    }
    _searchController.dispose();
    _searchFocus.dispose();
    _layout.dispose();
    _barFold.dispose();
    for (final h in _histories) {
      h.dispose();
    }
    super.dispose();
  }

  /// Opens Settings:
  /// - Desktop layout: pushed into the current tab's content area, keeping
  ///   the top bar (back / search / window buttons), sidebar, and player bar;
  ///   not pushed again when already on Settings;
  /// - Mobile layout: pushed full-screen on the root Navigator (iOS
  ///   "Settings" style, covering the bottom navigation).
  void _openSettings() {
    if (TvMode.isActive) {
      unawaited(TvSettingsPage.open(context));
      return;
    }
    if (!ShellBreakpoints.isDesktop(MediaQuery.sizeOf(context).width)) {
      Navigator.of(
        context,
        rootNavigator: true,
      ).push(MaterialPageRoute(builder: (_) => const SettingsScreen()));
      return;
    }
    final navigator = _navigatorKeys[_currentIndex].currentState;
    if (navigator == null) return;
    Route<dynamic>? top;
    navigator.popUntil((route) {
      top = route;
      return true;
    });
    if (top?.settings.name == SettingsScreen.routeName) return;
    navigator.push(
      MaterialPageRoute(
        settings: const RouteSettings(name: SettingsScreen.routeName),
        builder: (_) => const SettingsScreen(),
      ),
    );
  }

  /// Tapping the current tab again returns to that tab's root page (Spotify
  /// behavior).
  void _select(int index) {
    if (index == _currentIndex) {
      _histories[index].popToRoot();
      return;
    }
    _setIndex(index);
  }

  /// Desktop top bar search: focusing or typing switches to the search page
  /// and returns to the search root (showing browse / results).
  void _activateSearch() {
    if (_currentIndex != _search) _setIndex(_search);
    _histories[_search].popToRoot();
  }

  void _onSearchChanged(String query) {
    _activateSearch();
    context.read<SpotifyProvider>().performSearch(query);
  }

  void _onSearchSubmitted(String query) {
    _searchFocus.unfocus();
    context.read<SpotifyProvider>().commitRecentSearch(query);
    unawaited(_tryOpenSpotifyLink(query));
  }

  Future<void> _tryOpenSpotifyLink(String raw) async {
    final link = SpotifyLink.parse(raw);
    if (link == null || !mounted) return;
    switch (link.kind) {
      case ShareKind.track:
        final spotify = context.read<SpotifyProvider>();
        final playback = context.read<PlaybackProvider?>();
        if (playback == null) return;
        SpotifyTrack? track = spotify.searchTracks
            .where((t) => t.id == link.id)
            .firstOrNull;
        track ??= await spotify.resolveTrackByUri(link.uri);
        if (!mounted || track == null) return;
        await playback.playTrack(
          track,
          context: PlaybackContext.track(track.name, uri: track.uri),
        );
      case ShareKind.album:
        AppRoutes.openAlbum(context, SpotifyAlbum(id: link.id, name: ''));
      case ShareKind.playlist:
        final spotify = context.read<SpotifyProvider>();
        final existing = spotify.searchPlaylists
            .where((p) => p.id == link.id)
            .firstOrNull;
        AppRoutes.openPlaylist(
          context,
          existing ?? SpotifyPlaylist(id: link.id, name: ''),
        );
      case ShareKind.artist:
        final spotify = context.read<SpotifyProvider>();
        final existing = spotify.searchArtists
            .where((a) => a.id == link.id)
            .firstOrNull;
        AppRoutes.openArtist(
          context,
          existing ?? SpotifyArtist(id: link.id, name: ''),
        );
    }
  }

  /// Desktop shortcuts (same as the Spotify desktop app). While an input is
  /// focused, Space is intercepted by the TextField, so it cannot misfire.
  /// Playback keys control the other device that is playing in remote mode
  /// ([PlaybackShortcuts]).
  /// The primary modifier depends on the platform (⌘ on macOS, Ctrl
  /// elsewhere), see [PlatformShortcuts].
  Map<ShortcutActivator, VoidCallback> _shortcuts() {
    final settings = AppShortcuts.of(context);
    return {
      ...PlaybackShortcuts.bindings(context),
      ?AppShortcuts.activator(settings, AppShortcut.search):
          _searchFocus.requestFocus,
      PlatformShortcuts.primary(LogicalKeyboardKey.keyL):
          _searchFocus.requestFocus,
      ?AppShortcuts.activator(settings, AppShortcut.back): _navigateBack,
      ?AppShortcuts.activator(settings, AppShortcut.forward): _navigateForward,
      // Browser-style back / forward: mouse drivers (e.g. Logi Options+)
      // often map the side buttons to ⌘[ / ⌘]
      if (PlatformShortcuts.useMeta) ...{
        const SingleActivator(LogicalKeyboardKey.bracketLeft, meta: true):
            _navigateBack,
        const SingleActivator(LogicalKeyboardKey.bracketRight, meta: true):
            _navigateForward,
      },
      ?AppShortcuts.activator(settings, AppShortcut.immersive): () =>
          ImmersiveLyricsScreen.open(context),
      ?AppShortcuts.activator(settings, AppShortcut.superScreen): () =>
          SuperScreenPage.open(context),
      // On Mac keyboards F11 defaults to "Show Desktop": also bind ⌘⇧F (the
      // same key as Apple Music's full-screen player; the same item is in
      // the menu bar's "Window" menu)
      if (PlatformShortcuts.useMeta)
        const SingleActivator(
          LogicalKeyboardKey.keyF,
          meta: true,
          shift: true,
        ): () =>
            ImmersiveLyricsScreen.open(context),
    };
  }

  ShortcutSettings? _appliedShortcuts;
  (bool, Locale)? _appliedTray;

  /// Global shortcuts and tray: re-registered after settings or language
  /// changes (a no-op in tests and on mobile).
  void _syncDesktopIntegration(AppPreferences? prefs) {
    if (prefs == null || !DesktopWindow.enabled) return;
    final tray = (prefs.closeToTray, Localizations.localeOf(context));
    if (prefs.shortcuts == _appliedShortcuts && tray == _appliedTray) return;
    _appliedShortcuts = prefs.shortcuts;
    _appliedTray = tray;
    final playback = PlaybackShortcuts.actions(context);
    void playPause() => PlaybackShortcuts.togglePlayPause(context);
    unawaited(
      GlobalHotkeys.apply(prefs.shortcuts, {
        AppShortcut.playPause: playPause,
        AppShortcut.next: playback.next,
        AppShortcut.previous: playback.previous,
        AppShortcut.volumeUp: playback.volumeUp,
        AppShortcut.volumeDown: playback.volumeDown,
      }).then((failed) {
        if (failed.isEmpty || !mounted) return;
        final l10n = context.l10n;
        AppToast.show(
          context,
          l10n.shortcutGlobalFailed(
            failed.map((a) => ShortcutsDialog.labelOf(l10n, a)).join('、'),
          ),
          tone: ToastTone.warning,
        );
      }),
    );
    final l10n = context.l10n;
    unawaited(
      DesktopTray.instance.apply(
        enabled: prefs.closeToTray,
        items: [
          ('show', l10n.trayShow, DesktopWindow.showWindow),
          ('sep1', null, () {}),
          ('playPause', l10n.shortcutPlayPause, playPause),
          ('next', l10n.shortcutNext, playback.next),
          ('previous', l10n.shortcutPrevious, playback.previous),
          ('sep2', null, () {}),
          ('quit', l10n.trayQuit, DesktopWindow.quit),
        ],
      ),
    );
  }

  Widget _pages() => IndexedStack(
    key: _pagesKey,
    index: _currentIndex,
    children: [
      for (var i = 0; i < _roots.length; i++)
        TabNavigator(
          navigatorKey: _navigatorKeys[i],
          root: _roots[i],
          active: i == _currentIndex,
          observers: [_histories[i]],
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    if (!FlutifyPlatform.isOhos) {
      return PlaybackErrorListener(child: _buildLayout(context));
    }
    return PlaybackErrorListener(
      child: ListenableBuilder(
        listenable: OhosDisplayService.instance,
        builder: (context, _) {
          final size = MediaQuery.sizeOf(context);
          final isOuter = OhosDisplayService.instance.state
              .isOuterScreenForSize(size * UiScale.value);
          if (!isOuter && _ohosCoverExpanded) {
            _ohosCoverExpanded = false;
          }
          if (isOuter && !_ohosCoverExpanded) {
            return OhosCoverScreen(
              onExpandFullUi: () => setState(() => _ohosCoverExpanded = true),
            );
          }
          return _buildLayout(context);
        },
      ),
    );
  }

  Widget _buildLayout(BuildContext context) {
    if (TvMode.isActive) {
      return TvShell(index: _currentIndex, onSelected: _setIndex);
    }
    // Rebuild right after rebinding keys: the binding table is generated in
    // build
    final prefs = context.select<PreferencesProvider?, AppPreferences?>(
      (p) => p?.prefs,
    );
    _syncDesktopIntegration(prefs);
    // sizeOf only triggers a rebuild on size changes (MediaQuery.of rebuilds
    // every frame during the keyboard animation)
    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = ShellBreakpoints.isDesktop(width);

    if (isDesktop) {
      // Sync the right panel's form first, so the player bar and the
      // three-column frame read a consistent visibility state in the same
      // frame
      _layout.docked = width >= ShellBreakpoints.threeColumn;
      return ChangeNotifierProvider<ShellLayoutController>.value(
        value: _layout,
        // Track shortcuts sit further out: global shortcuts (Ctrl/⌘+S, etc.)
        // match first, then letter keys go to the hovered track row
        child: TrackHotkeys(
          child: CallbackShortcuts(
            bindings: _shortcuts(),
            child: Focus(
              autofocus: true,
              onKeyEvent: (_, event) =>
                  PlaybackShortcuts.onSpaceKey(context, event),
              child: ColoredBox(
                color: Theme.of(context).colorScheme.surfaceContainerLowest,
                // Wide layouts also run on Android tablets and foldables.
                child: SafeArea(
                  child: DesktopShell(
                    pages: DesktopContentScope(child: _pages()),
                    topBar: DesktopTopBar(
                      history: _histories[_currentIndex],
                      homeSelected: _currentIndex == _home,
                      onHome: () => _select(_home),
                      searchController: _searchController,
                      searchFocus: _searchFocus,
                      onSearchChanged: _onSearchChanged,
                      onSearchSubmitted: _onSearchSubmitted,
                      onSearchActivated: _activateSearch,
                      onOpenSettings: _openSettings,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    // Mobile: content extends under the bottom navigation (shown through the
    // frosted glass); the navigation and mini player heights are passed to
    // pages via MediaQuery.
    // The player screen is presented full-screen (like Apple Music's
    // wantsFullScreen: the page underneath stays still at 1:1 and is only
    // dimmed by the route scrim; no half-sheet 0.93 scaling or tree
    // restructuring, which would remount TabNavigator the moment it opens and
    // make the whole window jitter).
    // When the top of the current tab is a full-screen immersive page (the
    // discovery feed), the whole chrome is hidden, see ShellChrome.
    final allowFold =
        !FlutifyPlatform.isIOS ||
        context.select<AppearanceProvider?, bool>(
          (p) => p?.settings.collapseMiniPlayer ?? true,
        );
    final pages = NotificationListener<ScrollNotification>(
      onNotification: allowFold ? _barFold.handle : null,
      child: _pages(),
    );
    return ListenableBuilder(
      listenable: ShellChrome.instance,
      builder: (context, _) {
        final hidden = ShellChrome.instance.hiddenFor(
          _navigatorKeys[_currentIndex].currentState,
        );
        return Scaffold(
          extendBody: true,
          // Android: while the player screen, a menu, a share sheet, or
          // another overlay covers the page, the page is frozen into an
          // image, so the overlay's background blur does not repaint the
          // whole page every frame.
          // The bottom navigation and mini player bar are not inside it and
          // paint as usual
          body: FreezeWhenCovered(
            enabled: defaultTargetPlatform == TargetPlatform.android,
            child: pages,
          ),
          bottomNavigationBar: hidden
              ? null
              : _BackdropTheme(
                  backdrop: ShellChrome.instance.backdropFor(
                    _navigatorKeys[_currentIndex].currentState,
                  ),
                  child: MobileBottomBar(
                    selectedIndex: _currentIndex,
                    onSelected: _select,
                    fold: allowFold ? _barFold : null,
                  ),
                ),
        );
      },
    );
  }
}

/// When the current page has its own background color (artist page, album
/// page), the bottom navigation and mini player bar pick a dark or light
/// theme from that color and switch their surface color to the page
/// background; modeled on Apple Music's FloatingElementColorScheme
/// (luminance < 0.43 counts as dark, 250ms transition, the app theme is
/// restored after leaving the page).
class _BackdropTheme extends StatelessWidget {
  final Color? backdrop;
  final Widget child;

  const _BackdropTheme({required this.backdrop, required this.child});

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context);
    final appearance = context.watch<AppearanceProvider?>();
    // Only tween the background color: lerping whole ThemeData objects
    // asserts when text styles disagree on inherit
    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: backdrop ?? base.scaffoldBackgroundColor),
      duration: const Duration(milliseconds: 250),
      curve: Curves.decelerate,
      child: child,
      builder: (context, color, child) {
        if (color == null ||
            (backdrop == null && color == base.scaffoldBackgroundColor)) {
          return child!;
        }
        final brightness =
            ArtistArtworkScheme.appleLuminance(color) <
                ArtistArtworkScheme.darkLuminanceThreshold
            ? Brightness.dark
            : Brightness.light;
        final themed = brightness == base.brightness
            ? base
            : appearance?.theme(brightness) ?? base;
        return Theme(
          data: themed.copyWith(
            scaffoldBackgroundColor: color,
            colorScheme: themed.colorScheme.copyWith(surface: color),
          ),
          child: child!,
        );
      },
    );
  }
}

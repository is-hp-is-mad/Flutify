import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/theme/artist_artwork_scheme.dart';
import '../../providers/appearance_provider.dart';

import '../../models/album.dart';
import '../../models/app_preferences.dart';
import '../../models/artist.dart';
import '../../models/playback_context.dart';
import '../../models/playlist.dart';
import '../../models/share_target.dart';
import '../../models/track.dart';
import '../../providers/playback_provider.dart';
import '../../providers/preferences_provider.dart';
import '../../providers/spotify_provider.dart';
import '../../services/deep_link/spotify_link_handler.dart';
import '../../services/storage/preferences_store.dart';
import '../navigation/app_routes.dart';
import '../navigation/content_history.dart';
import '../navigation/tab_navigator.dart';
import '../shell/desktop/desktop_shell.dart';
import '../shell/desktop/desktop_top_bar.dart';
import '../shell/desktop/mac_menu_bar.dart';
import '../shell/shell_breakpoints.dart';
import '../shell/mobile/android_floating_bar.dart';
import '../shell/mobile/mobile_bottom_bar.dart';
import '../shell/shell_layout_controller.dart';
import '../widgets/connect/playback_shortcuts.dart';
import '../widgets/keyboard_shortcuts.dart';
import '../widgets/toast/app_toast.dart';
import '../widgets/freeze_when_covered.dart';
import '../shell/desktop/desktop_integration.dart';
import '../shell/desktop/desktop_window.dart';
import '../../l10n/l10n.dart';
import 'settings/widgets/shortcuts_dialog.dart';
import '../../models/shortcut_settings.dart';
import '../widgets/playback_error_listener.dart';
import '../widgets/track_hotkeys.dart';
import 'home/home_screen.dart';
import 'library/library_screen.dart';
import 'player/immersive_lyrics_screen.dart';
import 'search/search_screen.dart';
import 'settings/settings_screen.dart';
import '../shell/shell_chrome.dart';

/// 响应式主框架：持有三个 Tab 的嵌套 Navigator、导航历史、全局搜索词与桌面布局状态，
/// 按窗口宽度交给桌面三栏框架（[DesktopShell]）或移动端底部导航布局。
///
/// 两种布局共用同一组 Navigator 与根页面，窗口跨越断点时浏览位置不丢失。
class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  static const int _home = 0;
  static const int _search = 1;
  static const int _library = 2;

  /// 初始 Tab 按设置页「启动时打开」决定（initState 中读取）。
  late int _currentIndex;

  final List<GlobalKey<NavigatorState>> _navigatorKeys = List.generate(
    3,
    (_) => GlobalKey<NavigatorState>(),
  );
  /// 三个 Tab 的整组页面跨越断点在两种布局间搬家时保持同一棵子树。
  ///
  /// 只给各 Tab 的 Navigator 加 GlobalKey 不够：外面的返回处理（NavigatorPopHandler）会被重建，
  /// 新的那份不知道 Tab 里已经压着详情页，平板转屏后按系统返回不退歌单、直接把整个 App 退到后台。
  final GlobalKey _pagesKey = GlobalKey(debugLabel: 'tab-pages');

  final List<ContentHistory> _histories = List.generate(
    3,
    (_) => ContentHistory(),
  );

  /// 搜索词在桌面顶栏与搜索页之间共享。
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode(debugLabel: 'desktop-search');

  final ShellLayoutController _layout = ShellLayoutController();

  /// 移动端页面的滚动位置，Android 悬浮底栏据此收放。
  final FloatingBarFold _barFold = FloatingBarFold();

  // 各 Tab 根页面只创建一次，切换 Tab 与窗口尺寸变化时不再重新构造
  late final List<Widget> _roots = [
    HomeScreen(onOpenSettings: _openSettings),
    SearchScreen(controller: _searchController),
    LibraryScreen(onOpenSettings: _openSettings),
  ];

  @override
  void initState() {
    super.initState();
    _currentIndex = _startIndex();
    AppRoutes.contentNavigator = _contentNavigator;
    AppRoutes.navigateBack = _navigateBack;
    AppRoutes.navigateForward = _navigateForward;
    // macOS 菜单栏常驻在 App 根部（见 MacMenuBar），这里只登记依赖主界面的动作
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
    // 系统里点开的 spotify: 链接：等首帧（导航器就绪）后再接收
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(SpotifyLinkHandler.attach(_onExternalLink));
    });
  }

  late final MacMenuActions _menuActions;

  NavigatorState? _contentNavigator() =>
      _navigatorKeys[_currentIndex].currentState;

  void _onExternalLink(String link) {
    if (mounted) unawaited(_tryOpenSpotifyLink(link));
  }

  // 根部鼠标监听与原生菜单不受模态路由的焦点隔离保护。
  // 弹窗、播放器或全屏歌词覆盖主界面时，保留底下的内容历史。
  bool get _canNavigateContent =>
      mounted && ModalRoute.of(context)?.isCurrent == true;

  void _navigateBack() {
    if (!_canNavigateContent) return;
    _histories[_currentIndex].back();
  }

  void _navigateForward() {
    if (!_canNavigateContent) return;
    _histories[_currentIndex].forward();
  }

  /// 启动页：主页 / 音乐库 / 上次所在 Tab（未注入 Provider 的测试一律主页）。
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

  /// 切换 Tab 并记录（供「上次位置」使用）。
  void _setIndex(int index) {
    setState(() => _currentIndex = index);
    Provider.of<PreferencesStore?>(context, listen: false)?.setLastTab(index);
  }

  @override
  void dispose() {
    SpotifyLinkHandler.detach(_onExternalLink);
    // 新的主界面可能先于旧的建好（例如重新登录），只清掉仍属于自己的入口
    if (AppRoutes.contentNavigator == _contentNavigator) {
      AppRoutes.contentNavigator = null;
    }
    if (AppRoutes.navigateBack == _navigateBack) {
      AppRoutes.navigateBack = null;
    }
    if (AppRoutes.navigateForward == _navigateForward) {
      AppRoutes.navigateForward = null;
    }
    if (identical(MacMenuBar.actions.value, _menuActions))
      MacMenuBar.actions.value = null;
    _searchController.dispose();
    _searchFocus.dispose();
    _layout.dispose();
    _barFold.dispose();
    for (final h in _histories) {
      h.dispose();
    }
    super.dispose();
  }

  /// 打开设置：
  /// - 桌面布局：推入当前 Tab 的内容区，保留顶栏（后退 / 搜索 / 窗口按钮）、侧栏与播放栏；
  ///   已在设置页时不重复推入；
  /// - 移动端布局：根 Navigator 全屏推入（iOS「设置」式，盖住底部导航）。
  void _openSettings() {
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

  /// 再次点击当前 Tab：回到该 Tab 根页面（Spotify 行为）。
  void _select(int index) {
    if (index == _currentIndex) {
      _histories[index].popToRoot();
      return;
    }
    _setIndex(index);
  }

  /// 桌面顶栏搜索：聚焦或输入即切到搜索页，并回到搜索根页（显示浏览 / 结果）。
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

  /// 桌面快捷键（与 Spotify 桌面端一致）。输入框聚焦时空格会被 TextField 拦截，不会误触。
  /// 播放类按键在远程模式下控制正在播放的其他设备（[PlaybackShortcuts]）。
  /// 主修饰键按平台取（macOS ⌘，其余 Ctrl），见 [PlatformShortcuts]。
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
      // 浏览器式后退 / 前进：鼠标驱动（如 Logi Options+）常把侧键模拟成 ⌘[ / ⌘]
      if (PlatformShortcuts.useMeta) ...{
        const SingleActivator(LogicalKeyboardKey.bracketLeft, meta: true):
            _navigateBack,
        const SingleActivator(LogicalKeyboardKey.bracketRight, meta: true):
            _navigateForward,
      },
      ?AppShortcuts.activator(settings, AppShortcut.immersive): () =>
          ImmersiveLyricsScreen.open(context),
      // Mac 键盘上 F11 默认是「显示桌面」：另给 ⌘⇧F（与 Apple Music 全屏播放器同键，菜单栏「窗口」里有同一项）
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

  /// 全局快捷键与托盘：设置或语言变化后重新注册（测试和移动端是空操作）。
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
  Widget build(BuildContext context) =>
      PlaybackErrorListener(child: _buildLayout(context));

  Widget _buildLayout(BuildContext context) {
    // 改键后立即重建：绑定表在 build 里生成
    final prefs = context.select<PreferencesProvider?, AppPreferences?>(
      (p) => p?.prefs,
    );
    _syncDesktopIntegration(prefs);
    // sizeOf 只在尺寸变化时触发重建（MediaQuery.of 会随键盘动画每帧重建）
    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = ShellBreakpoints.isDesktop(width);

    if (isDesktop) {
      // 先同步右栏形态，播放栏与三栏框架在同一帧里读到一致的可见状态
      _layout.docked = width >= ShellBreakpoints.threeColumn;
      return ChangeNotifierProvider<ShellLayoutController>.value(
        value: _layout,
        // 曲目快捷键在更外层：全局快捷键（Ctrl/⌘+S 等）先匹配，字母键再交给悬停的曲目行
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

    // 移动端：内容铺到底部导航之下（毛玻璃透出内容），导航与迷你播放器高度经 MediaQuery 传给页面。
    // 播放页为全屏呈现（对标 Apple Music wantsFullScreen：底层页面保持 1:1 静止，仅由路由遮罩压暗；
    // 不做半屏卡片式的 0.93 缩放与结构切树，避免点开瞬间重挂 TabNavigator 导致整窗抖动）。
    // 当前 Tab 的顶层是全屏沉浸页（发现流）时整条边框隐藏，见 ShellChrome。
    final pages = NotificationListener<ScrollNotification>(
      onNotification: _barFold.handle,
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
          // 安卓：盖着播放页、菜单、分享等弹层时页面定格成一张图，弹层的背景模糊不用每帧把整页重画一遍。
          // 底部导航和迷你播放栏不在里面，照常绘制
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
                    fold: _barFold,
                  ),
                ),
        );
      },
    );
  }
}

/// 当前页自带底色（艺人页、专辑页）时，让底部导航与迷你播放栏按该底色取深浅主题，
/// 并把表面色换成页面底色；对标 Apple Music 的 FloatingElementColorScheme（亮度 < 0.43 视为深色，
/// 250ms 过渡，离开页面后恢复应用主题）。
class _BackdropTheme extends StatelessWidget {
  final Color? backdrop;
  final Widget child;

  const _BackdropTheme({required this.backdrop, required this.child});

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context);
    final appearance = context.watch<AppearanceProvider?>();
    // 只对底色做补间：整份 ThemeData 互相 lerp 会在文字样式 inherit 不一致时断言失败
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

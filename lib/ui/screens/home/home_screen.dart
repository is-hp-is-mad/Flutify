import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../l10n/l10n.dart';
import '../../../models/home_feed.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/spotify_provider.dart';
import '../../../services/spotify_api_service.dart';
import '../../../theme/flutify_tokens.dart';
import '../../navigation/app_routes.dart';
import '../../shell/desktop/desktop_window.dart';
import '../../shell/shell_breakpoints.dart';
import '../../widgets/content_bottom_spacer.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/hyper_surface.dart';
import '../../widgets/toast/app_toast.dart';
import '../../widgets/user_avatar.dart';
import '../auth/login_screen.dart';
import 'widgets/home_chip_bar.dart';
import 'widgets/home_feed_grid.dart';
import 'widgets/home_shelf.dart';
import 'widgets/home_shortcuts_grid.dart';
import 'widgets/home_skeleton.dart';
import 'widgets/home_top_gradient.dart';

/// Home: the same home query as the official Spotify client, restoring the
/// sections as they are.
///
/// Top to bottom:
/// 1. Filter chips (pinned; on phones with an avatar on the left that opens
///    Settings when tapped);
/// 2. Shortcut grid (up to 8);
/// 3. Sections: regular shelves / recently played / recommendation feed grid
///    (in the server's order).
///
/// Only subscribes to home data and loading state; playback state is always
/// accessed via read, so home does not rebuild during playback.
class HomeScreen extends StatefulWidget {
  final VoidCallback onOpenSettings;

  const HomeScreen({super.key, required this.onOpenSettings});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  /// Dominant cover color while hovering a shortcut: only drives the top
  /// gradient (a ValueListenable avoids rebuilding the whole page).
  final ValueNotifier<Color?> _hoverTint = ValueNotifier(null);

  /// Vertical scroll offset of the list: smoothly drives the mobile status
  /// bar takeover
  final ValueNotifier<double> _scrollOffset = ValueNotifier(0);
  late final AppLifecycleListener _lifecycle;
  Timer? _resumeRetry;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: _retryAfterResume,
      onInactive: () => _resumeRetry?.cancel(),
    );
  }

  // A locked phone can block the app's DNS even though the network is up.
  // Give the OS time to restore access, then retry only an empty failed feed.
  void _retryAfterResume() {
    _resumeRetry?.cancel();
    final provider = context.read<SpotifyProvider>();
    final failure = provider.homeError;
    if (failure == null || failure.updateRequired || failure.status != null) {
      return;
    }
    _resumeRetry = Timer(const Duration(milliseconds: 800), () {
      if (!mounted ||
          !provider.home.isEmpty ||
          provider.isLoadingFeed ||
          provider.homeError != failure ||
          !context.read<SpotifyApiService>().isConfigured ||
          context.read<AuthProvider>().sessionExpired) {
        return;
      }
      unawaited(provider.refreshHome());
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _resumeRetry?.cancel();
    _hoverTint.dispose();
    _scrollOffset.dispose();
    super.dispose();
  }

  void _setHoverTint(Color? color) {
    if (_hoverTint.value != color) _hoverTint.value = color;
  }

  Future<void> _refresh() async {
    if (!context.read<SpotifyApiService>().isConfigured) return;
    final provider = context.read<SpotifyProvider>();
    await provider.refreshHome();
    if (!mounted || provider.homeError == null || provider.isLoadingFeed) {
      return;
    }
    final expired = context.read<AuthProvider>().sessionExpired;
    AppToast.show(
      context,
      expired
          ? context.l10n.authSessionExpiredMessage
          : provider.homeError!.updateRequired
          ? context.l10n.homeUpdateRequired
          : context.l10n.homeRefreshFailed,
      tone: ToastTone.error,
      actionLabel: expired ? context.l10n.authSignInAgain : null,
      onAction: expired ? () => LoginScreen.signInAgain(context) : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final desktop = ShellBreakpoints.isDesktop(
      MediaQuery.sizeOf(context).width,
    );
    final home = context.select<SpotifyProvider, HomeFeed>((s) => s.home);
    final facet = context.select<SpotifyProvider, String>((s) => s.homeFacet);
    final loading = context.select<SpotifyProvider, bool>(
      (s) => s.isLoadingFeed,
    );
    final provider = context.read<SpotifyProvider>();
    final statusBar = MediaQuery.paddingOf(context).top;
    // Soft glass: the list runs on behind the status bar and fades out there;
    // other materials end it below the status bar
    final underStatusBar = !desktop && context.tokens.hyperMaterial;

    return Scaffold(
      body: Stack(
        children: [
          // Top gradient (official desktop effect): takes its color from the
          // hovered shortcut's cover and stays fixed at the top without
          // scrolling
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: HomeTopGradient.extent,
            child: HomeTopGradient(tint: _hoverTint),
          ),
          SafeArea(
            top: !underStatusBar,
            bottom: false,
            child: NotificationListener<ScrollNotification>(
              onNotification: (notification) {
                if (notification.metrics.axis == Axis.vertical) {
                  _scrollOffset.value = notification.metrics.pixels;
                }
                return false;
              },
              child: RefreshIndicator(
                onRefresh: _refresh,
                edgeOffset: underStatusBar ? statusBar : 0,
                child: CustomScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    if (underStatusBar)
                      SliverToBoxAdapter(child: SizedBox(height: statusBar)),
                    HomeChipBar(
                      chips: home.chips,
                      selected: facet,
                      onSelected: provider.selectHomeFacet,
                      pinned: false,
                      trailing: IconButton(
                        tooltip: context.l10n.homeRefresh,
                        onPressed:
                            loading ||
                                !context.read<SpotifyApiService>().isConfigured
                            ? null
                            : _refresh,
                        icon: const Icon(Icons.refresh_rounded),
                        iconSize: 20,
                        visualDensity: VisualDensity.compact,
                      ),
                      leading: desktop
                          ? null
                          : Semantics(
                              button: true,
                              label: context.l10n.commonSettings,
                              child: MouseRegion(
                                cursor: SystemMouseCursors.click,
                                child: GestureDetector(
                                  onTap: widget.onOpenSettings,
                                  child: const UserAvatar(size: 36),
                                ),
                              ),
                            ),
                    ),
                    ..._content(
                      context,
                      home: home,
                      facet: facet,
                      loading: loading,
                      desktop: desktop,
                    ),
                    const ContentBottomSpacer(),
                  ],
                ),
              ),
            ),
          ),
          // Mobile status bar takes over naturally (fully clear with no cut
          // when unscrolled at the top, smoothly fading in when scrolling
          // up)
          if (!desktop)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: underStatusBar ? statusBar : statusBar + 20,
              child: ValueListenableBuilder<double>(
                valueListenable: _scrollOffset,
                builder: (context, offset, _) {
                  final t = (offset / 36.0).clamp(0.0, 1.0);
                  if (t <= 0.001) return const SizedBox.shrink();
                  return IgnorePointer(
                    child: underStatusBar
                        ? HyperAppBarBackground(
                            tintColor: theme.scaffoldBackgroundColor,
                            opacity: t,
                          )
                        : Opacity(
                            opacity: t,
                            child: _StatusBarBlur(
                              color: theme.scaffoldBackgroundColor,
                            ),
                          ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _content(
    BuildContext context, {
    required HomeFeed home,
    required String facet,
    required bool loading,
    required bool desktop,
  }) {
    final l10n = context.l10n;

    if (!context.read<SpotifyApiService>().isConfigured) {
      return [
        SliverToBoxAdapter(
          child: EmptyState(
            icon: Icons.lock_outline_rounded,
            title: l10n.detailSignInRequired,
            actionLabel: l10n.shellSignIn,
            onAction: () => LoginScreen.open(context),
          ),
        ),
      ];
    }
    if (home.isEmpty && loading) {
      return [SliverToBoxAdapter(child: HomeSkeleton(desktop: desktop))];
    }
    // When the refresh credential is revoked every request fails, so prompt
    // to sign in again instead of "check the network"
    if (home.isEmpty &&
        context.select<AuthProvider, bool>((a) => a.sessionExpired)) {
      return [
        SliverToBoxAdapter(
          child: EmptyState(
            icon: Icons.lock_clock_outlined,
            title: l10n.authSessionExpiredTitle,
            message: l10n.authSessionExpiredMessage,
            actionLabel: l10n.authSignInAgain,
            onAction: () => LoginScreen.signInAgain(context),
          ),
        ),
      ];
    }
    if (home.isEmpty) {
      final homeError = context.select<SpotifyProvider, HomeFailure?>(
        (s) => s.homeError,
      );
      final failed = homeError != null;
      return [
        SliverToBoxAdapter(
          child: EmptyState(
            icon: failed
                ? Icons.wifi_off_rounded
                : Icons.library_music_outlined,
            title: failed ? l10n.homeLoadFailedTitle : l10n.homeEmptyTitle,
            message: switch (homeError) {
              null => l10n.homeEmptyMessage,
              (updateRequired: true, status: _) => l10n.homeUpdateRequired,
              (status: final int code, updateRequired: _) =>
                '${l10n.homeLoadFailedMessage} (HTTP $code)',
              _ => l10n.homeLoadFailedMessage,
            },
            actionLabel: l10n.commonRetry,
            onAction: _refresh,
          ),
        ),
      ];
    }

    // While switching filter chips, the old content is translucent to show
    // it is refreshing
    return [
      for (final sliver in _sections(
        context,
        home,
        facet: facet,
        desktop: desktop,
      ))
        SliverAnimatedOpacity(
          opacity: loading ? 0.5 : 1,
          duration: const Duration(milliseconds: 200),
          sliver: sliver,
        ),
    ];
  }

  /// Section -> sliver: consecutive shelves merge into one lazy list (of 30+
  /// sections only the visible few are built); the recommendation feed gets
  /// its own grid.
  List<Widget> _sections(
    BuildContext context,
    HomeFeed home, {
    required String facet,
    required bool desktop,
  }) {
    final slivers = <Widget>[
      if (home.shortcuts.isNotEmpty)
        HomeShortcutsGrid(
          items: home.shortcuts,
          desktop: desktop,
          onHoverTint: _setHoverTint,
        ),
    ];
    var shelves = <HomeSection>[];

    void flushShelves() {
      if (shelves.isEmpty) return;
      final batch = shelves;
      slivers.add(
        SliverList.builder(
          itemCount: batch.length,
          itemBuilder: (context, index) => HomeShelf(
            section: batch[index],
            desktop: desktop,
            onShowAll: () =>
                AppRoutes.openHomeSection(context, batch[index], facet: facet),
          ),
        ),
      );
      shelves = [];
    }

    for (final section in home.sections) {
      if (section.kind == HomeSectionKind.feed) {
        flushShelves();
        slivers.add(HomeFeedGrid(section: section, desktop: desktop));
      } else {
        shelves.add(section);
      }
    }
    flushShelves();
    return slivers;
  }
}

/// Status bar background of the materials other than soft glass: bands whose
/// blur shrinks downwards, under a tint fading the same way.
class _StatusBarBlur extends StatelessWidget {
  final Color color;

  const _StatusBarBlur({required this.color});

  static const List<double> _bandRadii = [60, 52, 44, 36, 28, 20, 12, 4];
  static const List<double> _tintAlpha = [0.90, 0.78, 0.55, 0.25, 0.0];
  static const List<double> _tintStops = [0, 0.48, 0.70, 0.88, 1.0];

  @override
  Widget build(BuildContext context) {
    final solid = ColoredBox(color: color);
    if (HyperBlendSurface.solidOnly(context)) return solid;
    return ValueListenableBuilder<bool>(
      valueListenable: DesktopWindow.fullscreenTransition,
      builder: (context, transitioning, _) {
        if (transitioning) return solid;
        return Stack(
          fit: StackFit.expand,
          children: [
            BackdropGroup(
              child: Column(
                children: [
                  for (final radius in _bandRadii)
                    Expanded(
                      child: ClipRect(
                        child: BackdropFilter.grouped(
                          filter: ImageFilter.blur(
                            sigmaX: HyperBlendSurface.blurSigma(radius),
                            sigmaY: HyperBlendSurface.blurSigma(radius),
                            tileMode: TileMode.mirror,
                          ),
                          child: const SizedBox.expand(),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    for (final a in _tintAlpha) color.withValues(alpha: a),
                  ],
                  stops: _tintStops,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:hyper_glass/hyper_ui.dart'
    show HyperBottomBar, HyperBottomBarItem;

import '../../../core/platform/flutify_platform.dart';
import '../../../l10n/l10n.dart';
import '../../../theme/flutify_tokens.dart';
import '../../widgets/hyper_surface.dart';
import '../../widgets/mini_player.dart';
import '../desktop/desktop_window.dart';
import 'android_floating_bar.dart';
import 'immersive_bar_host.dart';
import 'ios_glass_navigation.dart';

/// Mobile bottom area: a floating capsule mini player + a floating pill-shaped
/// liquid-glass bottom navigation (iOS style).
///
/// Use with `Scaffold(extendBody: true)`: content scrolled under the navigation
/// pill shows through the blur. The gradient mask sits in the navigation area
/// so no rectangular white edge appears below the mini player. The total height
/// reaches pages via MediaQuery's bottom padding (see ContentBottomSpacer).
/// iOS shares the scrollable bar across all materials when enabled.
class MobileBottomBar extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  /// Collapse state driven by page scrolling; only used by
  /// [AndroidFloatingBar].
  final FloatingBarFold? fold;

  const MobileBottomBar({
    super.key,
    required this.selectedIndex,
    required this.onSelected,
    this.fold,
  });

  @override
  Widget build(BuildContext context) {
    if ((FlutifyPlatform.isIOS && fold != null) ||
        AndroidFloatingBar.enabled(context)) {
      return AndroidFloatingBar(
        selectedIndex: selectedIndex,
        onSelected: onSelected,
        fold: fold,
      );
    }
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const MiniPlayer(),
        const SizedBox(height: 10),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                colorScheme.surface.withAlpha(0),
                colorScheme.surface.withAlpha(120),
              ],
            ),
          ),
          child: _GlassNavigationPill(
            selectedIndex: selectedIndex,
            onSelected: onSelected,
          ),
        ),
      ],
    );
  }
}

/// Floating navigation pill: blur + surface color fill + a hairline border + a
/// soft shadow, floating above the content.
class _GlassNavigationPill extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  const _GlassNavigationPill({
    required this.selectedIndex,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = colorScheme.brightness == Brightness.dark;
    final l10n = context.l10n;
    final tokens = context.tokens;
    // The background opacity follows the "Glass opacity" setting (default 0.3 →
    // dark 175 / light 205). Light mode needs a higher opacity, otherwise dark
    // content on a white background makes the icons hard to make out.
    final alpha =
        (isDark
                ? 120 + tokens.glassOpacity * 185
                : 150 + tokens.glassOpacity * 183)
            .clamp(0, 250)
            .round();
    final sigma = tokens.glassSigma * 0.8;
    final bottomSafe = MediaQuery.paddingOf(context).bottom;

    // HarmonyOS immersive light: the system's bar, exactly over [bar].
    Widget systemBar(Widget bar) => tokens.useImmersiveGlass
        ? ImmersiveBarHost(
            index: selectedIndex,
            labels: [l10n.navHome, l10n.navSearch, l10n.navLibrary],
            onSelected: onSelected,
            child: bar,
          )
        : bar;

    if (tokens.useNativeGlass) {
      return IosGlassNavigation(index: selectedIndex, onSelected: onSelected);
    }
    if (tokens.hyperMaterial) {
      return Padding(
        padding: EdgeInsets.only(bottom: bottomSafe + 12),
        child: HyperBottomBar(
          index: selectedIndex,
          onChanged: onSelected,
          gradientBackground: false,
          surface: (child) => systemBar(
            HyperBlendSurface(
              material: HyperBlendSurface.bar(context),
              borderRadius: BorderRadius.circular(32),
              bloom: HyperBlendSurface.barBloom(context),
              shadow: true,
              child: child,
            ),
          ),
          items: [
            HyperBottomBarItem(
              l10n.navHome,
              Icons.home_outlined,
              Icons.home_filled,
            ),
            HyperBottomBarItem(
              l10n.navSearch,
              Icons.search_rounded,
              Icons.search_rounded,
            ),
            HyperBottomBarItem(
              l10n.navLibrary,
              Icons.library_music_outlined,
              Icons.library_music_rounded,
            ),
          ],
        ),
      );
    }

    final nav = NavigationBar(
      height: 64,
      selectedIndex: selectedIndex,
      onDestinationSelected: onSelected,
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      elevation: 0,
      destinations: [
        NavigationDestination(
          icon: const Icon(Icons.home_outlined),
          selectedIcon: const Icon(Icons.home_filled),
          label: l10n.navHome,
        ),
        NavigationDestination(
          icon: const Icon(Icons.search_rounded),
          selectedIcon: const Icon(Icons.search_rounded),
          label: l10n.navSearch,
        ),
        NavigationDestination(
          icon: const Icon(Icons.library_music_outlined),
          selectedIcon: const Icon(Icons.library_music_rounded),
          label: l10n.navLibrary,
        ),
      ],
    );

    final pill = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(isDark ? 70 : 30),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(999),
        // Narrow-window desktop mode is hit by the same full-screen switch
        // crash, so pause the blur during the transition (same as
        // LiquidGlass).
        child: ValueListenableBuilder<bool>(
          valueListenable: DesktopWindow.fullscreenTransition,
          builder: (context, transitioning, _) {
            final fill = DecoratedBox(
              decoration: BoxDecoration(
                color: colorScheme.surface.withAlpha(alpha),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: colorScheme.outlineVariant.withAlpha(110),
                  width: 0.5,
                ),
              ),
              // The safe area is already left outside the pill, so
              // NavigationBar shouldn't pad its bottom again internally.
              child: MediaQuery.removePadding(
                context: context,
                removeBottom: true,
                child: nav,
              ),
            );
            // Battery saver behaves like LiquidGlass: no copying or blurring
            // of what's underneath. The bottom bar sits over every page's
            // scrolling content, and with blur on, every scroll frame has to
            // sample and blur once, a constant cost on Android.
            if (transitioning || tokens.powerSaving) return fill;
            return BackdropFilter(
              filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
              child: fill,
            );
          },
        ),
      ),
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, bottomSafe + 12),
      child: systemBar(pill),
    );
  }
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../tv/tv_markers.dart';
import '../../widgets/connect/connect_actions.dart';
import '../../widgets/connect/remote_player_bar.dart';
import '../../widgets/desktop_player_bar.dart';
import '../panel_surface.dart';
import '../shell_breakpoints.dart';
import '../shell_layout_controller.dart';
import 'desktop_top_bar.dart';
import 'library_sidebar.dart';
import 'now_playing_panel.dart';
import 'panel_resize_handle.dart';

/// Three-column desktop layout (new Spotify desktop layout + MD3E styling).
///
/// ```
/// ┌ Top bar (custom title bar) ──────────────────────────┐
/// │ Library ┆ Content (nested Navigator)   │ Now playing │
/// ├ Player bar ──────────────────────────────────────────┤
/// ```
/// Breakpoints (see [ShellBreakpoints]):
/// - < 1100: the library is forced to collapse to 72px and the collapse button
///   is disabled;
/// - < 1280: the right panel is closed by default and, when opened, floats over
///   the right side of the content (with a shadow) without squeezing it;
/// - >= 1280: the right panel docks as a third column.
class DesktopShell extends StatelessWidget {
  final Widget pages;
  final DesktopTopBar topBar;

  const DesktopShell({super.key, required this.pages, required this.topBar});

  /// Width of desktop toasts (SnackBar): centered horizontally rather than
  /// spanning the whole window.
  static const double toastWidth = 440;

  /// Caches the "with desktop toast width" theme per base theme: this widget
  /// rebuilds every frame while a sidebar is dragged, and creating a new
  /// ThemeData each time would rebuild every theme-dependent descendant too.
  static final Expando<ThemeData> _toastThemes = Expando('desktopToastTheme');

  static ThemeData _withToastWidth(ThemeData base) =>
      _toastThemes[base] ??= base.copyWith(
        snackBarTheme: base.snackBarTheme.copyWith(width: toastWidth),
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final layout = context.watch<ShellLayoutController>();
    const gutter = ShellBreakpoints.gutter;

    // The player bar is a floating liquid-glass capsule (iOS style): extendBody
    // lets the three columns extend to the bottom of the window so the capsule
    // shows the content behind it through the blur. The capsule's reserved
    // height reaches pages via MediaQuery's bottom padding (ContentBottomSpacer
    // uses it to leave room at the end of scrolling, same mechanism as on
    // mobile).
    final barReserved = ConnectActions.showRemote(context)
        ? RemotePlayerBar.reservedHeight
        : DesktopPlayerBar.reservedHeight;
    final media = MediaQuery.of(context);

    // Toast placement follows the current layout instead of being fixed from
    // the window width at the moment it pops up:
    // - with the player bar as bottomNavigationBar, Scaffold places floating
    //   toasts above it automatically;
    // - the width comes from the theme, so when the window is narrower than it
    //   Scaffold switches to full width, and no desktop margins linger after
    //   switching to the phone layout.
    return Theme(
      data: _withToastWidth(theme),
      child: Scaffold(
        backgroundColor: colorScheme.surfaceContainerLowest,
        extendBody: true,
        bottomNavigationBar: const TvChrome(
          player: true,
          child: DesktopPlayerBar(),
        ),
        body: MediaQuery(
          data: media.copyWith(
            padding: media.padding.copyWith(bottom: barReserved),
          ),
          child: Column(
            children: [
              TvChrome(child: topBar),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final width = constraints.maxWidth;
                    final forcedCompact =
                        width < ShellBreakpoints.sidebarExpandable;
                    final compact = forcedCompact || layout.sidebarCollapsed;
                    final sidebarWidth = compact
                        ? ShellBreakpoints.sidebarCollapsed
                        : layout.sidebarWidth;
                    final rightOpen = layout.rightPanelVisible;
                    final rightDocked = layout.docked;

                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: gutter),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOutCubic,
                            width: sidebarWidth,
                            // While the width animates, pick the layout from
                            // the actual width: below the minimum expanded
                            // width always draw the collapsed style, so the
                            // expanded layout never gets squeezed into an
                            // overflow.
                            child: LayoutBuilder(
                              builder: (context, box) => TvChrome(
                                child: LibrarySidebar(
                                  compact:
                                      compact ||
                                      box.maxWidth <
                                          ShellBreakpoints.sidebarMin,
                                  onToggleCompact: forcedCompact
                                      ? null
                                      : layout.toggleSidebar,
                                ),
                              ),
                            ),
                          ),
                          if (compact)
                            const SizedBox(width: gutter)
                          else
                            PanelResizeHandle(
                              onDrag: (dx) => layout.setSidebarWidth(
                                layout.sidebarWidth + dx,
                              ),
                              onDragEnd: () => layout.setSidebarWidth(
                                layout.sidebarWidth,
                                persist: true,
                              ),
                            ),
                          Expanded(
                            child: Stack(
                              children: [
                                Positioned.fill(
                                  child: PanelSurface(child: pages),
                                ),
                                // Narrow window: the right panel floats over
                                // the content; tap outside it or press Esc to
                                // close.
                                if (rightOpen && !rightDocked)
                                  Positioned.fill(
                                    child: GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onTap: layout.closeRightPanel,
                                    ),
                                  ),
                                if (rightOpen && !rightDocked)
                                  Positioned(
                                    top: 0,
                                    bottom: 0,
                                    right: 0,
                                    width: ShellBreakpoints.nowPlayingWidth,
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        borderRadius: PanelSurface.radiusOf(
                                          context,
                                        ),
                                        boxShadow: [
                                          BoxShadow(
                                            color: Colors.black.withAlpha(90),
                                            blurRadius: 32,
                                            offset: const Offset(-8, 0),
                                          ),
                                        ],
                                      ),
                                      child: CallbackShortcuts(
                                        bindings: {
                                          const SingleActivator(
                                            LogicalKeyboardKey.escape,
                                          ): layout.closeRightPanel,
                                        },
                                        child: PopScope(
                                          canPop: !layout.backClosesPanel,
                                          // Once every other handler of this
                                          // press has seen the panel open
                                          onPopInvokedWithResult: (didPop, _) {
                                            if (didPop) return;
                                            if (!layout.backClosesPanel) return;
                                            scheduleMicrotask(
                                              layout.closeRightPanel,
                                            );
                                          },
                                          child: const Focus(
                                            autofocus: true,
                                            child: NowPlayingPanel(),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          if (rightOpen && rightDocked) ...[
                            const SizedBox(width: gutter),
                            const SizedBox(
                              width: ShellBreakpoints.nowPlayingWidth,
                              child: NowPlayingPanel(),
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

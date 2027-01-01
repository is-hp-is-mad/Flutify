import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/platform/tv_mode.dart';
import '../../../l10n/l10n.dart';
import '../../../providers/auth_provider.dart';
import '../../navigation/content_history.dart';
import '../../widgets/keyboard_shortcuts.dart';
import '../../widgets/user_avatar.dart';
import 'desktop_window.dart';
import 'window_caption_buttons.dart';

/// Desktop top bar (merged with the window title bar, 56 high).
///
/// Layout: `‹ ›` back / forward ─── [⌂] [ 🔍 search box  Ctrl K ] ─── avatar ·
/// (window button area)
/// - Empty space drags the window, double-click maximizes ([WindowDragArea]);
/// - The search box is centered and typing switches to the search page;
///   `Ctrl K` (`⌘K` on macOS) focuses it;
/// - The avatar opens settings (the account card is at the top of settings);
/// - Back / forward, home, the search box and the avatar are all 40px high,
///   sharing a center line with the native traffic lights.
///
/// macOS: the native traffic lights float at the top left of the window. The
/// native side aligns them to a 20pt inset (top/bottom equal to the left) and
/// to the center line of the 40px controls (see
/// macos/Runner/TrafficLightAligner.swift); the left side of the top bar leaves
/// [DesktopWindow.macTrafficLightsInset] of room for them. The top right no
/// longer reserves space for custom window buttons (macOS doesn't render them).
class DesktopTopBar extends StatelessWidget {
  final ContentHistory history;
  final bool homeSelected;
  final VoidCallback onHome;
  final TextEditingController searchController;
  final FocusNode searchFocus;
  final ValueChanged<String> onSearchChanged;
  final ValueChanged<String> onSearchSubmitted;
  final VoidCallback onSearchActivated;
  final VoidCallback onOpenSettings;

  const DesktopTopBar({
    super.key,
    required this.history,
    required this.homeSelected,
    required this.onHome,
    required this.searchController,
    required this.searchFocus,
    required this.onSearchChanged,
    required this.onSearchSubmitted,
    required this.onSearchActivated,
    required this.onOpenSettings,
  });

  static const double height = 56;

  /// Shared height of the top bar's interactive controls (back / forward, home,
  /// search box, avatar).
  static const double controlSize = 40;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final macButtons = DesktopWindow.macNativeWindow;
    return SizedBox(
      height: height,
      child: Stack(
        children: [
          // The window drag area only receives events on empty space; it must
          // not be an ancestor of the text field and compete in the text
          // selection gesture arena.
          const Positioned.fill(
            child: WindowDragArea(child: SizedBox.expand()),
          ),
          Row(
            children: [
              // The native macOS traffic lights float at the top left; leave
              // room for them.
              SizedBox(
                width: macButtons
                    ? DesktopWindow.macTrafficLightsInsetOf(context)
                    : 16,
              ),
              ListenableBuilder(
                listenable: history,
                builder: (context, _) => Row(
                  children: [
                    _RoundIconButton(
                      icon: Icons.chevron_left_rounded,
                      tooltip: l10n.shellBack,
                      onPressed: history.canGoBack ? history.back : null,
                    ),
                    const SizedBox(width: 8),
                    _RoundIconButton(
                      icon: Icons.chevron_right_rounded,
                      tooltip: l10n.shellForward,
                      onPressed: history.canGoForward ? history.forward : null,
                    ),
                  ],
                ),
              ),
              // Middle area: home button + search box centered as a group; the
              // empty space on both sides is drag area.
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Row(
                        children: [
                          _HomeButton(
                            selected: homeSelected,
                            onPressed: onHome,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _SearchField(
                              controller: searchController,
                              focusNode: searchFocus,
                              onChanged: onSearchChanged,
                              onSubmitted: onSearchSubmitted,
                              onActivated: onSearchActivated,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              _AccountButton(onPressed: onOpenSettings),
              // WindowFrame floats the window buttons at the top right (visible
              // on every page); this only reserves their space. macOS uses the
              // native traffic lights and has no custom buttons, so nothing is
              // reserved there.
              SizedBox(
                width: DesktopWindow.enabled && !macButtons
                    ? 8 + WindowCaptionButtons.width
                    : 16,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 40px round icon button (back / forward); dimmed when disabled.
class _RoundIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  const _RoundIconButton({
    required this.icon,
    required this.tooltip,
    this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return IconButton(
      icon: Icon(icon, size: 22),
      tooltip: tooltip,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        fixedSize: const Size.square(DesktopTopBar.controlSize),
        minimumSize: const Size.square(DesktopTopBar.controlSize),
        padding: EdgeInsets.zero,
        backgroundColor: colorScheme.surfaceContainerHigh,
        foregroundColor: colorScheme.onSurface,
        disabledBackgroundColor: colorScheme.surfaceContainerHigh.withAlpha(
          140,
        ),
        disabledForegroundColor: colorScheme.onSurfaceVariant.withAlpha(110),
      ),
    );
  }
}

/// 40px home button: filled icon when selected.
class _HomeButton extends StatelessWidget {
  final bool selected;
  final VoidCallback onPressed;

  const _HomeButton({required this.selected, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return IconButton(
      icon: Icon(selected ? Icons.home_filled : Icons.home_outlined, size: 22),
      tooltip: context.l10n.shellHome,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        fixedSize: const Size.square(DesktopTopBar.controlSize),
        backgroundColor: colorScheme.surfaceContainerHigh,
        foregroundColor: selected
            ? colorScheme.onSurface
            : colorScheme.onSurfaceVariant,
      ),
    );
  }
}

/// Pill-shaped search field: background lightens and a border appears on hover
/// or focus; shows the shortcut hint when empty and unfocused.
class _SearchField extends StatefulWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onActivated;

  const _SearchField({
    required this.controller,
    required this.focusNode,
    required this.onChanged,
    required this.onSubmitted,
    required this.onActivated,
  });

  @override
  State<_SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<_SearchField> {
  bool _hover = false;

  @override
  void initState() {
    super.initState();
    widget.focusNode.addListener(_onFocus);
    widget.controller.addListener(_rebuild);
  }

  @override
  void dispose() {
    widget.focusNode.removeListener(_onFocus);
    widget.controller.removeListener(_rebuild);
    super.dispose();
  }

  void _rebuild() => setState(() {});

  void _onFocus() {
    if (widget.focusNode.hasFocus) widget.onActivated();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final l10n = context.l10n;
    final focused = widget.focusNode.hasFocus;
    final hasText = widget.controller.text.isNotEmpty;

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        height: DesktopTopBar.controlSize,
        decoration: ShapeDecoration(
          color: _hover || focused
              ? colorScheme.surfaceContainerHighest
              : colorScheme.surfaceContainerHigh,
          shape: StadiumBorder(
            side: BorderSide(
              color: focused
                  ? colorScheme.onSurface
                  : (_hover ? colorScheme.outlineVariant : Colors.transparent),
              width: focused ? 2 : 1,
            ),
          ),
        ),
        child: Row(
          children: [
            const SizedBox(width: 12),
            Icon(
              Icons.search_rounded,
              size: 22,
              color: focused
                  ? colorScheme.onSurface
                  : colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: widget.controller,
                focusNode: widget.focusNode,
                textInputAction: TextInputAction.search,
                onChanged: widget.onChanged,
                onSubmitted: widget.onSubmitted,
                style: theme.textTheme.bodyLarge?.copyWith(
                  fontWeight: FontWeight.w500,
                ),
                decoration: InputDecoration(
                  hintText: l10n.searchHint,
                  filled: false,
                  isCollapsed: true,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ),
            if (hasText)
              IconButton(
                icon: const Icon(Icons.close_rounded, size: 20),
                tooltip: l10n.commonClear,
                color: colorScheme.onSurfaceVariant,
                onPressed: () {
                  widget.controller.clear();
                  widget.onChanged('');
                  widget.focusNode.requestFocus();
                },
              )
            else if (!focused && !TvMode.isActive)
              Container(
                margin: const EdgeInsets.only(right: 12),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  border: Border.all(color: colorScheme.outlineVariant),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  // macOS shows ⌘K (see PlatformShortcuts); other platforms
                  // show Ctrl K.
                  PlatformShortcuts.hintText(l10n.shellSearchShortcut),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
            if (hasText) const SizedBox(width: 4),
          ],
        ),
      ),
    );
  }
}

/// Top-right avatar: the account avatar when signed in (or the first letter of
/// the display name if there is no avatar), a person icon when signed out.
class _AccountButton extends StatelessWidget {
  final VoidCallback onPressed;

  const _AccountButton({required this.onPressed});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final (signedIn, name) = context.select<AuthProvider, (bool, String)>(
      (a) => (a.isSignedIn, a.displayName),
    );

    return Tooltip(
      message: signedIn && name.isNotEmpty
          ? name
          : context.l10n.shellAccountMenu,
      child: IconButton(
        onPressed: onPressed,
        icon: const UserAvatar(size: 28),
        style: IconButton.styleFrom(
          fixedSize: const Size.square(DesktopTopBar.controlSize),
          backgroundColor: colorScheme.surfaceContainerHigh,
          padding: EdgeInsets.zero,
        ),
      ),
    );
  }
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';

import '../../../l10n/l10n.dart';
import '../../../models/shortcut_settings.dart';
import '../../../providers/preferences_provider.dart';
import '../../widgets/connect/playback_shortcuts.dart';
import '../../widgets/keyboard_shortcuts.dart';
import 'desktop_window.dart';

/// Menu actions that depend on the main UI; [MainShell] registers them into
/// [MacMenuBar.actions] when mounted and clears them when unmounted.
///
/// The menu bar itself sits at the app root and stays for the whole run
/// (unmounting [PlatformMenuBar] would clear the system menu, taking ⌘Q / ⌘H
/// with it); while the main UI is absent these items show as disabled.
class MacMenuActions {
  /// "Search": focuses the desktop top bar search box (gaining focus switches
  /// to the search page).
  final VoidCallback onSearch;

  /// "Back / Forward": the content navigation history of the current tab.
  final VoidCallback onBack;
  final VoidCallback onForward;

  /// "Home": switches to the home tab.
  final VoidCallback onHome;

  /// "Settings…": opens the settings page.
  final VoidCallback onOpenSettings;

  /// "Full-screen lyrics" (⌘⇧F): opens immersive lyrics. On Mac keyboards F11
  /// defaults to "Show Desktop", so F11 needs fn.
  final VoidCallback onImmersive;

  /// Playback menu: the same set of actions as the in-page [PlaybackShortcuts]
  /// (in remote mode they are routed to the other device as well).
  final VoidCallback onTogglePlayPause;
  final PlaybackShortcutActions playback;

  const MacMenuActions({
    required this.onSearch,
    required this.onBack,
    required this.onForward,
    required this.onHome,
    required this.onOpenSettings,
    required this.onImmersive,
    required this.onTogglePlayPause,
    required this.playback,
  });
}

/// macOS native menu bar ([PlatformMenuBar] rendered into the system menu bar).
///
/// Mounted in MaterialApp.builder and kept for the whole run; only active in
/// real macOS desktop runs ([DesktopWindow.macNativeWindow]). On Windows /
/// Linux / mobile / widget tests it returns [child] unchanged and uses no
/// platform channel.
///
/// Menu structure and actions:
/// - "Flutify" app menu: the system-provided About / Services / Hide / Quit,
///   plus "Settings…" (⌘,);
/// - "Edit": Undo / Redo / Cut / Copy / Paste / Select All (see [_EditMenu]);
/// - "Playback": play / pause, previous, next, volume, shuffle, repeat;
/// - "Navigate": back / forward / home / search, matching the same in-page
///   shortcuts;
/// - "Window": the system-provided Minimize / Zoom / Enter Full Screen, plus
///   "Close" (⌘W, going down the same hide-not-destroy path as the red button),
///   "Flutify" (⌘0, brings back the hidden main window) and "Full-screen
///   lyrics" (⌘⇧F).
///
/// Items that act on the main window (settings, search, full-screen lyrics)
/// bring the window back to the front first: the red button only hides the
/// window, so the app is still running and the menu bar keeps working.
class MacMenuBar extends StatefulWidget {
  final Widget child;

  /// Actions registered by the main UI; when null, the items that depend on the
  /// main UI are disabled.
  static final ValueNotifier<MacMenuActions?> actions = ValueNotifier(null);

  const MacMenuBar({super.key, required this.child});

  @override
  State<MacMenuBar> createState() => _MacMenuBarState();
}

class _MacMenuBarState extends State<MacMenuBar> {
  List<PlatformMenuItem>? _menus;

  /// The menu is cached per locale and registered actions and only rebuilt when
  /// either changes, so frequent rebuilds such as window dragging don't keep
  /// serializing the menu over the native channel.
  Locale? _menuLocale;
  ShortcutSettings? _menuKeys;
  MacMenuActions? _menuActions;

  @override
  void initState() {
    super.initState();
    MacMenuBar.actions.addListener(_onActionsChanged);
  }

  @override
  void dispose() {
    MacMenuBar.actions.removeListener(_onActionsChanged);
    super.dispose();
  }

  /// Registration / unregistration happens while the main UI mounts and
  /// unmounts (during build, with the tree locked), so the menu rebuild is
  /// deferred until after the frame.
  void _onActionsChanged() {
    if (!DesktopWindow.macNativeWindow) return;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (mounted) setState(_rebuildMenus);
      })
      ..scheduleFrame();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Don't build the menu outside native macOS window mode (other platforms /
    // tests).
    if (!DesktopWindow.macNativeWindow) return;
    context.watch<PreferencesProvider?>(); // menu key labels follow rebinds
    _rebuildMenus();
  }

  void _rebuildMenus() {
    final locale = Localizations.localeOf(context);
    final actions = MacMenuBar.actions.value;
    final keys = AppShortcuts.of(context);
    if (_menus == null ||
        _menuLocale != locale ||
        _menuKeys != keys ||
        !identical(_menuActions, actions)) {
      _menuLocale = locale;
      _menuKeys = keys;
      _menuActions = actions;
      _menus = _buildMenus(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!DesktopWindow.macNativeWindow) return widget.child;
    final menus = _menus;
    if (menus == null) return widget.child;
    return PlatformMenuBar(menus: menus, child: widget.child);
  }

  List<PlatformMenuItem> _buildMenus(BuildContext context) {
    final l10n = context.l10n;
    // The same set of actions as the in-page CallbackShortcuts, with matching
    // key bindings (for the ⌘ ones see PlatformShortcuts). The engine hands key
    // presses to Flutter first, and if an in-page binding matches the menu
    // doesn't fire; the menu items mainly provide a click target and show the
    // bindings.
    final shell = _menuActions;
    final playback = shell?.playback;
    final keys = AppShortcuts.of(context);
    SingleActivator? shortcut(AppShortcut action) =>
        AppShortcuts.activator(keys, action);

    List<PlatformMenuItem> provided(List<PlatformProvidedMenuItemType> types) =>
        [
          for (final type in types)
            if (PlatformProvidedMenuItem.hasMenu(type))
              PlatformProvidedMenuItem(type: type),
        ];

    return [
      // App menu: rendered by the system as the bold app-name menu.
      PlatformMenu(
        label: 'Flutify',
        menus: [
          PlatformMenuItemGroup(
            members: provided([PlatformProvidedMenuItemType.about]),
          ),
          PlatformMenuItemGroup(
            members: [
              PlatformMenuItem(
                label: l10n.menuSettings,
                shortcut: const SingleActivator(
                  LogicalKeyboardKey.comma,
                  meta: true,
                ),
                onSelected: shell == null
                    ? null
                    : () => _showWindowThen(shell.onOpenSettings),
              ),
            ],
          ),
          PlatformMenuItemGroup(
            members: provided([PlatformProvidedMenuItemType.servicesSubmenu]),
          ),
          PlatformMenuItemGroup(
            members: provided([
              PlatformProvidedMenuItemType.hide,
              PlatformProvidedMenuItemType.hideOtherApplications,
              PlatformProvidedMenuItemType.showAllApplications,
            ]),
          ),
          PlatformMenuItemGroup(
            members: provided([PlatformProvidedMenuItemType.quit]),
          ),
        ],
      ),
      _EditMenu.build(l10n),
      // Playback
      PlatformMenu(
        label: l10n.menuPlayback,
        menus: [
          PlatformMenuItemGroup(
            members: [
              // Space can't be a native menu shortcut (it would swallow spaces
              // typed into text fields), so the menu only keeps the click
              // target.
              PlatformMenuItem(
                label: l10n.shortcutPlayPause,
                onSelected: shell?.onTogglePlayPause,
              ),
              PlatformMenuItem(
                label: l10n.shortcutNext,
                shortcut: shortcut(AppShortcut.next),
                onSelected: playback?.next,
              ),
              PlatformMenuItem(
                label: l10n.shortcutPrevious,
                shortcut: shortcut(AppShortcut.previous),
                onSelected: playback?.previous,
              ),
            ],
          ),
          PlatformMenuItemGroup(
            members: [
              PlatformMenuItem(
                label: l10n.shortcutVolumeUp,
                shortcut: shortcut(AppShortcut.volumeUp),
                onSelected: playback?.volumeUp,
              ),
              PlatformMenuItem(
                label: l10n.shortcutVolumeDown,
                shortcut: shortcut(AppShortcut.volumeDown),
                onSelected: playback?.volumeDown,
              ),
            ],
          ),
          PlatformMenuItemGroup(
            members: [
              PlatformMenuItem(
                label: l10n.shortcutShuffle,
                shortcut: shortcut(AppShortcut.shuffle),
                onSelected: playback?.shuffle,
              ),
              PlatformMenuItem(
                label: l10n.shortcutRepeat,
                shortcut: shortcut(AppShortcut.repeat),
                onSelected: playback?.repeat,
              ),
            ],
          ),
        ],
      ),
      // Navigate
      PlatformMenu(
        label: l10n.menuNavigate,
        menus: [
          PlatformMenuItemGroup(
            members: [
              PlatformMenuItem(
                label: l10n.shortcutBack,
                shortcut: shortcut(AppShortcut.back),
                onSelected: shell?.onBack,
              ),
              PlatformMenuItem(
                label: l10n.shortcutForward,
                shortcut: shortcut(AppShortcut.forward),
                onSelected: shell?.onForward,
              ),
            ],
          ),
          PlatformMenuItemGroup(
            members: [
              PlatformMenuItem(
                label: l10n.shellHome,
                onSelected: shell?.onHome,
              ),
              PlatformMenuItem(
                label: l10n.shortcutSearch,
                shortcut: shortcut(AppShortcut.search),
                onSelected: shell == null
                    ? null
                    : () => _showWindowThen(shell.onSearch),
              ),
            ],
          ),
        ],
      ),
      // Window
      PlatformMenu(
        label: l10n.menuWindow,
        menus: [
          PlatformMenuItemGroup(
            members: provided([
              PlatformProvidedMenuItemType.minimizeWindow,
              PlatformProvidedMenuItemType.zoomWindow,
            ]),
          ),
          PlatformMenuItemGroup(
            members: [
              // Same path as the red close button: after preventClose
              // intercepts it, the window is only hidden (see _CloseGuard).
              PlatformMenuItem(
                label: l10n.windowClose,
                shortcut: const SingleActivator(
                  LogicalKeyboardKey.keyW,
                  meta: true,
                ),
                onSelected: () => unawaited(windowManager.close()),
              ),
            ],
          ),
          PlatformMenuItemGroup(
            members: [
              // Once the red button has hidden the main window, it can be
              // brought back from here as well as from the Dock icon (macOS
              // convention: ⌘0).
              PlatformMenuItem(
                label: 'Flutify',
                shortcut: const SingleActivator(
                  LogicalKeyboardKey.digit0,
                  meta: true,
                ),
                onSelected: () => _showWindowThen(() {}),
              ),
              PlatformMenuItem(
                label: l10n.shortcutImmersive,
                shortcut: const SingleActivator(
                  LogicalKeyboardKey.keyF,
                  meta: true,
                  shift: true,
                ),
                onSelected: shell == null
                    ? null
                    : () => _showWindowThen(shell.onImmersive),
              ),
            ],
          ),
          PlatformMenuItemGroup(
            members: provided([PlatformProvidedMenuItemType.toggleFullScreen]),
          ),
        ],
      ),
    ];
  }
}

/// Menu actions on the main window: the red button may have hidden the window,
/// so show and focus it before running the action.
void _showWindowThen(VoidCallback action) {
  unawaited(() async {
    await windowManager.show();
    await windowManager.focus();
    action();
  }());
}

/// The "Edit" menu.
///
/// Flutter's [PlatformProvidedMenuItemType] has no cut / copy / paste, so we
/// implement them ourselves:
/// - When focus is in a native view (e.g. the sign-in page WKWebView), send
///   standard selectors such as `copy:` to the responder chain over the
///   `flutify/edit_menu` channel (without an Edit menu, ⌘C / ⌘V don't work in a
///   WebView);
/// - Otherwise invoke the matching text editing Intent on Flutter's current
///   focus.
/// ⌘C etc. in a Flutter text field are handed to Flutter by the engine first
/// and never reach here, so nothing fires twice.
abstract final class _EditMenu {
  static const _channel = MethodChannel('flutify/edit_menu');

  static PlatformMenu build(AppLocalizations l10n) {
    PlatformMenuItem item(
      String label,
      LogicalKeyboardKey key,
      String selector,
      Intent intent, {
      bool shift = false,
    }) => PlatformMenuItem(
      label: label,
      shortcut: SingleActivator(key, meta: true, shift: shift),
      onSelected: () => unawaited(_perform(selector, intent)),
    );

    const cause = SelectionChangedCause.keyboard;
    return PlatformMenu(
      label: l10n.menuEdit,
      menus: [
        PlatformMenuItemGroup(
          members: [
            item(
              l10n.menuUndo,
              LogicalKeyboardKey.keyZ,
              'undo:',
              const UndoTextIntent(cause),
            ),
            item(
              l10n.menuRedo,
              LogicalKeyboardKey.keyZ,
              'redo:',
              const RedoTextIntent(cause),
              shift: true,
            ),
          ],
        ),
        PlatformMenuItemGroup(
          members: [
            item(
              l10n.menuCut,
              LogicalKeyboardKey.keyX,
              'cut:',
              const CopySelectionTextIntent.cut(cause),
            ),
            item(
              l10n.menuCopy,
              LogicalKeyboardKey.keyC,
              'copy:',
              CopySelectionTextIntent.copy,
            ),
            item(
              l10n.menuPaste,
              LogicalKeyboardKey.keyV,
              'paste:',
              const PasteTextIntent(cause),
            ),
            item(
              l10n.menuSelectAll,
              LogicalKeyboardKey.keyA,
              'selectAll:',
              const SelectAllTextIntent(cause),
            ),
          ],
        ),
      ],
    );
  }

  static Future<void> _perform(String selector, Intent intent) async {
    bool handledNatively = false;
    try {
      handledNatively =
          await _channel.invokeMethod<bool>('perform', selector) ?? false;
    } catch (_) {}
    if (handledNatively) return;
    final focus = FocusManager.instance.primaryFocus?.context;
    if (focus != null && focus.mounted) Actions.maybeInvoke(focus, intent);
  }
}

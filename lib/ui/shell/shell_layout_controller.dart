import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/platform/tv_mode.dart';
import '../../services/storage/key_value_store.dart';
import 'shell_breakpoints.dart';

/// Panel currently shown in the right panel. There are no tabs: each panel is
/// opened by its own button on the player bar.
enum RightPanel {
  /// Now playing: cover, track title, inline lyrics card (can expand to fill
  /// the panel), about the artist, next up.
  nowPlaying,

  /// The playback queue.
  queue,
}

/// Desktop layout state: library sidebar width / collapsed, whether the right
/// panel is open and which panel it shows, and whether the lyrics card is
/// expanded.
///
/// The right panel has two forms, and their open states are tracked separately:
/// - Docked (window >= [ShellBreakpoints.threeColumn]): the user's open/close
///   preference is saved to SharedPreferences and restored on next launch;
/// - Overlay (narrower windows): it covers the content, so it is closed by
///   default, only opened temporarily on a user tap, and never persisted. The
///   overlay closes automatically when crossing the breakpoint.
///
/// "Force-collapse the library" for overly narrow windows is computed by
/// DesktopShell from the breakpoints and isn't written back here.
class ShellLayoutController extends ChangeNotifier {
  static const String _keySidebarWidth = 'shell_sidebar_width';
  static const String _keySidebarCollapsed = 'shell_sidebar_collapsed';
  static const String _keyRightPanelOpen = 'shell_right_panel_open';
  static const String _keyLyricsExpanded = 'shell_lyrics_expanded';

  SharedPreferences? _prefs;

  double _sidebarWidth = ShellBreakpoints.sidebarDefault;
  bool _sidebarCollapsed = false;
  bool _dockedOpen = true;
  bool _overlayOpen = false;
  bool _docked = true;
  RightPanel _panel = RightPanel.nowPlaying;
  bool _lyricsExpanded = false;

  ShellLayoutController() {
    _restore();
  }

  double get sidebarWidth => _sidebarWidth;
  bool get sidebarCollapsed => _sidebarCollapsed;
  RightPanel get panel => _panel;

  /// Whether the lyrics card in the "Now playing" panel is expanded to fill the
  /// panel (remembered as a preference for the next launch).
  bool get lyricsExpanded => _lyricsExpanded;

  /// Whether the right panel is docked as a third column (otherwise shown as an
  /// overlay).
  bool get docked => _docked;

  /// Whether the right panel is currently visible (using the open state of the
  /// current form).
  bool get rightPanelVisible => _docked ? _dockedOpen : _overlayOpen;

  /// On a TV, Back closes the floating panel before it leaves the page.
  bool get backClosesPanel => TvMode.isActive && !_docked && _overlayOpen;

  /// Synced from the window width by MainShell during build; doesn't notify
  /// (the subtree rebuilds along with it anyway).
  set docked(bool value) {
    if (value == _docked) return;
    _docked = value;
    _overlayOpen = false;
  }

  Future<void> _restore() async {
    final prefs = _prefs = await SharedPreferences.getInstance();
    _sidebarWidth = (prefs.readDouble(_keySidebarWidth) ?? _sidebarWidth).clamp(
      ShellBreakpoints.sidebarMin,
      ShellBreakpoints.sidebarMax,
    );
    _sidebarCollapsed =
        prefs.getBool(_keySidebarCollapsed) ?? _sidebarCollapsed;
    _dockedOpen = prefs.getBool(_keyRightPanelOpen) ?? _dockedOpen;
    _lyricsExpanded = prefs.getBool(_keyLyricsExpanded) ?? _lyricsExpanded;
    notifyListeners();
  }

  /// Updated live while dragging; persisted only when [persist] is true (on
  /// release).
  void setSidebarWidth(double width, {bool persist = false}) {
    _sidebarWidth = width.clamp(
      ShellBreakpoints.sidebarMin,
      ShellBreakpoints.sidebarMax,
    );
    if (persist) _prefs?.setDouble(_keySidebarWidth, _sidebarWidth);
    notifyListeners();
  }

  void toggleSidebar() {
    _sidebarCollapsed = !_sidebarCollapsed;
    _prefs?.setBool(_keySidebarCollapsed, _sidebarCollapsed);
    notifyListeners();
  }

  /// Whether the given panel is currently showing.
  bool isShowing(RightPanel panel) => rightPanelVisible && _panel == panel;

  /// Panel buttons on the player bar: tapping again while that panel is showing
  /// closes it; otherwise opens the right panel and switches to that panel.
  void togglePanel(RightPanel panel) {
    final open = !isShowing(panel);
    _panel = panel;
    _setVisible(open);
  }

  /// Whether the "Now playing" panel is showing (drives the highlight of the
  /// player bar's now-playing button and the cover).
  bool get playbackStatusVisible => isShowing(RightPanel.nowPlaying);

  /// Player bar now-playing button / tapping the cover: toggles the "Now
  /// playing" panel (switches to it instead of closing when the queue is
  /// showing).
  void togglePlaybackStatus() => togglePanel(RightPanel.nowPlaying);

  /// Switches panels within the right panel (e.g. the "Queue" link on the "Next
  /// up" card); the right panel stays open.
  void switchPanel(RightPanel panel) {
    if (_panel == panel && rightPanelVisible) return;
    _panel = panel;
    _setVisible(true);
  }

  /// Expands / collapses the lyrics card.
  void toggleLyricsExpanded() {
    _lyricsExpanded = !_lyricsExpanded;
    _prefs?.setBool(_keyLyricsExpanded, _lyricsExpanded);
    notifyListeners();
  }

  void closeRightPanel() {
    if (!rightPanelVisible) return;
    _setVisible(false);
  }

  void _setVisible(bool open) {
    if (_docked) {
      _dockedOpen = open;
      _prefs?.setBool(_keyRightPanelOpen, open);
    } else {
      _overlayOpen = open;
    }
    notifyListeners();
  }
}

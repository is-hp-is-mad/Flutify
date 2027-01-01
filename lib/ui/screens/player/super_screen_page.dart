import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../core/utils/system_ui_setup.dart';
import '../../../l10n/l10n.dart';
import '../../../providers/appearance_provider.dart';
import '../../../services/screen_awake/screen_awake.dart';
import '../../../services/super_screen/super_screen_channel.dart';
import '../../../services/super_screen/super_screen_controls.dart';
import '../../../theme/flutify_tokens.dart';
import '../../../theme/md3e_theme.dart';
import '../../../theme/system_bars.dart';
import '../../navigation/app_routes.dart';
import '../../shell/desktop/desktop_window.dart';
import '../../tv/tv_markers.dart';
import '../../widgets/connect/now_playing_source.dart';
import '../../widgets/connect/playback_shortcuts.dart';
import '../../widgets/keyboard_shortcuts.dart';
import '../../widgets/super_screen/super_screen_gestures.dart';
import '../../widgets/super_screen/super_screen_guide.dart';
import '../../widgets/super_screen/super_screen_settings_list.dart';
import '../../widgets/super_screen/super_screen_view.dart';
import '../../widgets/toast/app_toast.dart';
import 'lyrics/lyrics_backdrop.dart';

/// The super screen in Flutify's own window: nothing but large lyrics, system
/// full screen on a computer and landscape on a phone.
///
/// - A note explains the gestures before it opens, until the user turns that
///   off; there are no controls on the screen itself (see
///   [SuperScreenGestures]);
/// - "Adjust" (a small button beside the corner hint) opens the settings next
///   to the lyrics, so every change shows at once;
/// - On a phone, other displays chosen in the settings show the lyrics too,
///   and close together with this page unless the user keeps them;
/// - On a computer they show the lyrics instead of this page, so the window
///   and its display stay free for other work. Choosing one in the adjust
///   panel closes this page.
class SuperScreenPage extends StatefulWidget {
  /// Go back to system full screen when closing.
  final bool restoreFullScreen;

  const SuperScreenPage({super.key, this.restoreFullScreen = false});

  static bool _open = false;

  /// The super screen is open, or still fading out.
  static bool get isOpen => _open;

  /// Whether this device has a super screen at all.
  static bool available(BuildContext context) =>
      context.read<SuperScreenControls?>() != null;

  /// The lyrics are on other displays only, and [open] would close them.
  static bool isElsewhere(BuildContext context) => context
      .select<SuperScreenControls?, bool>((c) => c != null && _elsewhere(c));

  static bool _elsewhere(SuperScreenControls controls) =>
      controls.separate && controls.showsElsewhere && !controls.pageOpen;

  /// Closes the lyrics on the other displays; false when they are not there.
  static bool closeElsewhere(BuildContext context) {
    final controls = context.read<SuperScreenControls?>();
    if (controls == null || !_elsewhere(controls)) return false;
    controls.leave();
    return true;
  }

  /// Opens the super screen, or closes it when it is on other displays only;
  /// does nothing where it is not available or while it is already open.
  /// [fromFullScreen]: the page that opens this one had the window in full
  /// screen itself and leaves it to this page to end that. [guide]: explain
  /// the gestures first, unless the user turned that off.
  static Future<void> open(
    BuildContext context, {
    bool fromFullScreen = false,
    bool guide = true,
  }) async {
    if (_open || !available(context)) return;
    if (closeElsewhere(context)) {
      if (fromFullScreen) _leaveFullScreen();
      return;
    }
    final controls = context.read<SuperScreenControls>();
    _open = true;
    try {
      final navigator = Navigator.of(context, rootNavigator: true);
      final fadeIn = context.motion(const Duration(milliseconds: 320));
      final fadeOut = context.motion(const Duration(milliseconds: 220));
      if (guide && !await SuperScreenGuide.confirm(navigator.context)) {
        if (fromFullScreen) _leaveFullScreen();
        return;
      }
      if (controls.separate && await controls.showOnChosen()) {
        if (fromFullScreen) _leaveFullScreen();
        if (navigator.mounted) _tellWhere(navigator.context, controls);
        return;
      }
      if (!navigator.mounted) return;
      // Read once: the page itself changes it, and the builder runs again.
      final restore = !fromFullScreen && DesktopWindow.fullScreen.value;
      final route = PageRouteBuilder<void>(
        settings: const RouteSettings(name: AppRoutes.superScreenRouteName),
        transitionDuration: fadeIn,
        reverseTransitionDuration: fadeOut,
        pageBuilder: (_, _, _) => SuperScreenPage(restoreFullScreen: restore),
        transitionsBuilder: (_, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
      );
      unawaited(navigator.push(route));
      // Until it has faded out and given the window back.
      await route.completed;
    } finally {
      _open = false;
    }
  }

  /// Says where the lyrics are, and offers to close them again.
  static void _tellWhere(BuildContext context, SuperScreenControls controls) {
    final names = controls.shown.map((d) => displayName(context.l10n, d));
    if (names.isEmpty) return;
    AppToast.show(
      context,
      context.l10n.superScreenOnDisplay(names.join(' / ')),
      icon: Icons.tv_rounded,
      actionLabel: context.l10n.commonClose,
      onAction: controls.leave,
    );
  }

  static void _leaveFullScreen() {
    DesktopWindow.immersiveWindow.value = false;
    unawaited(DesktopWindow.setFullScreen(false));
  }

  @override
  State<SuperScreenPage> createState() => _SuperScreenPageState();
}

class _SuperScreenPageState extends State<SuperScreenPage> {
  late final SuperScreenControls _controls;
  bool _panelOpen = false;
  bool _keepDisplays = false;
  bool _entered = false;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _controls = context.read<SuperScreenControls>()..addListener(_onControls);
    // Widgets further up listen to these: not while this page is being built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      DesktopWindow.immersiveWindow.value = true;
      unawaited(DesktopWindow.setFullScreen(true));
      unawaited(_controls.enter());
      _entered = true;
    });
    ScreenAwake.acquire(this);
    unawaited(SystemUiSetup.instance.setLandscape(true));
  }

  @override
  void dispose() {
    _controls.removeListener(_onControls);
    ScreenAwake.release(this);
    unawaited(SystemUiSetup.instance.setLandscape(false));
    final controls = _controls;
    final keep = _keepDisplays;
    final restore = widget.restoreFullScreen;
    // Widgets that are still in the tree listen to these.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (controls.pageOpen) controls.leave(keepDisplays: keep);
      DesktopWindow.immersiveWindow.value = false;
      unawaited(DesktopWindow.setFullScreen(restore));
    });
    super.dispose();
  }

  /// Left from another display: this page goes too. On a computer it also
  /// goes once another display has taken over.
  void _onControls() {
    if (!_entered || _closing) return;
    if (!_controls.pageOpen) {
      _close();
    } else if (_controls.separate && _controls.shown.isNotEmpty) {
      final navigator = Navigator.of(context, rootNavigator: true);
      _close(keepDisplays: true);
      SuperScreenPage._tellWhere(navigator.context, _controls);
    }
  }

  void _close({bool keepDisplays = false}) {
    if (_closing || !mounted) return;
    _closing = true;
    _keepDisplays = keepDisplays;
    final route = ModalRoute.of(context);
    Navigator.of(context)
      ..popUntil((r) => r == route || r.isFirst)
      ..pop();
  }

  void _setPanel(bool open) => setState(() => _panelOpen = open);

  bool _onBack() {
    if (!_panelOpen) return false;
    _setPanel(false);
    return true;
  }

  /// With the remote control of a TV, see [SuperScreenHelp].
  void _onRemote(KeyEvent event) {
    if (event is! KeyDownEvent) return;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowLeft:
        _onCommand(SuperScreenCommand.previous);
      case LogicalKeyboardKey.arrowRight:
        _onCommand(SuperScreenCommand.next);
      case LogicalKeyboardKey.arrowUp || LogicalKeyboardKey.arrowDown:
        _setPanel(true);
      default:
        _onCommand(SuperScreenCommand.toggle);
    }
  }

  void _onCommand(SuperScreenCommand command) {
    if (command == SuperScreenCommand.exit) {
      _close();
    } else {
      _controls.run(command);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final track = NowPlayingSource.track(context);
    final theme =
        context.watch<AppearanceProvider?>()?.theme(Brightness.dark) ??
        MD3ETheme.dark;
    final elsewhere = context.select<SuperScreenControls, bool>(
      (c) => c.showsElsewhere,
    );
    final portraitPhone =
        !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.android &&
        MediaQuery.orientationOf(context) == Orientation.portrait;

    final view = SuperScreenView(
      state: _controls.state,
      idleText: l10n.playerNothingPlayingTitle,
      backdrop: LyricsBackdrop(imageUrl: track?.coverUrl ?? ''),
    );

    return Theme(
      data: theme,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: systemBarsStyle(Brightness.dark),
        child: CallbackShortcuts(
          bindings: {
            // Also while the adjust panel has the focus
            const SingleActivator(LogicalKeyboardKey.escape): _close,
            ...PlaybackShortcuts.bindings(context),
          },
          child: Material(
            color: Colors.black,
            child: TvKeys(
              onKey: _panelOpen ? null : _onRemote,
              child: Row(
                children: [
                  Expanded(
                    child: SuperScreenGestures(
                      onCommand: _onCommand,
                      shortcuts: AppShortcuts.of(context),
                      onBack: _onBack,
                      onAdjust: () => _setPanel(!_panelOpen),
                      onKeepDisplays: elsewhere
                          ? () => _close(keepDisplays: true)
                          : null,
                      child: portraitPhone ? _Upright(child: view) : view,
                    ),
                  ),
                  AnimatedSize(
                    duration: context.motion(const Duration(milliseconds: 240)),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.centerLeft,
                    child: _panelOpen
                        ? _AdjustPanel(onClose: () => _setPanel(false))
                        : const SizedBox(height: double.infinity),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The settings beside the lyrics.
class _AdjustPanel extends StatelessWidget {
  final VoidCallback onClose;

  const _AdjustPanel({required this.onClose});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final width = MediaQuery.sizeOf(context).width;
    return Material(
      color: theme.colorScheme.surface,
      child: SizedBox(
        width: (width * 0.42).clamp(240.0, 400.0),
        height: double.infinity,
        child: SafeArea(
          left: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 8, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        context.l10n.superScreenAdjust,
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded),
                      tooltip: context.l10n.commonClose,
                      onPressed: onClose,
                    ),
                  ],
                ),
              ),
              const Expanded(
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(12, 0, 12, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SuperScreenSettingsList(),
                      SuperScreenDisplayList(),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Asks to turn a phone that is still upright. Where the system doesn't let the
/// app turn the screen (split screen, some tablets) the lyrics follow anyway.
class _Upright extends StatefulWidget {
  final Widget child;

  const _Upright({required this.child});

  @override
  State<_Upright> createState() => _UprightState();
}

class _UprightState extends State<_Upright> {
  bool _waiting = true;
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(
      const Duration(seconds: 4),
      () => setState(() => _waiting = false),
    );
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _waiting ? const _RotateHint() : widget.child;
}

/// Shown while a phone is still upright. Fades in late, because the phone
/// normally turns right after the page opens.
class _RotateHint extends StatelessWidget {
  const _RotateHint();

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: const Duration(milliseconds: 1400),
    curve: const Interval(0.6, 1),
    builder: (context, opacity, child) =>
        Opacity(opacity: opacity, child: child),
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.screen_rotation_rounded,
            size: 48,
            color: Colors.white70,
          ),
          const SizedBox(height: 16),
          Text(
            context.l10n.superScreenRotate,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(color: Colors.white),
          ),
        ],
      ),
    ),
  );
}

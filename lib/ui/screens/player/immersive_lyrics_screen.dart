import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../l10n/l10n.dart';
import '../../../providers/appearance_provider.dart';
import '../../../providers/connect_provider.dart';
import '../../../providers/playback_provider.dart';
import '../../../services/storage/preferences_store.dart';
import '../../../theme/flutify_tokens.dart';
import '../../../theme/md3e_theme.dart';
import '../../../theme/system_bars.dart';
import '../../navigation/app_routes.dart';
import '../../shell/desktop/desktop_window.dart';
import '../../shell/desktop/window_caption_buttons.dart';
import '../../widgets/connect/now_playing_source.dart';
import '../../widgets/connect/playback_shortcuts.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/liquid_glass.dart';
import '../../widgets/menu/apple_more_menu_route.dart';
import '../../widgets/menu/desktop_menu.dart';
import '../../widgets/toast/app_toast.dart';
import '../../widgets/track_menu.dart';
import 'lyrics/lyrics_backdrop.dart';
import 'lyrics/lyrics_translation_controls.dart';
import 'player_scene_chrome.dart' show PlayerMenuTheme;
import 'player_scene_view.dart';
import 'super_screen_page.dart';

/// Desktop immersive lyrics: a window shell around the player scene shared by
/// all platforms ([PlayerSceneView]).
///
/// - Two fill modes (toggled with the top-left button or F11; the last choice
///   is remembered): by default it fills only the window (window buttons stay,
///   the top strip still drags the window), or it enters system full screen and
///   covers the whole screen; the mode is restored on close; Esc or the
///   top-left close button exits;
/// - The content is the same as on phones and desktop portrait: the artwork
///   shrinks into a glass card, lyrics scroll behind the card, and the
///   artwork / lyrics / queue transitions match; when the window is wide enough
///   the scene switches to the landscape layout (lyrics on the left, card on
///   the right), and narrow windows use the portrait layout;
/// - Desktop only: a glass capsule in the top-left corner (close + toggle fill
///   mode; in macOS window mode it stays clear of the traffic lights), "More
///   actions" to the right of the heart in the title row, and a volume bar
///   under the playback buttons (controls the remote volume when driving a
///   remote device);
/// - On entry the control card is the enlarged big-artwork card (vertically
///   centered); the "Pin" button in the bottom bar stops it from collapsing
///   into the bottom mini bar;
/// - When driving a remote device it shows the remote track, lyrics follow the
///   remote position, and the controls, volume and shortcuts act on the remote
///   device;
/// - The control card (artwork / title + "More" + progress + playback buttons +
///   volume) is on the left, lyrics on the right;
/// - Once the mouse is idle, the control card, bottom bar, top-left capsule and
///   cursor are hidden together by the scene's single timer, and moving the
///   mouse brings them back;
/// - Space plays / pauses, Ctrl+← / → (⌘+← / → on macOS) skips tracks.
class ImmersiveLyricsScreen extends StatefulWidget {
  const ImmersiveLyricsScreen({super.key});

  /// Pushes onto the root navigator with a fade (covering the three-pane frame
  /// and the playback bar). If it is already open (entry points: F11, the ⌘⇧F
  /// menu, the playback bar button), triggering it again does not stack another
  /// layer.
  static bool _open = false;

  static Future<void> open(BuildContext context) async {
    // Also reached from the Mac menu bar while the super screen is open.
    if (_open || SuperScreenPage.isOpen) return;
    _open = true;
    try {
      await _push(context);
    } finally {
      _open = false;
    }
  }

  static Future<void> _push(BuildContext context) {
    return Navigator.of(context, rootNavigator: true).push(
      PageRouteBuilder<void>(
        settings: const RouteSettings(name: AppRoutes.immersiveLyricsRouteName),
        opaque: true,
        transitionDuration: context.motion(const Duration(milliseconds: 380)),
        reverseTransitionDuration: context.motion(
          const Duration(milliseconds: 260),
        ),
        pageBuilder: (_, _, _) => const ImmersiveLyricsScreen(),
        transitionsBuilder: (_, animation, _, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
          );
          return FadeTransition(
            opacity: curved,
            child: ScaleTransition(
              scale: Tween(begin: 1.03, end: 1.0).animate(curved),
              child: child,
            ),
          );
        },
      ),
    );
  }

  @override
  State<ImmersiveLyricsScreen> createState() => _ImmersiveLyricsScreenState();
}

class _ImmersiveLyricsScreenState extends State<ImmersiveLyricsScreen> {
  /// Maximum width of the scene content in landscape (keeps lyric lines from
  /// getting too long in wide full screen).
  static const double _maxSceneWidth = 1360;

  /// When filling only the window, the height reserved at the top for the
  /// window buttons and drag area (matches the default height of
  /// WindowCaptionButtons).
  static const double _captionInset = 40;

  /// Keeps the top buttons' touch targets large enough.
  static const double _barHeight = 48;

  /// macOS, filling only the window: distance from the capsule to the top of
  /// the window (slightly below the traffic lights, not flush with the top).
  static const double _macBarTop = 8;

  /// macOS, filling only the window: breathing room between the traffic lights
  /// and the capsule's left end.
  static const double _macBarGap = 8;

  /// The scene's controls have gone idle and collapsed: the top-left capsule
  /// and the cursor hide along with them. Timing is left entirely to the scene
  /// (the only timer); this just follows it.
  bool _idle = false;

  /// The capsule is painted above the scene, so the scene gets no events while
  /// the mouse hovers over it; this signal forwards the hover to the scene, so
  /// the controls don't collapse while the pointer is still on a button.
  final ValueNotifier<int> _activity = ValueNotifier<int>(0);

  /// Whether the device list (Connect) at the bottom of the card is expanded;
  /// "Connect" in the top "⋯" menu expands / collapses it through this.
  final ValueNotifier<bool> _devicesOpen = ValueNotifier<bool>(false);
  Offset? _lastHover;

  /// true: system full screen (covers the whole screen); false: fills only the
  /// window (keeps the window frame and window buttons).
  late bool _screen;
  late bool _pinned;
  PreferencesStore? _storage;

  @override
  void initState() {
    super.initState();
    _storage = context.read<PreferencesStore?>();
    _screen = _storage?.immersiveScreenFullscreen ?? false;
    _pinned = _storage?.immersivePinned ?? false;
    _applyMode();
    DesktopWindow.fullScreen.addListener(_onSystemFullScreen);
  }

  @override
  void dispose() {
    _activity.dispose();
    _devicesOpen.dispose();
    DesktopWindow.fullScreen.removeListener(_onSystemFullScreen);
    final handedOver = _handedOver;
    // dispose runs at the end of the frame; changing a ValueNotifier
    // synchronously here would make the outer widgets (WindowFrame,
    // LiquidGlass) call setState while the widget tree is locked, and the frame
    // in which the route was just removed has not been committed yet. Defer
    // restoring the window frame / leaving full screen until this frame has
    // been committed.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (handedOver) return;
      DesktopWindow.immersiveWindow.value = false;
      DesktopWindow.setFullScreen(false);
    });
    super.dispose();
  }

  /// The system toggled full screen directly (the green button / menu / ⌃⌘F on
  /// macOS): the fill mode follows and this choice is remembered. When we
  /// switch through [_applyMode] ourselves both sides already agree, so nothing
  /// is handled twice here.
  void _onSystemFullScreen() {
    final full = DesktopWindow.fullScreen.value;
    if (!mounted || full == _screen) return;
    setState(() => _screen = full);
    DesktopWindow.immersiveWindow.value = !_screen;
    _storage?.setImmersiveScreenFullscreen(_screen);
  }

  void _applyMode() {
    // Flip the frame flag before switching system full screen, so no frame
    // shows the narrow window title bar in between
    DesktopWindow.immersiveWindow.value = !_screen;
    DesktopWindow.setFullScreen(_screen);
  }

  /// Toggles between "fill the window" and "fill the whole screen", and
  /// remembers the choice.
  void _toggleMode() {
    setState(() => _screen = !_screen);
    _applyMode();
    _storage?.setImmersiveScreenFullscreen(_screen);
  }

  /// Pins / unpins the controls (once pinned they no longer collapse into the
  /// bottom mini bar), and remembers the choice.
  void _setPinned(bool value) {
    setState(() => _pinned = value);
    _storage?.setImmersivePinned(value);
  }

  /// The mouse actually moved: forward the activity to the scene's timer
  /// (repeated hover events at the same position don't count).
  void _onHover(PointerHoverEvent event) {
    if (event.position == _lastHover) return;
    _lastHover = event.position;
    _activity.value++;
  }

  /// Closes this page and opens the super screen, which takes over the window
  /// (and the job of leaving system full screen).
  Future<void> _openSuperScreen() async {
    if (SuperScreenPage.closeElsewhere(context)) return;
    final navigator = Navigator.of(context);
    _handedOver = true;
    DesktopWindow.fullScreen.removeListener(_onSystemFullScreen);
    await _close();
    if (navigator.mounted) {
      await SuperScreenPage.open(navigator.context, fromFullScreen: true);
    }
  }

  bool _handedOver = false;

  void _onControlsVisible(bool visible) {
    if (mounted && _idle == visible) setState(() => _idle = !visible);
  }

  bool _closing = false;

  /// Exit: first have the glass drop its BackdropFilter and wait for that to
  /// land, then pop the route. The route fade-out (a BackdropFilter inside an
  /// Opacity layer) followed by the relayout when leaving full screen is what
  /// crashes the Windows engine compositor; see
  /// [DesktopWindow.fullscreenTransition].
  Future<void> _close() async {
    if (_closing) return;
    _closing = true;
    await DesktopWindow.dropGlassForExit();
    if (!mounted) return;
    final popped = await Navigator.of(context).maybePop();
    if (!popped && mounted) _closing = false;
  }

  @override
  Widget build(BuildContext context) {
    // When driving a remote device, show the remote track and send shortcuts to
    // the remote device too
    final remote = NowPlayingSource.isRemote(context);
    final track = NowPlayingSource.track(context);
    // When filling only the window, leave the top row for the window buttons
    final topInset = _screen || !DesktopWindow.enabled ? 0.0 : _captionInset;
    // macOS, filling only the window: the native traffic lights float in the
    // top-left corner, and the capsule sits to their right, slightly lower
    final macWindow = DesktopWindow.macNativeWindow && !_screen;
    // Windows / Linux, filling only the window: the drag area avoids the
    // custom-drawn window buttons in the top-right corner.
    final captionRight = topInset > 0 && !DesktopWindow.macNativeWindow
        ? WindowCaptionButtons.width
        : 0.0;
    final barTop = macWindow
        ? _macBarTop
        : topInset > 0
        ? 8.0
        : 20.0;
    // Status bar and notch insets on phones and tablets: the scene wraps itself
    // in a SafeArea, and the capsule layered above it must stay clear too,
    // otherwise after rotating the close button ends up under the status bar or
    // the notch
    final safe = macWindow ? EdgeInsets.zero : MediaQuery.paddingOf(context);
    final l10n = context.l10n;
    final fade = context.motion(const Duration(milliseconds: 300));
    // Immersive lyrics always use a dark animated background: the whole page is
    // drawn with the dark theme (same as the full-screen player), so text that
    // takes its color from the theme, such as the queue, doesn't turn black
    // under a light theme.
    final theme =
        context.watch<AppearanceProvider?>()?.theme(Brightness.dark) ??
        MD3ETheme.dark;

    Widget idleFade(Widget child) => AnimatedOpacity(
      opacity: _idle ? 0 : 1,
      duration: fade,
      child: IgnorePointer(ignoring: _idle, child: child),
    );

    return Theme(
      data: theme,
      child: LyricsTranslationScope(
        child: GlassMenuScope(
          child: AnnotatedRegion<SystemUiOverlayStyle>(
            value: systemBarsStyle(Brightness.dark),
            child: CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.escape): _close,
                const SingleActivator(LogicalKeyboardKey.f11): _toggleMode,
                // Playback keys are the same as in the main window; in remote
                // mode they control the other device
                ...PlaybackShortcuts.bindings(context),
              },
              child: Focus(
                autofocus: true,
                onKeyEvent: (_, event) =>
                    PlaybackShortcuts.onSpaceKey(context, event),
                child: MouseRegion(
                  cursor: _idle ? SystemMouseCursors.none : MouseCursor.defer,
                  child: Material(
                    color: Colors.black,
                    child: BackdropGroup(
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (track == null) ...[
                            const LyricsBackdrop(imageUrl: ''),
                            Center(
                              child: EmptyState(
                                icon: Icons.music_off_rounded,
                                title: context.l10n.playerNothingPlayingTitle,
                                message:
                                    context.l10n.lyricsNothingPlayingMessage,
                                onDark: true,
                              ),
                            ),
                          ] else
                            // Exactly the same scene as on phones and desktop
                            // portrait: it switches to the landscape layout
                            // when the window is wide enough. The top inset
                            // leaves room for the window buttons and the
                            // top-left capsule; the volume bar sits under the
                            // playback buttons.
                            PlayerSceneView(
                              track: track,
                              remote: remote,
                              initialView: PlayerView.lyrics,
                              topBar: SizedBox(
                                height: (barTop + _barHeight).clamp(
                                  topInset,
                                  double.infinity,
                                ),
                              ),
                              controlsFooter: _VolumeRow(remote: remote),
                              // The "More" button sits to the right of the
                              // heart in the title row
                              titleTrailing: AppleMoreMenuSource(
                                child: PlayerMenuTheme(
                                  child: Builder(
                                    // Separate context so the menu anchors
                                    // below the button
                                    builder: (buttonContext) => IconButton(
                                      icon: const Icon(
                                        Icons.more_horiz_rounded,
                                        size: 24,
                                      ),
                                      color: Colors.white,
                                      tooltip: l10n.commonMoreOptions,
                                      padding: EdgeInsets.zero,
                                      constraints:
                                          const BoxConstraints.tightFor(
                                            width: 40,
                                            height: 40,
                                          ),
                                      onPressed: () => TrackMenu.show(
                                        buttonContext,
                                        track,
                                        morph: true,
                                        onConnect: () {
                                          _activity.value++;
                                          PlayerSceneView.toggleDevices(
                                            context,
                                            _devicesOpen,
                                          );
                                        },
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              // Pinned controls: start with the enlarged
                              // big-artwork card
                              pinned: _pinned,
                              onPinnedChanged: _setPinned,
                              initiallyExpanded: true,
                              // Control card on the left, lyrics on the right
                              controlsOnLeft: true,
                              activity: _activity,
                              onControlsVisibleChanged: _onControlsVisible,
                              hideFooterWhenIdle: true,
                              miniWhenIdle: true,
                              devicesOpen: _devicesOpen,
                              // Tapping the artwork in landscape enlarges the
                              // controls (and the artwork with them); in
                              // portrait it still returns to the artwork view
                              expandControlsOnArtworkTap: true,
                              maxLandscapeWidth: _maxSceneWidth,
                              immersiveEntry: false,
                              fullBackdrop: true,
                              lyricsLineCursor: MouseCursor.defer,
                            ),
                          // When filling only the window: a transparent drag
                          // strip along the top (avoiding the top-right window
                          // buttons) so the window can still be moved
                          if (topInset > 0)
                            Positioned(
                              top: 0,
                              left: 0,
                              right: captionRight,
                              height: topInset,
                              child: const WindowDragArea(
                                child: SizedBox.expand(),
                              ),
                            ),
                          Positioned(
                            top: barTop + safe.top,
                            left: macWindow
                                ? DesktopWindow.macTrafficLightsInsetOf(
                                        context,
                                      ) +
                                      _macBarGap
                                : 18 + safe.left,
                            child: idleFade(
                              MouseRegion(
                                // The capsule is painted above the scene, which
                                // doesn't receive hovers here, so forward them
                                // to the scene's timer
                                onHover: _onHover,
                                child: _GlassCapsule(
                                  height: _barHeight,
                                  children: [
                                    _CapsuleIcon(
                                      icon: Icons.close_rounded,
                                      tooltip: l10n.lyricsExitImmersive,
                                      onPressed: _close,
                                    ),
                                    if (DesktopWindow.enabled)
                                      _CapsuleIcon(
                                        icon: _screen
                                            ? Icons.fullscreen_exit_rounded
                                            : Icons.fullscreen_rounded,
                                        tooltip: _screen
                                            ? l10n.lyricsFillWindow
                                            : l10n.lyricsFillScreen,
                                        onPressed: _toggleMode,
                                      ),
                                    if (SuperScreenPage.available(context))
                                      _CapsuleIcon(
                                        icon: Icons.tv_rounded,
                                        tooltip:
                                            SuperScreenPage.isElsewhere(context)
                                            ? l10n.superScreenStop
                                            : l10n.superScreenOpen,
                                        onPressed: _openSuperScreen,
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Glass capsule container at the top.
class _GlassCapsule extends StatelessWidget {
  final double height;
  final List<Widget> children;

  const _GlassCapsule({required this.height, required this.children});

  @override
  Widget build(BuildContext context) {
    // The capsule sits in the top inset above the lyrics area (on narrow
    // screens the lyrics start below the capsule; on wide screens it sits at
    // the top of the left column)
    return LiquidGlass(
      backdrop: false,
      borderRadius: BorderRadius.circular(height / 2),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: SizedBox(
        height: height,
        child: Row(mainAxisSize: MainAxisSize.min, children: children),
      ),
    );
  }
}

class _CapsuleIcon extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  const _CapsuleIcon({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: Icon(icon, size: 24),
      color: Colors.white,
      tooltip: tooltip,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 48, height: 48),
      onPressed: onPressed,
    );
  }
}

/// Volume bar inside the control glass, below the playback buttons (Apple
/// lock-screen style): a small speaker on the left (tap to mute / unmute), a
/// large speaker on the right, and a white slider in between. The slider is
/// aligned with the progress bar above and has the same width: the icons at
/// each end take exactly the space of the progress bar's time labels. Controls
/// the remote device's volume when driving a remote device.
class _VolumeRow extends StatelessWidget {
  final bool remote;

  const _VolumeRow({required this.remote});

  @override
  Widget build(BuildContext context) {
    late final double volume;
    ValueChanged<double>? onChanged;
    ValueChanged<double>? onChangeEnd;
    late final VoidCallback onMute;
    if (remote) {
      final connect = context.read<ConnectProvider>();
      volume = context.select<ConnectProvider, double>((c) => c.volume);
      // The remote device doesn't support volume control: grey out the slider
      // and explain why when the speaker is tapped (consistent with the
      // keyboard volume shortcuts)
      final supported = context.select<ConnectProvider, bool>(
        (c) => c.activeDevice?.supportsVolume ?? false,
      );
      if (supported) {
        onChanged = connect.setVolume;
        onMute = () => connect.setVolume(volume > 0 ? 0 : 0.5);
      } else {
        onMute = () => AppToast.show(
          context,
          context.l10n.connectVolumeUnsupported(
            connect.activeDevice?.name ?? '',
          ),
          icon: Icons.volume_off_rounded,
          tone: ToastTone.warning,
        );
      }
    } else {
      final playback = context.read<PlaybackProvider>();
      volume = context.select<PlaybackProvider, double>((p) => p.volume);
      onChanged = playback.setVolume;
      onChangeEnd = (v) => playback.setVolume(v, persist: true);
      onMute = playback.toggleMute;
    }
    final muted = volume == 0;
    // Matches the "40-wide label + 8 gap" at both ends of the (local) progress
    // bar; the remote progress bar has no gap
    final gap = SizedBox(width: remote ? 0 : 8);

    return Row(
      children: [
        SizedBox(
          width: 40,
          child: IconButton(
            icon: Icon(
              muted ? Icons.volume_off_rounded : Icons.volume_mute_rounded,
              size: 18,
            ),
            color: Colors.white60,
            tooltip: muted
                ? context.l10n.playerUnmute
                : context.l10n.playerMute,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 40, height: 28),
            onPressed: onMute,
          ),
        ),
        gap,
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 4,
              activeTrackColor: Colors.white,
              inactiveTrackColor: Colors.white24,
              thumbColor: Colors.white,
              // Same thumb / touch radius as the progress bar so the two tracks
              // line up exactly
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 10),
              trackShape: const RoundedRectSliderTrackShape(),
            ),
            child: Slider(
              value: volume.clamp(0.0, 1.0),
              onChanged: onChanged,
              onChangeEnd: onChangeEnd,
            ),
          ),
        ),
        gap,
        const SizedBox(
          width: 40,
          height: 28,
          child: Icon(Icons.volume_up_rounded, size: 18, color: Colors.white60),
        ),
      ],
    );
  }
}

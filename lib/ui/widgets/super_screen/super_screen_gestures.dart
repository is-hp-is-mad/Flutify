import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/platform/tv_mode.dart';
import '../../../l10n/l10n.dart';
import '../../../models/shortcut_settings.dart';
import '../../../services/screen_reader/screen_reader.dart';
import '../../../services/super_screen/super_screen_channel.dart';
import '../../../theme/flutify_tokens.dart';
import '../../../theme/md3e_typography.dart';
import '../keyboard_shortcuts.dart';

/// How to use the super screen, in the words for this platform. Shared by the
/// note before it opens and the small hint in its corner.
class SuperScreenHelp {
  SuperScreenHelp._();

  static bool get _desktop =>
      !kIsWeb &&
      switch (defaultTargetPlatform) {
        TargetPlatform.windows ||
        TargetPlatform.macOS ||
        TargetPlatform.linux => true,
        _ => false,
      };

  static String? _keys(ShortcutSettings shortcuts, List<AppShortcut> actions) {
    final keys = [
      for (final action in actions)
        if (AppShortcuts.comboOf(shortcuts, action) case final combo?)
          AppShortcuts.capsOf(combo).join('+'),
    ];
    return keys.length == actions.length ? keys.join(' / ') : null;
  }

  static String exit(AppLocalizations l10n) => TvMode.isActive
      ? l10n.superScreenHelpExitRemote
      : _desktop
      ? l10n.superScreenHelpExitDesktop
      : l10n.superScreenHelpExit;

  static String pause(AppLocalizations l10n, ShortcutSettings shortcuts) {
    if (TvMode.isActive) return l10n.superScreenHelpPauseRemote;
    final keys = _desktop ? _keys(shortcuts, [AppShortcut.playPause]) : null;
    return keys == null
        ? l10n.superScreenHelpPause
        : l10n.superScreenHelpPauseKeys(keys);
  }

  static String skip(AppLocalizations l10n, ShortcutSettings shortcuts) {
    if (TvMode.isActive) return l10n.superScreenHelpSkipRemote;
    final keys = _desktop
        ? _keys(shortcuts, [AppShortcut.previous, AppShortcut.next])
        : null;
    return keys == null
        ? l10n.superScreenHelpSkip
        : l10n.superScreenHelpSkipKeys(keys);
  }

  /// [rear]: the display on the back of a phone, which has no back button.
  static List<String> all(
    AppLocalizations l10n,
    ShortcutSettings shortcuts, {
    bool rear = false,
  }) => [
    rear ? l10n.superScreenHelpExitRear : exit(l10n),
    pause(l10n, shortcuts),
    skip(l10n, shortcuts),
    if (TvMode.isActive) l10n.superScreenHelpAdjustRemote,
  ];
}

/// Operates the super screen without any visible controls, the same way on
/// every display:
///
/// - long press, right click, Esc, or the back button twice: leave;
/// - double tap, or the play / pause key: pause and resume;
/// - swipe left / right (finger, mouse or trackpad), or the skip keys: next /
///   previous track, once per swipe;
/// - a single tap only shows these rules again, small, in a corner.
///
/// The hint also shows for a moment at the start. With a screen reader, which
/// has gestures of its own, it stays and gets a close button.
class SuperScreenGestures extends StatefulWidget {
  final Widget child;
  final ValueChanged<SuperScreenCommand> onCommand;
  final ShortcutSettings shortcuts;

  /// Buttons next to the hint; left out when null.
  final VoidCallback? onAdjust;
  final VoidCallback? onKeepDisplays;

  /// Takes the back button instead of leaving; returns false when there is
  /// nothing to go back from.
  final bool Function()? onBack;

  /// This is the rear display of a phone: tiny, and with cameras on the left.
  final bool rear;

  const SuperScreenGestures({
    super.key,
    required this.child,
    required this.onCommand,
    this.shortcuts = const ShortcutSettings(),
    this.onAdjust,
    this.onKeepDisplays,
    this.onBack,
    this.rear = false,
  });

  static const Duration hintTime = Duration(seconds: 4);

  /// The second press of the back button has to follow within this time.
  static const Duration backTime = Duration(seconds: 2);

  @override
  State<SuperScreenGestures> createState() => _SuperScreenGesturesState();
}

enum _Hint { none, help, backAgain }

class _SuperScreenGesturesState extends State<SuperScreenGestures> {
  final Listenable _screenReader = ScreenReader.changes;
  _Hint _hint = _Hint.help;
  Timer? _hintTimer;
  bool _cursor = true;
  Timer? _cursorTimer;
  Offset? _lastHover;
  double _drag = 0;
  final _ScrollSwipe _scroll = _ScrollSwipe();

  @override
  void initState() {
    super.initState();
    _screenReader.addListener(_onScreenReader);
    _hideLater(SuperScreenGestures.hintTime);
    _hideCursorLater();
  }

  @override
  void dispose() {
    _screenReader.removeListener(_onScreenReader);
    _hintTimer?.cancel();
    _cursorTimer?.cancel();
    super.dispose();
  }

  void _onScreenReader() => setState(() {});

  void _showHint(_Hint hint, Duration time) {
    setState(() => _hint = hint);
    _hideLater(time);
  }

  void _hideLater(Duration time) {
    _hintTimer?.cancel();
    _hintTimer = Timer(time, () => setState(() => _hint = _Hint.none));
  }

  void _hideCursorLater() {
    _cursorTimer?.cancel();
    _cursorTimer = Timer(
      SuperScreenGestures.hintTime,
      () => setState(() => _cursor = false),
    );
  }

  void _onHover(PointerHoverEvent event) {
    if (event.position == _lastHover) return;
    _lastHover = event.position;
    if (!_cursor) setState(() => _cursor = true);
    _hideCursorLater();
  }

  void _exit() => widget.onCommand(SuperScreenCommand.exit);
  void _toggle() => widget.onCommand(SuperScreenCommand.toggle);
  void _next() => widget.onCommand(SuperScreenCommand.next);
  void _previous() => widget.onCommand(SuperScreenCommand.previous);

  void _onBack() {
    if (widget.onBack?.call() ?? false) return;
    if (_hint == _Hint.backAgain) return _exit();
    _showHint(_Hint.backAgain, SuperScreenGestures.backTime);
  }

  void _onDragEnd(DragEndDetails details) {
    final width = context.size?.width ?? 0;
    final velocity = details.primaryVelocity ?? 0;
    final threshold = math.max(48, width * 0.1);
    if (_drag < -threshold || velocity < -500) {
      _next();
    } else if (_drag > threshold || velocity > 500) {
      _previous();
    }
  }

  /// Trackpads whose driver only sends scroll events, not a gesture.
  void _onSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    switch (_scroll.add(event)) {
      case > 0:
        _next();
      case < 0:
        _previous();
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final combo = AppShortcuts.comboOf(widget.shortcuts, AppShortcut.playPause);
    if (combo == null || !AppShortcuts.matches(combo, event)) {
      return KeyEventResult.ignored;
    }
    if (event is KeyDownEvent) _toggle();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (popped, _) {
      if (!popped) _onBack();
    },
    child: CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): _exit,
        ?AppShortcuts.activator(widget.shortcuts, AppShortcut.next): _next,
        ?AppShortcuts.activator(widget.shortcuts, AppShortcut.previous):
            _previous,
      },
      child: Focus(
        autofocus: true,
        onKeyEvent: _onKey,
        child: MouseRegion(
          cursor: _cursor ? MouseCursor.defer : SystemMouseCursors.none,
          onHover: _onHover,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Listener(
                onPointerSignal: _onSignal,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  // Waits until a second tap can no longer follow, so a double
                  // tap never flashes the hint.
                  onTap: () =>
                      _showHint(_Hint.help, SuperScreenGestures.hintTime),
                  onDoubleTap: _toggle,
                  onLongPress: _exit,
                  onSecondaryTapUp: (_) => _exit(),
                  onHorizontalDragStart: (_) => _drag = 0,
                  onHorizontalDragUpdate: (details) =>
                      _drag += details.delta.dx,
                  onHorizontalDragEnd: _onDragEnd,
                  child: widget.child,
                ),
              ),
              Align(
                alignment: Alignment.bottomRight,
                child: SafeArea(child: _corner(context)),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _corner(BuildContext context) {
    final l10n = context.l10n;
    final reader = ScreenReader.isActive(context);
    final visible = reader || _hint != _Hint.none;
    final text = _hint == _Hint.backAgain
        ? l10n.superScreenBackAgain
        : SuperScreenHelp.all(
            l10n,
            widget.shortcuts,
            rear: widget.rear,
          ).join(' · ');
    Widget button(IconData icon, String label, VoidCallback onPressed) =>
        IconButton(
          icon: Icon(icon, size: 18),
          color: Colors.white,
          tooltip: label,
          constraints: const BoxConstraints.tightFor(width: 40, height: 40),
          padding: EdgeInsets.zero,
          onPressed: onPressed,
        );
    return IgnorePointer(
      ignoring: !visible,
      child: ExcludeSemantics(
        excluding: !visible,
        child: AnimatedOpacity(
          opacity: visible ? 1 : 0,
          duration: context.motion(const Duration(milliseconds: 220)),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              widget.rear ? MediaQuery.sizeOf(context).width * 0.31 : 10,
              10,
              10,
              widget.rear ? 6 : 10,
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Padding(
                      padding: widget.rear
                          ? const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            )
                          : const EdgeInsets.fromLTRB(14, 8, 14, 8),
                      child: Text(
                        text,
                        style: TextStyle(
                          fontFamily: MD3ETypography.fontFamily,
                          fontSize: widget.rear ? 9 : 12,
                          height: 1.4,
                          color: Colors.white70,
                          decoration: TextDecoration.none,
                        ),
                      ),
                    ),
                  ),
                  if (widget.onAdjust case final onAdjust?)
                    button(
                      Icons.tune_rounded,
                      l10n.superScreenAdjust,
                      onAdjust,
                    ),
                  if (widget.onKeepDisplays case final onKeep?)
                    button(
                      Icons.close_fullscreen_rounded,
                      l10n.superScreenKeepOthers,
                      onKeep,
                    ),
                  if (reader)
                    button(Icons.close_rounded, l10n.superScreenExit, _exit),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Turns a run of horizontal scroll events into one swipe. The events that
/// follow from momentum belong to the same run: a new one starts only after a
/// pause.
class _ScrollSwipe {
  static const Duration _pause = Duration(milliseconds: 250);
  static const double _distance = 60;

  Duration? _last;
  double _sum = 0;
  bool _done = false;

  /// 1 when [event] completes a swipe to the left, -1 to the right, else 0.
  int add(PointerScrollEvent event) {
    final last = _last;
    _last = event.timeStamp;
    if (last == null || event.timeStamp - last > _pause) {
      _sum = 0;
      _done = false;
    }
    final delta = event.scrollDelta;
    if (_done || delta.dx.abs() <= delta.dy.abs()) return 0;
    _sum += delta.dx;
    if (_sum.abs() < _distance) return 0;
    _done = true;
    return _sum > 0 ? 1 : -1;
  }
}

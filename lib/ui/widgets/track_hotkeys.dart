import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/track.dart';
import 'track_menu.dart';

/// Track hotkeys (desktop): pressing [TrackAction.activator] while hovering a
/// track row is the same as choosing that item in the row's menu.
///
/// The official desktop app acts on the "selected row"; in Flutify a single
/// click plays the row and there is no selection, so it acts on the row
/// under the mouse instead. Not intercepted while a text field has focus
/// (letter keys belong to the input). Placed on the shell; key events bubble
/// up from the focused widget.
class TrackHotkeys extends StatelessWidget {
  final Widget child;

  const TrackHotkeys({super.key, required this.child});

  static _HoverTarget? _target;

  /// Reported when the mouse enters / moves over a track row ([position] is
  /// global; submenus open there).
  static void hover(
    BuildContext context,
    SpotifyTrack track,
    Offset position,
  ) => _target = _HoverTarget(context, track, position);

  /// The mouse left the track row.
  static void leave(BuildContext context) {
    if (identical(_target?.context, context)) _target = null;
  }

  static bool get _typing =>
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorStateOfType<EditableTextState>() !=
      null;

  static KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final target = _target;
    if (event is! KeyDownEvent ||
        target == null ||
        !target.context.mounted ||
        _typing) {
      return KeyEventResult.ignored;
    }
    for (final action in TrackAction.values) {
      final activator = action.activator;
      if (activator == null ||
          !activator.accepts(event, HardwareKeyboard.instance)) {
        continue;
      }
      if (!TrackMenu.isAvailable(target.context, target.track, action)) {
        return KeyEventResult.ignored;
      }
      TrackMenu.perform(
        target.context,
        target.track,
        action,
        position: target.position,
      );
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _onKey,
      child: child,
    );
  }
}

class _HoverTarget {
  final BuildContext context;
  final SpotifyTrack track;
  final Offset position;

  const _HoverTarget(this.context, this.track, this.position);
}

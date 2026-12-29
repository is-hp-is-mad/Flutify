import 'dart:async';

import 'package:flutter/material.dart';

import '../../../services/immersive/immersive_glass.dart';
import '../../../theme/flutify_tokens.dart';

/// Puts the system's own tab bar exactly over Flutify's ([child]) while the
/// immersive light theme is on.
///
/// The system bar floats above everything Flutter draws, so it steps aside
/// whenever something of Flutter's has to be on top: a dialog, a sheet, the
/// player, the keyboard. [child] keeps its place in the layout and shows
/// through at those times, and also until the system reports that its bar is on
/// screen, so there is always exactly one bar to see.
class ImmersiveBarHost extends StatefulWidget {
  const ImmersiveBarHost({
    super.key,
    required this.index,
    required this.labels,
    required this.onSelected,
    required this.child,
  });

  final int index;
  final List<String> labels;
  final ValueChanged<int> onSelected;
  final Widget child;

  @override
  State<ImmersiveBarHost> createState() => _ImmersiveBarHostState();
}

class _ImmersiveBarHostState extends State<ImmersiveBarHost> {
  final ImmersiveGlass _native = ImmersiveGlass.instance;
  bool _wanted = false;
  bool _covered = false;

  /// Runs while whatever covered the bar slides away: the system bar would
  /// float above it at once.
  Timer? _uncovering;
  static const Duration _uncoverTime = Duration(milliseconds: 350);

  void _onTab(int index) {
    if (mounted) widget.onSelected(index);
  }

  /// The position is only known after layout.
  void _place(Duration _) {
    if (!mounted || !_wanted || _uncovering != null) return;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final colors = Theme.of(context).colorScheme;
    _native
      ..onTab = _onTab
      ..showBar(
        ImmersiveBarConfig(
          rect: box.localToGlobal(Offset.zero) & box.size,
          labels: widget.labels,
          index: widget.index,
          accent: colors.primary,
          foreground: colors.onSurface,
        ),
      );
  }

  @override
  void dispose() {
    _uncovering?.cancel();
    if (_native.onTab == _onTab) {
      _native
        ..onTab = null
        ..hideBar();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final wanted =
        (ModalRoute.isCurrentOf(context) ?? true) &&
        MediaQuery.viewInsetsOf(context).bottom == 0;
    if (wanted && !_wanted && _covered) {
      _uncovering?.cancel();
      _uncovering = Timer(_uncoverTime, () {
        _uncovering = null;
        _place(Duration.zero);
      });
    }
    _covered = !wanted;
    _wanted = wanted;
    if (_wanted) {
      WidgetsBinding.instance.addPostFrameCallback(_place);
    } else if (_native.onTab == _onTab) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_wanted || !mounted) _native.hideBar();
      });
    }
    return ValueListenableBuilder<bool>(
      valueListenable: _native.barShown,
      child: widget.child,
      builder: (context, shown, child) {
        final hidden = shown && _wanted;
        return ExcludeSemantics(
          excluding: hidden,
          child: IgnorePointer(
            ignoring: hidden,
            child: AnimatedOpacity(
              opacity: hidden ? 0 : 1,
              // At once when it has to be there again.
              duration: hidden
                  ? context.motion(const Duration(milliseconds: 120))
                  : Duration.zero,
              child: child,
            ),
          ),
        );
      },
    );
  }
}

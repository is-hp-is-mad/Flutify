import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../services/ohos/ohos_features.dart';
import '../../../theme/flutify_tokens.dart';

/// Which side of a phone's screen the thumb reaches.
abstract final class HandReach {
  /// The hand to arrange buttons for; subscribes, so call it in build.
  ///
  /// Always [ReachHand.none] outside HarmonyOS, and on tablets, unfolded
  /// phones and landscape, which are not held in one hand.
  static ReachHand of(BuildContext context) {
    final hand = context.select<OhosFeatures?, ReachHand>(
      (f) => f?.hand ?? ReachHand.none,
    );
    if (hand == ReachHand.none) return hand;
    final size = MediaQuery.sizeOf(context);
    return size.width < 600 && size.height > size.width ? hand : ReachHand.none;
  }

  /// Whether buttons that usually sit on the right belong on the left. The
  /// usual layout already suits the right hand.
  static bool leftOf(BuildContext context) => of(context) == ReachHand.left;
}

/// Rebuilds [builder] for the other hand while faded out, so buttons change
/// sides without crossing the text.
class HandSwap extends StatefulWidget {
  const HandSwap({super.key, required this.left, required this.builder});

  /// See [HandReach.leftOf].
  final bool left;
  final Widget Function(BuildContext context, bool left) builder;

  @override
  State<HandSwap> createState() => _HandSwapState();
}

class _HandSwapState extends State<HandSwap>
    with SingleTickerProviderStateMixin {
  late final AnimationController _fade = AnimationController(
    vsync: this,
    value: 1,
  );
  late bool _shown = widget.left;

  @override
  void didUpdateWidget(HandSwap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.left != oldWidget.left) _swap();
  }

  Future<void> _swap() async {
    final half = context.motion(const Duration(milliseconds: 130));
    try {
      await _fade.animateTo(0, duration: half, curve: Curves.easeOut).orCancel;
      if (!mounted) return;
      setState(() => _shown = widget.left);
      await _fade.animateTo(1, duration: half, curve: Curves.easeIn).orCancel;
    } on TickerCanceled {
      // A newer swap took over, or the widget is gone.
    }
  }

  @override
  void dispose() {
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      FadeTransition(opacity: _fade, child: widget.builder(context, _shown));
}

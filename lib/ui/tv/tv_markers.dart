import 'package:flutter/widgets.dart';

/// Marks the parts around the content that stay the same on every page (top
/// bar, library, player bar). A new page puts the remote control's frame on
/// its own content and not on these.
class TvChrome extends StatelessWidget {
  /// The bar of what is playing. Below a long list it would be far away, so
  /// left and right lead there from where nothing else is on that side.
  final bool player;
  final Widget child;

  const TvChrome({super.key, this.player = false, required this.child});

  @override
  Widget build(BuildContext context) => child;
}

/// Gives a control that is not a [Slider] but works like one to the remote
/// control: left and right change [value].
class TvAdjustable extends StatelessWidget {
  final double value;
  final double min;
  final double max;
  final double? step;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeEnd;
  final Widget child;

  const TvAdjustable({
    super.key,
    required this.value,
    this.min = 0,
    this.max = 1,
    this.step,
    required this.onChanged,
    this.onChangeEnd,
    required this.child,
  });

  @override
  Widget build(BuildContext context) => child;
}

/// Takes the arrow keys and OK of the remote control on a page that has
/// nothing to choose from. Without [onKey] they work as everywhere else.
class TvKeys extends StatelessWidget {
  final ValueChanged<KeyEvent>? onKey;
  final Widget child;

  const TvKeys({super.key, required this.onKey, required this.child});

  @override
  Widget build(BuildContext context) => child;
}

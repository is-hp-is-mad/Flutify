import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../l10n/l10n.dart';
import '../../../providers/sleep_timer_provider.dart';
import 'sleep_timer_menu.dart';

/// Sleep timer indicator on the player bar: shown only while the timer is on
/// (moon icon + remaining-time tooltip); tap to pick again or turn it off.
class SleepTimerIndicator extends StatelessWidget {
  final ButtonStyle? style;

  const SleepTimerIndicator({super.key, this.style});

  /// Whether the timer is on (the parent uses this to decide whether to
  /// reserve space for it).
  static bool isActive(BuildContext context) =>
      context.select<SleepTimerProvider?, bool>((t) => t?.active ?? false);

  @override
  Widget build(BuildContext context) {
    final timer = context.watch<SleepTimerProvider?>();
    if (timer == null || !timer.active) return const SizedBox.shrink();
    return Builder(
      // Separate context: the menu anchors below the button
      builder: (buttonContext) => IconButton(
        icon: const Icon(Icons.bedtime_rounded, size: 18),
        color: Theme.of(context).colorScheme.primary,
        tooltip: SleepTimerMenu.statusLabel(context.l10n, timer),
        style: style,
        onPressed: () => SleepTimerMenu.show(buttonContext),
      ),
    );
  }
}

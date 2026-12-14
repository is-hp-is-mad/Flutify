import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../l10n/formatters.dart';
import '../../../l10n/l10n.dart';
import '../../../providers/sleep_timer_provider.dart';
import '../../../theme/flutify_tokens.dart';
import '../../shell/shell_breakpoints.dart';
import '../app_modal.dart';
import '../menu/desktop_menu.dart';
import '../toast/app_toast.dart';

/// Sleep timer picker: a popup menu at [position] on desktop, a bottom sheet
/// on mobile.
///
/// Options: 5 / 10 / 15 / 30 / 45 minutes, 1 hour, end of this track; when
/// the timer is on, the current option is checked and an extra `关闭定时器`
/// option appears.
class SleepTimerMenu {
  SleepTimerMenu._();

  static const Object _off = Object();

  static String presetLabel(AppLocalizations l10n, SleepTimerPreset preset) =>
      switch (preset) {
        SleepTimerPreset.endOfTrack => l10n.sleepTimerEndOfTrack,
        SleepTimerPreset.hour1 => l10n.sleepTimerHour,
        _ => l10n.sleepTimerMinutes(preset.duration!.inMinutes),
      };

  /// One-line description of the current state (player bar indicator
  /// tooltip, menu title); null when off.
  static String? statusLabel(AppLocalizations l10n, SleepTimerProvider timer) {
    if (!timer.active) return null;
    final remaining = timer.remaining;
    if (remaining == null) return l10n.sleepTimerEndOfTrackActive;
    return l10n.sleepTimerRemaining(Formatters.formatDuration(remaining));
  }

  static Future<bool> show(BuildContext context, {Offset? position}) async {
    final timer = context.read<SleepTimerProvider?>();
    if (timer == null) return false;
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.maybeOf(context);

    final Object? picked =
        GlassMenuScope.of(context) ||
            ShellBreakpoints.isDesktop(MediaQuery.sizeOf(context).width)
        ? await DesktopMenu.show<Object>(
            context,
            position ?? DesktopMenu.anchorOf(context),
            [
              for (final preset in SleepTimerPreset.values)
                DesktopMenu.check<Object>(
                  preset,
                  presetLabel(l10n, preset),
                  checked: timer.preset == preset,
                ),
              if (timer.active) ...[
                DesktopMenu.divider,
                DesktopMenu.item<Object>(
                  _off,
                  Icons.timer_off_outlined,
                  l10n.sleepTimerOff,
                ),
              ],
            ],
          )
        : await showAppBottomSheet<Object>(
            context: context,
            useRootNavigator: true,
            builder: (ctx) => _SleepTimerSheet(timer: timer),
          );

    if (picked == null) return false;
    if (identical(picked, _off)) {
      timer.cancel();
      AppToast.showOn(
        messenger,
        l10n.toastSleepTimerOff,
        icon: Icons.bedtime_off_rounded,
      );
    } else if (picked is SleepTimerPreset) {
      timer.start(picked);
      AppToast.showOn(
        messenger,
        l10n.toastSleepTimerSet(presetLabel(l10n, picked)),
        icon: Icons.bedtime_rounded,
        tone: ToastTone.success,
      );
    }
    return true;
  }
}

class _SleepTimerSheet extends StatelessWidget {
  final SleepTimerProvider timer;

  const _SleepTimerSheet({required this.timer});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final primary = Theme.of(context).colorScheme.primary;
    final hyper = context.tokens.hyperMaterial;
    final status = SleepTimerMenu.statusLabel(l10n, timer);
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Text(
                l10n.sleepTimer,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (status != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  status,
                  style: TextStyle(color: primary, fontWeight: FontWeight.w600),
                ),
              ),
            for (final preset in SleepTimerPreset.values)
              ListTile(
                selected: hyper && timer.preset == preset,
                selectedColor: primary,
                title: Text(SleepTimerMenu.presetLabel(l10n, preset)),
                // Soft glass: the current preset is shown in blue text with
                // no check mark (HyperOS)
                trailing: !hyper && timer.preset == preset
                    ? Icon(Icons.check_rounded, color: primary)
                    : null,
                onTap: () => Navigator.pop(context, preset),
              ),
            if (timer.active)
              ListTile(
                leading: const Icon(Icons.timer_off_outlined),
                title: Text(l10n.sleepTimerOff),
                onTap: () => Navigator.pop(context, SleepTimerMenu._off),
              ),
          ],
        ),
      ),
    );
  }
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../l10n/l10n.dart';
import '../../../providers/preferences_provider.dart';
import '../../../services/super_screen/super_screen_channel.dart';
import '../../../services/super_screen/super_screen_controls.dart';
import '../../shell/desktop/desktop_window.dart';
import '../app_button.dart';
import '../app_modal.dart';
import '../flutify_dialog.dart';
import 'super_screen_settings_list.dart';

/// Offers to start the super screen on a display that was just connected to
/// this computer, unless the user turned that off.
///
/// Which displays count as new is up to [SuperScreenControls.newDisplay].
class SuperScreenDisplayPrompt extends StatefulWidget {
  final Widget child;

  const SuperScreenDisplayPrompt({super.key, required this.child});

  @override
  State<SuperScreenDisplayPrompt> createState() =>
      _SuperScreenDisplayPromptState();
}

class _SuperScreenDisplayPromptState extends State<SuperScreenDisplayPrompt> {
  SuperScreenControls? _controls;
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    _controls = context.read<SuperScreenControls?>()?..addListener(_onControls);
  }

  @override
  void dispose() {
    _controls?.removeListener(_onControls);
    super.dispose();
  }

  void _onControls() {
    if (_asking || _controls?.newDisplay == null) return;
    _asking = true;
    unawaited(_ask());
  }

  Future<void> _ask() async {
    final controls = _controls!;
    final preferences = context.read<PreferencesProvider>();
    // One at a time, when several were connected at once.
    while (true) {
      final display = controls.newDisplay;
      if (display == null || !mounted) break;
      if (!preferences.prefs.superScreen.askNewDisplay) {
        controls.answerNewDisplay(display.id);
        continue;
      }
      // Without music there is no hurry: then the question waits until the
      // window is opened again.
      if (controls.state.playing) unawaited(DesktopWindow.reveal());
      final start = await showAppDialog<bool>(
        context: context,
        builder: (_) => _NewDisplayDialog(display: display),
      );
      controls.answerNewDisplay(display.id);
      if (start ?? false) await controls.setDisplay(display.id, on: true);
    }
    _asking = false;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Pops true to start. Goes away by itself when the display is unplugged.
class _NewDisplayDialog extends StatefulWidget {
  final SuperScreenDisplay display;

  const _NewDisplayDialog({required this.display});

  @override
  State<_NewDisplayDialog> createState() => _NewDisplayDialogState();
}

class _NewDisplayDialogState extends State<_NewDisplayDialog> {
  late final SuperScreenControls _controls;
  bool _never = false;

  @override
  void initState() {
    super.initState();
    _controls = context.read<SuperScreenControls>()..addListener(_onControls);
  }

  @override
  void dispose() {
    _controls.removeListener(_onControls);
    super.dispose();
  }

  void _onControls() {
    if (_controls.newDisplay?.id == widget.display.id) return;
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) return;
    _controls.removeListener(_onControls);
    Navigator.of(context).removeRoute(route);
  }

  void _answer(bool start) {
    if (_never) {
      updateSuperScreen(context, (s) => s.copyWith(askNewDisplay: false));
    }
    Navigator.pop(context, start);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return FlutifyDialog(
      icon: const Icon(Icons.tv_rounded),
      title: l10n.superScreenNewDisplayTitle,
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.superScreenNewDisplayBody(displayName(l10n, widget.display)),
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 8),
            Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: () => setState(() => _never = !_never),
                borderRadius: BorderRadius.circular(12),
                child: Row(
                  children: [
                    AppCheckbox(
                      value: _never,
                      onChanged: (v) => setState(() => _never = v ?? false),
                    ),
                    Expanded(
                      child: Text(
                        l10n.superScreenNewDisplayNever,
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        AppButton.text(
          onPressed: () => _answer(false),
          child: Text(l10n.commonCancel),
        ),
        AppButton.filled(
          autofocus: true,
          onPressed: () => _answer(true),
          child: Text(l10n.superScreenNewDisplayStart),
        ),
      ],
    );
  }
}

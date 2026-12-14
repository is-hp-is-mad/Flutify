import 'package:flutter/material.dart';
import 'package:hyper_glass/hyper_ui.dart' show HySwitch, HyperTheme;
import 'package:material_3_expressive/material_3_expressive.dart'
    show M3ESwitch;

import '../../theme/flutify_tokens.dart';

/// Switch: an [M3ESwitch] with MD3E, a miuix sliding switch with soft glass
/// (color follows the accent).
class AppSwitch extends StatelessWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;

  const AppSwitch({super.key, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    if (!tokens.hyperMaterial) {
      return M3ESwitch(value: value, onChanged: onChanged);
    }
    final changed = onChanged;
    return HyperTheme(
      primary: tokens.accent,
      child: IgnorePointer(
        ignoring: changed == null,
        child: Opacity(
          opacity: changed == null ? 0.4 : 1,
          child: HySwitch(value: value, onChanged: changed ?? (_) {}),
        ),
      ),
    );
  }
}

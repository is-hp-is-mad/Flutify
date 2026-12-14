import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// In-place "copied" feedback: after copying, the button briefly turns into a
/// check mark + `已复制`, then restores itself.
///
/// All copy actions in the share sheet use this instead of a SnackBar: the
/// feedback appears where the user just tapped, is not hidden by the dialog,
/// and does not fight the bottom player bar for space.
mixin CopiedFlash<T extends StatefulWidget> on State<T> {
  /// How long the feedback lasts.
  static const Duration hold = Duration(milliseconds: 1800);

  bool _copied = false;
  Timer? _timer;

  bool get copied => _copied;

  /// Writes to the clipboard and enters the "copied" state; repeated taps
  /// restart the timer.
  Future<void> copyAndFlash(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    unawaited(HapticFeedback.selectionClick());
    _timer?.cancel();
    setState(() => _copied = true);
    _timer = Timer(hold, () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

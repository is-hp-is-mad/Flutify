import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../providers/preferences_provider.dart';
import '../../services/screen_awake/screen_awake.dart';

/// Keeps the screen on while the lyrics UI is shown (when enabled under "Custom
/// features" in settings).
///
/// Wraps the lyrics view: auto screen-off is restored when the lyrics view is
/// unmounted, when it is collapsed and kept in an Offstage like the Android
/// player screen does (with the enclosing TickerMode off), and when the switch
/// is turned off.
class LyricsKeepAwake extends StatefulWidget {
  final Widget child;

  const LyricsKeepAwake({super.key, required this.child});

  @override
  State<LyricsKeepAwake> createState() => _LyricsKeepAwakeState();
}

class _LyricsKeepAwakeState extends State<LyricsKeepAwake> {
  @override
  Widget build(BuildContext context) {
    final enabled = context.select<PreferencesProvider?, bool>(
      (p) => p?.prefs.lyricsKeepScreenOn ?? false,
    );
    if (enabled && TickerMode.valuesOf(context).enabled) {
      ScreenAwake.acquire(this);
    } else {
      ScreenAwake.release(this);
    }
    return widget.child;
  }

  @override
  void dispose() {
    ScreenAwake.release(this);
    super.dispose();
  }
}

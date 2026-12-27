import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../providers/playback_provider.dart';

/// Saves the playback session when the app goes to the background / is about
/// to be reclaimed by the system (on phones, swiping the app away kills the
/// process outright). Window close on desktop is handled by
/// `DesktopWindow.addBeforeCloseHook`.
class PlaybackSessionKeeper extends StatefulWidget {
  final Widget child;

  final VoidCallback? onInactive;

  const PlaybackSessionKeeper({
    super.key,
    required this.child,
    this.onInactive,
  });

  @override
  State<PlaybackSessionKeeper> createState() => _PlaybackSessionKeeperState();
}

class _PlaybackSessionKeeperState extends State<PlaybackSessionKeeper> {
  late final AppLifecycleListener _listener;

  @override
  void initState() {
    super.initState();
    _listener = AppLifecycleListener(
      onInactive: () => widget.onInactive?.call(),
      onHide: _flush,
      onPause: _flush,
      onDetach: _flush,
    );
  }

  void _flush() {
    if (!mounted) return;
    context.read<PlaybackProvider>().flushSession();
  }

  @override
  void dispose() {
    _listener.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

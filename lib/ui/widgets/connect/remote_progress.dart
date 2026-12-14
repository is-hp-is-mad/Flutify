import 'dart:async';
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../l10n/formatters.dart';
import '../../../providers/connect_provider.dart';
import 'connect_actions.dart';

/// Remote playback progress: the server only pushes on state changes, so
/// progress is extrapolated every 500ms as "snapshot position + server time
/// delta".
class RemoteProgressBuilder extends StatefulWidget {
  final Widget Function(BuildContext context, int positionMs, int durationMs)
  builder;

  const RemoteProgressBuilder({super.key, required this.builder});

  @override
  State<RemoteProgressBuilder> createState() => _RemoteProgressBuilderState();
}

class _RemoteProgressBuilderState extends State<RemoteProgressBuilder> {
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final connect = context.watch<ConnectProvider>();
    final player = connect.player;
    return widget.builder(
      context,
      player.positionAt(connect.serverNowMs),
      player.durationMs,
    );
  }
}

/// Remote progress bar: time + draggable slider; sends a seek to the remote
/// device on release.
class RemoteScrubber extends StatefulWidget {
  /// Compact mode (desktop player bar): thin track, small thumb.
  final bool compact;
  final double? compactProgress;

  /// Color (white for the lyrics glass controls); follows the theme when null.
  final Color? activeColor;
  final Color? inactiveColor;
  final Color? labelColor;

  const RemoteScrubber({
    super.key,
    this.compact = true,
    this.compactProgress,
    this.activeColor,
    this.inactiveColor,
    this.labelColor,
  });

  @override
  State<RemoteScrubber> createState() => _RemoteScrubberState();
}

class _RemoteScrubberState extends State<RemoteScrubber> {
  /// Position while dragging (milliseconds); follows the extrapolated progress
  /// when null.
  double? _dragMs;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final compactness = widget.compactProgress ?? (widget.compact ? 1.0 : 0.0);
    final labelStyle = theme.textTheme.labelSmall?.copyWith(
      color: widget.labelColor ?? colorScheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    return RemoteProgressBuilder(
      builder: (context, positionMs, durationMs) {
        final max = durationMs > 0 ? durationMs.toDouble() : 1.0;
        final value = (_dragMs ?? positionMs.toDouble()).clamp(0.0, max);
        return Row(
          children: [
            SizedBox(
              width: 40,
              child: Text(
                Formatters.formatDurationMs(value.round()),
                textAlign: TextAlign.right,
                style: labelStyle,
              ),
            ),
            Expanded(
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: lerpDouble(4, 3, compactness),
                  thumbShape: RoundSliderThumbShape(
                    enabledThumbRadius: lerpDouble(7, 5, compactness)!,
                  ),
                  overlayShape: RoundSliderOverlayShape(
                    overlayRadius: lerpDouble(16, 10, compactness)!,
                  ),
                  activeTrackColor: widget.activeColor,
                  thumbColor: widget.activeColor,
                  inactiveTrackColor: widget.inactiveColor,
                ),
                child: Slider(
                  value: value,
                  max: max,
                  onChanged: durationMs > 0
                      ? (v) => setState(() => _dragMs = v)
                      : null,
                  onChangeEnd: (v) {
                    setState(() => _dragMs = null);
                    final connect = context.read<ConnectProvider>();
                    ConnectActions.run(
                      context,
                      () => connect.seekTo(v.round()),
                    );
                  },
                ),
              ),
            ),
            SizedBox(
              width: 40,
              child: Text(
                Formatters.formatDurationMs(durationMs),
                style: labelStyle,
              ),
            ),
          ],
        );
      },
    );
  }
}

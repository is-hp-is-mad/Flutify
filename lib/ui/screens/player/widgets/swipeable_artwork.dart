import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../l10n/l10n.dart';
import '../../../../providers/connect_provider.dart';
import '../../../../providers/playback_provider.dart';
import '../../../../theme/md3e_shapes.dart';
import '../../../widgets/connect/connect_actions.dart';
import '../../../widgets/cover_image.dart';

/// The large artwork of the full-screen player: drag left / right to change
/// tracks (sent to the remote device in remote mode).
///
/// - While dragging, the artwork follows the finger with a slight rotation and
///   fade;
/// - On release, if it moved more than 25% of the artwork width or was flung
///   faster than 500, it skips to the next track (swipe left) / previous track
///   (swipe right), otherwise it bounces back;
/// - The new artwork fades in with a slight zoom.
class SwipeableArtwork extends StatefulWidget {
  final String url;
  final double size;

  /// Visual size / [size] (the scale factor of the outer FittedBox).
  ///
  /// Finger movement is in screen logical pixels; dividing by this converts it
  /// into [size]'s coordinate space, so the artwork follows the finger 1:1 and
  /// the threshold (25%) and clamp map to the correct visual proportions.
  final double dragScale;
  final Widget? child;

  const SwipeableArtwork({
    super.key,
    required this.url,
    required this.size,
    this.dragScale = 1.0,
    this.child,
  });

  @override
  State<SwipeableArtwork> createState() => _SwipeableArtworkState();
}

class _SwipeableArtworkState extends State<SwipeableArtwork> {
  double _dx = 0;
  bool _dragging = false;

  void _onUpdate(DragUpdateDetails details) {
    final scale = widget.dragScale;
    final delta = scale > 0 ? details.delta.dx / scale : details.delta.dx;
    setState(() => _dx = (_dx + delta).clamp(-widget.size, widget.size));
  }

  void _onEnd(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    final threshold = widget.size * 0.25;
    final next = _dx < -threshold || velocity < -500;
    final previous = _dx > threshold || velocity > 500;

    if (ConnectActions.isRemoteNow(context)) {
      // Remote mode: track changes go to the remote device in use
      final connect = context.read<ConnectProvider>();
      if (next) {
        ConnectActions.run(context, connect.skipNext);
      } else if (previous) {
        ConnectActions.run(context, connect.skipPrevious);
      }
    } else {
      final playback = context.read<PlaybackProvider>();
      if (next) {
        playback.nextTrack();
      } else if (previous) {
        playback.previousTrack(allowRestart: false);
      }
    }
    setState(() {
      _dragging = false;
      _dx = 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    if (!size.isFinite || size <= 0) return const SizedBox.shrink();
    return Semantics(
      hint: context.l10n.playerSwipeHint,
      child: GestureDetector(
        onHorizontalDragStart: (_) => setState(() => _dragging = true),
        onHorizontalDragUpdate: _onUpdate,
        onHorizontalDragEnd: _onEnd,
        onHorizontalDragCancel: () => setState(() {
          _dragging = false;
          _dx = 0;
        }),
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: _dx),
          // Follow the finger directly while dragging; after release, settle
          // back along a bounce curve
          duration: _dragging
              ? Duration.zero
              : const Duration(milliseconds: 320),
          curve: Curves.easeOutBack,
          builder: (context, dx, child) {
            final progress = (dx.abs() / size).clamp(0.0, 1.0);
            return Transform.translate(
              offset: Offset(dx, 0),
              // At rest, skip the center rotation and translucency, so the
              // Alignment.center matrix doesn't introduce sub-pixel offsets at
              // non-integer sizes
              child: dx == 0
                  ? child
                  : Transform.rotate(
                      angle: dx / size * 0.06,
                      child: Opacity(opacity: 1 - progress * 0.5, child: child),
                    ),
            );
          },
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              borderRadius: MD3EShapes.roundedExtraLarge,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withAlpha(120),
                  blurRadius: 28,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 300),
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: ScaleTransition(
                  scale: Tween(begin: 0.94, end: 1.0).animate(animation),
                  child: child,
                ),
              ),
              child:
                  widget.child ??
                  CoverImage(
                    key: ValueKey(widget.url),
                    url: widget.url,
                    size: size,
                    borderRadius: MD3EShapes.roundedExtraLarge,
                  ),
            ),
          ),
        ),
      ),
    );
  }
}

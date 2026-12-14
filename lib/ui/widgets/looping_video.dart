import 'package:flutter/material.dart';

import 'cover_image.dart';
import 'motion_video.dart';

/// Muted, looping portrait short video (official Canvas / watch-feed cards):
/// streams the CDN URL directly.
///
/// All four platforms (Windows / macOS / Linux / Android) render it through a
/// [MotionVideo] native texture, no longer creating a platform-view WebView:
/// - The native player is only created when [active] is true; otherwise only
///   [posterUrl] is drawn (the video's first frame, so switching doesn't jump);
/// - [playing] pauses / resumes an already created video (a light tap pauses
///   without destroying it, so the picture doesn't flash back to the first
///   frame);
/// - The poster always sits above the video and fades out once the first frame
///   arrives; on load failure or a 10-second timeout it falls back to the
///   poster.
class LoopingVideo extends StatelessWidget {
  const LoopingVideo({
    super.key,
    required this.videoUrl,
    this.posterUrl = '',
    this.active = true,
    this.playing = true,
  });

  final String videoUrl;

  /// Video first frame / cover; shown while the video isn't ready or active.
  final String posterUrl;

  /// Whether to create the video (cards not in focus on screen pass false).
  final bool active;

  /// Whether an already created video plays.
  final bool playing;

  @override
  Widget build(BuildContext context) {
    return MotionVideo(
      url: videoUrl,
      placeholder: CoverImage(url: posterUrl),
      active: active,
      playing: playing,
    );
  }
}

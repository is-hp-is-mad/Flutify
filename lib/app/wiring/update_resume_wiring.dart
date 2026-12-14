import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../providers/playback_provider.dart';
import '../../services/auth/spotify_auth_service.dart';
import '../../services/storage/update_state_store.dart';
import '../../services/updates/update_resume.dart';
import '../../services/updates/update_service.dart';

/// Resumes playback after an in-app update.
///
/// When the user taps "install update" while music is playing, the session is
/// saved and a marker is written. After the new version starts (signed in and
/// with a last track), playback starts again automatically.
void wireResumeAfterUpdate({
  required UpdateService? updateService,
  required UpdateStateStore updateState,
  required PlaybackProvider playback,
  required SpotifyAuthService auth,
}) {
  final resume = UpdateResume(updateState);
  updateService?.beforeInstall = () async {
    if (!playback.isPlaybackActive) return;
    await playback.flushSession();
    await resume.mark();
    debugPrint('[Updates] 更新前正在播放：已记下，更新后自动续播');
  };
  unawaited(
    resume.consume().then((shouldResume) {
      if (!shouldResume) return;
      // Start after the first frame: the audio engine, the EME page and the
      // sign-in state are all ready by then.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!auth.isLoggedIn ||
            playback.currentTrack == null ||
            playback.isPlaybackActive) {
          return;
        }
        debugPrint('[playback] 更新前在播放：自动续播');
        unawaited(playback.togglePlayPause());
      });
    }),
  );
}

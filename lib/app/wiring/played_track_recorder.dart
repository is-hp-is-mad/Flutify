import '../../providers/connect_provider.dart';
import '../../providers/playback_provider.dart';
import '../../providers/spotify_provider.dart';

/// Reports each track that starts playing locally to the smart lyrics cache,
/// which keeps lyrics of recently played tracks and evicts idle ones.
///
/// A track is reported once per play: pausing and resuming the same track does
/// not count again, but stopping and playing it later does.
void recordLocalPlays({
  required PlaybackProvider playback,
  required SpotifyProvider spotify,
}) {
  String? lastPlayedId;
  void record() {
    final track = playback.currentTrack;
    if (!playback.isPlaying || track == null || track.id.isEmpty) {
      if (!playback.isPlaying) lastPlayedId = null;
      return;
    }
    if (track.id == lastPlayedId) return;
    lastPlayedId = track.id;
    spotify.recordTrackPlayed(track.id);
  }

  playback.addListener(record);
  record();
}

/// Same as [recordLocalPlays], for tracks playing audibly on another Spotify
/// Connect device that this app is following.
///
/// [spotify] is looked up lazily because the Connect provider is created
/// before the Spotify provider is first read.
void recordRemotePlays({
  required ConnectProvider connect,
  required SpotifyProvider Function() spotify,
}) {
  String? lastRemoteId;
  connect.addListener(() {
    final track = connect.displayTrack;
    if (!connect.hasRemoteSession ||
        !connect.player.isAudible ||
        track == null ||
        track.id.isEmpty) {
      if (!connect.hasRemoteSession || !connect.player.isAudible) {
        lastRemoteId = null;
      }
      return;
    }
    if (track.id == lastRemoteId) return;
    lastRemoteId = track.id;
    spotify().recordTrackPlayed(track.id);
  });
}

import 'package:just_audio_platform_interface/just_audio_platform_interface.dart';
import 'package:just_audio_platform_interface/method_channel_just_audio.dart';

/// just_audio's platform channel, adapted to the HarmonyOS port.
///
/// Before every load just_audio sends the volume and speed to the new player.
/// The port passes them on to AVPlayer right away, which refuses both until a
/// source is prepared and reports that as an error (5400102) a moment later.
/// By then the source is usually loading, and the port fails that load with
/// it: a playable song counts as broken and is skipped. So both wait here until
/// the source is in place.
class OhosJustAudio extends MethodChannelJustAudio {
  /// Has to run before the first `AudioPlayer` loads something.
  static void ensureInstalled() {
    if (JustAudioPlatform.instance is OhosJustAudio) return;
    JustAudioPlatform.instance = OhosJustAudio();
  }

  @override
  Future<AudioPlayerPlatform> init(InitRequest request) async {
    await super.init(request);
    return _OhosAudioPlayer(request.id);
  }
}

class _OhosAudioPlayer extends MethodChannelAudioPlayer {
  _OhosAudioPlayer(super.id);

  bool _prepared = false;
  SetVolumeRequest? _volume;
  SetSpeedRequest? _speed;

  @override
  Future<LoadResponse> load(LoadRequest request) async {
    _prepared = false;
    final response = await super.load(request);
    _prepared = true;
    if (_volume case final volume?) await setVolume(volume);
    if (_speed case final speed?) await setSpeed(speed);
    return response;
  }

  @override
  Future<SetVolumeResponse> setVolume(SetVolumeRequest request) async {
    _volume = request;
    return _prepared ? super.setVolume(request) : SetVolumeResponse();
  }

  @override
  Future<SetSpeedResponse> setSpeed(SetSpeedRequest request) async {
    _speed = request;
    return _prepared ? super.setSpeed(request) : SetSpeedResponse();
  }
}

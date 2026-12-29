import 'package:flutify_app/services/ohos/ohos_features_channel.dart';

/// Records what is asked of the system, and plays its part.
class FakeOhosFeaturesPlatform implements OhosFeaturesPlatform {
  FakeOhosFeaturesPlatform([Set<OhosFeature>? features])
    : features = features ?? OhosFeature.values.toSet();

  final Set<OhosFeature> features;

  bool watchingHand = false;
  bool watchingStand = false;
  bool desktopLyrics = false;
  final List<(String, String?)> lyrics = [];
  final List<String?> handovers = [];
  OhosHandover? pending;

  void Function(int status)? hand;
  void Function(bool standing)? stand;
  void Function()? arrived;
  void Function()? left;

  @override
  Future<Set<OhosFeature>> supported() async => features;

  @override
  Future<bool> watchHoldingHand(bool enabled) async => watchingHand = enabled;

  @override
  Future<bool> watchStand(bool enabled) async => watchingStand = enabled;

  @override
  Future<void> setLyrics(String trackId, String? lrc) async =>
      lyrics.add((trackId, lrc));

  @override
  Future<void> setDesktopLyrics(bool enabled) async => desktopLyrics = enabled;

  @override
  Future<void> setHandover(String? session) async => handovers.add(session);

  @override
  Future<OhosHandover?> takeHandover() async {
    final handover = pending;
    pending = null;
    return handover;
  }

  @override
  set onHoldingHand(void Function(int status)? callback) => hand = callback;
  @override
  set onStand(void Function(bool standing)? callback) => stand = callback;
  @override
  set onHandover(void Function()? callback) => arrived = callback;
  @override
  set onHandedOver(void Function()? callback) => left = callback;
}

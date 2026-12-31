import 'dart:async';

import 'package:flutify_app/core/platform/flutify_platform.dart';
import 'package:flutify_app/services/audio_player_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Plays through a stand-in for the HarmonyOS port of just_audio, which fails
/// a pending load when the volume is set before the player is prepared.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const prefix = 'com.ryanheise.just_audio';

  late Completer<void> prepared;
  late Completer<void> loading;
  late List<double> volumes;

  void mockPlayer(String id) {
    MockStreamHandlerEventSink? events;
    Completer<Object?>? load;
    messenger.setMockStreamHandler(
      EventChannel('$prefix.events.$id'),
      MockStreamHandler.inline(onListen: (_, sink) => events = sink),
    );
    messenger.setMockStreamHandler(
      EventChannel('$prefix.data.$id'),
      MockStreamHandler.inline(onListen: (_, _) {}),
    );
    messenger.setMockMethodCallHandler(MethodChannel('$prefix.methods.$id'), (
      call,
    ) {
      switch (call.method) {
        case 'load':
          final pending = load = Completer<Object?>();
          loading.complete();
          unawaited(
            prepared.future.then((_) {
              if (pending.isCompleted) return;
              events?.success({
                'processingState': 3,
                'updateTime': DateTime.now().millisecondsSinceEpoch,
                'updatePosition': 0,
                'bufferedPosition': 0,
                'duration': 180000000,
                'currentIndex': 0,
              });
              pending.complete({'duration': 180000000});
            }),
          );
          return pending.future;
        case 'setVolume':
          volumes.add((call.arguments as Map)['volume'] as double);
          final pending = load;
          if (pending != null && !pending.isCompleted) {
            pending.completeError(PlatformException(code: '5400102'));
          }
      }
      return Future.value(<Object?, Object?>{});
    });
  }

  setUp(() {
    FlutifyPlatform.debugIsOhosOverride = true;
    prepared = Completer();
    loading = Completer();
    volumes = [];
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.ryanheise.audio_session'),
      (_) async => null,
    );
    messenger.setMockMethodCallHandler(const MethodChannel('$prefix.methods'), (
      call,
    ) async {
      if (call.method == 'init') {
        mockPlayer((call.arguments as Map)['id'] as String);
      }
      return <Object?, Object?>{};
    });
  });

  tearDown(() => FlutifyPlatform.debugIsOhosOverride = null);

  test('changing the volume while a song loads does not fail it', () async {
    final service = AudioPlayerService();
    addTearDown(service.dispose);

    final playing = service.playFile('/song.ogg', autoplay: false);
    await loading.future;
    await service.setVolume(0.4);
    prepared.complete();
    await playing;
    await pumpEventQueue();

    expect(volumes.last, 0.4);
  });
}

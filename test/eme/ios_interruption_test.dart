import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutify_app/core/utils/local_device_name.dart';
import 'package:flutify_app/services/eme/eme_audio_engine.dart';
import 'package:flutify_app/services/eme/eme_player.dart';
import 'package:flutter_test/flutter_test.dart';

/// On iOS the system can stop a song without asking (issue #211). Flutify has
/// to notice, or its button pauses what is already silent and it takes two
/// taps to play on.
void main() {
  late EmePlayer player;
  late EmeAudioEngine engine;

  Future<void> page(String type, [Map<String, Object?> more = const {}]) async {
    player.handleJsEvent([
      jsonEncode({'type': type, 'gen': player.playGeneration, ...more}),
    ]);
    await pumpEventQueue();
  }

  setUp(() async {
    EmePlayer.interruptionGrace = const Duration(milliseconds: 20);
    player = EmePlayer();
    engine = EmeAudioEngine(
      player: player,
      licensePoster: (_) async => Uint8List(0),
      certFetcher: () async => Uint8List(0),
    );
    await player.stop(); // A generation, without opening a WebView
    await engine.play();
    await page('playing');
    expect(engine.isPlaying, isTrue);
  });
  tearDown(() {
    engine.dispose();
    EmePlayer.interruptionGrace = const Duration(milliseconds: 800);
  });

  Future<void> grace() =>
      Future<void>.delayed(const Duration(milliseconds: 60));

  test('系统停下播放后显示已暂停，系统自己接着放时恢复', () async {
    await page('interrupted', {'why': 'paused', 'position': 12.5});
    expect(engine.isPlaying, isTrue, reason: '先给系统一点时间');
    await grace();
    expect(engine.isPlaying, isFalse);
    await page('playing');
    expect(engine.isPlaying, isTrue);
  });

  test('很快就接着放的，不闪一下暂停', () async {
    final states = <bool>[];
    final sub = engine.playerStateStream.listen((s) => states.add(s.playing));
    await page('interrupted', {'why': 'paused'});
    await page('playing');
    await grace();
    await sub.cancel();
    expect(states, isNot(contains(false)));
  });

  test('允许接着放时不显示暂停；又被拒绝才显示', () async {
    var asked = 0;
    player.mayPlayOn = () async {
      asked++;
      return true;
    };
    await page('interrupted', {'why': 'paused'});
    await grace();
    expect(asked, 1);
    expect(engine.isPlaying, isTrue);
    await page('interrupted', {'why': 'play-ignored'});
    expect(engine.isPlaying, isFalse);
    expect(asked, 1);
  });

  test('接着放之后马上又被停下，就不再试', () async {
    var asked = 0;
    player.mayPlayOn = () async {
      asked++;
      return true;
    };
    await page('interrupted', {'why': 'paused'});
    await grace();
    await page('playing');
    await page('interrupted', {'why': 'paused'});
    await grace();
    expect(asked, 1);
    expect(engine.isPlaying, isFalse);
  });

  test('问不到系统时按暂停处理', () async {
    player.mayPlayOn = () async => throw StateError('no channel');
    await page('interrupted', {'why': 'paused'});
    await grace();
    expect(engine.isPlaying, isFalse);
  });

  test('自己按了暂停或换了歌，就不再接着放', () async {
    var asked = 0;
    player.mayPlayOn = () async {
      asked++;
      return true;
    };
    await page('interrupted', {'why': 'paused'});
    await engine.pause();
    await grace();
    expect(asked, 0);
    await page('interrupted', {'why': 'paused'});
    await grace();
    expect(asked, 0);
    expect(engine.isPlaying, isFalse);
  });

  test('iPhone 在 Connect 里用自己的名字或型号', () {
    expect(
      iosDeviceName(name: 'iPhone', modelName: 'iPhone 17e'),
      'iPhone 17e',
    );
    expect(
      iosDeviceName(name: '小明的 iPhone', modelName: 'iPhone 13'),
      '小明的 iPhone',
    );
    expect(iosDeviceName(name: 'iPad', modelName: 'Unknown device'), 'iPad');
  });

  // The song plays in WebKit's process. A player of the app's own, even a muted
  // one for a moving cover, has an audio session that can stop it.
  test('iOS 原生代码不为动态画面另开播放器', () {
    final sources = Directory('ios/Runner')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.swift'));
    expect(sources, isNotEmpty);
    for (final file in sources) {
      expect(
        RegExp(r'AV(Queue)?Player\(').hasMatch(file.readAsStringSync()),
        isFalse,
        reason: file.path,
      );
    }
  });
}

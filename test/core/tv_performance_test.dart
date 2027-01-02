import 'package:flutify_app/core/platform/tv_mode.dart';
import 'package:flutify_app/core/platform/tv_performance.dart';
import 'package:flutify_app/models/appearance.dart';
import 'package:flutify_app/providers/appearance_provider.dart';
import 'package:flutify_app/services/storage/preferences_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  group('what is in the TV', () {
    test('weak ones', () {
      for (final hardware in const [
        TvHardware(memoryMb: 974, cores: 4, is64Bit: false),
        TvHardware(memoryMb: 1410, cores: 4),
        TvHardware(memoryMb: 1900, cores: 4, is64Bit: false),
        TvHardware(memoryMb: 3800, cores: 2),
        TvHardware(memoryMb: 1900, cores: 4, lowRam: true),
      ]) {
        expect(hardware.isWeak, isTrue, reason: '${hardware.memoryMb}');
      }
    });

    test('strong ones, and ones that say nothing', () {
      for (final hardware in const [
        TvHardware(memoryMb: 2900, cores: 4, is64Bit: false),
        TvHardware(memoryMb: 1950, cores: 4),
        TvHardware(memoryMb: 3900, cores: 8),
        TvHardware(),
      ]) {
        expect(hardware.isWeak, isFalse, reason: '${hardware.memoryMb}');
      }
    });
  });

  group('how long frames take', () {
    bool judge(int slowOnes) {
      const fast = Duration(milliseconds: 9);
      const slow = Duration(milliseconds: 50);
      final judge = FrameJudge();
      // Starting is slow everywhere and doesn't count
      for (var i = 0; i < 90; i++) {
        expect(judge.add(slow, slow), isFalse);
      }
      for (var i = 0; i < 399; i++) {
        expect(judge.add(fast, i < slowOnes ? slow : fast), isFalse);
      }
      expect(judge.add(fast, fast), isTrue);
      return judge.tooSlow;
    }

    test('a few slow ones are normal', () => expect(judge(60), isFalse));
    test('a third is too many', () => expect(judge(140), isTrue));
  });

  group('the mode', () {
    const channel = MethodChannel('flutify/tv');
    late Map<String, Object> hardware;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      TvPerformance.debugReset();
      hardware = {'memoryMb': 1900, 'cores': 4, 'is64Bit': false};
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        (call) async => call.method == 'hardware' ? hardware : null,
      );
    });
    tearDown(() {
      TvMode.debugSet(active: false);
      TvPerformance.debugReset();
      binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    });

    Future<AppearanceProvider> start() async {
      final provider = AppearanceProvider(
        PreferencesStore(await SharedPreferences.getInstance()),
      );
      addTearDown(provider.dispose);
      await pumpEventQueue();
      return provider;
    }

    test('is never on elsewhere, whatever was chosen for a TV', () async {
      final provider = await start();
      provider.update(
        provider.settings.copyWith(tvLowPerformance: TvLowPerformance.on),
      );
      expect(provider.lowPerformance, isFalse);
      expect(TvPerformance.isLow, isFalse);
    });

    test('follows the device by itself, and the viewer above that', () async {
      TvMode.debugSet(active: true);
      final provider = await start();
      expect(provider.lowPerformance, isTrue);
      expect(TvPerformance.isLow, isTrue);

      provider.update(
        provider.settings.copyWith(tvLowPerformance: TvLowPerformance.off),
      );
      expect(provider.lowPerformance, isFalse);
      expect(TvPerformance.isLow, isFalse);
    });

    test('stays off on a strong one', () async {
      hardware = {'memoryMb': 3900, 'cores': 4, 'is64Bit': true};
      TvMode.debugSet(active: true);
      expect((await start()).lowPerformance, isFalse);
    });

    test('remembers that this TV was too slow', () async {
      SharedPreferences.setMockInitialValues({'tv_too_slow': true});
      hardware = {'memoryMb': 3900, 'cores': 4, 'is64Bit': true};
      TvMode.debugSet(active: true);
      expect((await start()).lowPerformance, isTrue);
    });
  });
}

import 'package:flutify_app/app/wiring/equalizer_wiring.dart';
import 'package:flutify_app/l10n/app_localizations.dart';
import 'package:flutify_app/models/equalizer.dart';
import 'package:flutify_app/providers/preferences_provider.dart';
import 'package:flutify_app/services/audio/equalizer_engine.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/ui/screens/settings/sections/equalizer_section.dart';
import 'package:flutify_app/ui/widgets/app_switch.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_audio_player_service.dart';

void main() {
  late PreferencesProvider preferences;

  Future<void> pump(WidgetTester tester, {double textScale = 1}) async {
    SharedPreferences.setMockInitialValues({});
    final storage = await StorageService.init();
    preferences = PreferencesProvider(storage.preferences);
    addTearDown(preferences.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: preferences,
        child: MaterialApp(
          theme: ThemeData(useMaterial3: true),
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: const Scaffold(
            body: SingleChildScrollView(child: EqualizerSection()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    '默认关；打开后选预设、拖频段，播放器马上收到',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pump(tester, textScale: 1.6);
      final engine = FakeAudioPlayerService();
      bindEqualizer(preferences: preferences, engine: engine);
      expect(engine.equalizers, isEmpty, reason: '关着时什么都不下发');
      expect(find.byType(Slider), findsNothing);

      await tester.tap(find.byType(AppSwitch));
      await tester.pumpAndSettle();
      expect(find.byType(Slider), findsNWidgets(10));
      expect(engine.equalizers, isEmpty, reason: '平直等于没开');

      preferences.update(
        preferences.prefs.copyWith(
          equalizer: preferences.prefs.equalizer.copyWith(
            preset: EqualizerPreset.rock,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(engine.equalizers.single!.gains, EqualizerPreset.rock.gains);

      // Upwards is louder, and the page under it stays where it is
      await tester.drag(find.byType(Slider).at(4), const Offset(0, -60));
      await tester.pumpAndSettle();
      final moved = preferences.prefs.equalizer;
      expect(moved.preset, EqualizerPreset.custom);
      expect(moved.gains[4], greaterThan(3));
      expect(moved.gains[0], EqualizerPreset.rock.gains![0]);
      expect(engine.equalizers.last!.gains, moved.gains);

      await tester.tap(find.byType(AppSwitch));
      await tester.pumpAndSettle();
      expect(engine.equalizers.last, isNull);
      expect(tester.takeException(), isNull);
    },
    variant: const TargetPlatformVariant({TargetPlatform.android}),
  );

  testWidgets(
    'iPhone 和 Mac 上没有这一组',
    (tester) async {
      expect(EqualizerEngine.supported, isFalse);
      await pump(tester);
      expect(find.byType(AppSwitch), findsNothing);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.iOS,
      TargetPlatform.macOS,
    }),
  );
}

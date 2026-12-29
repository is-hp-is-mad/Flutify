import 'package:flutify_app/l10n/l10n.dart';
import 'package:flutify_app/providers/appearance_provider.dart';
import 'package:flutify_app/providers/preferences_provider.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/services/taskbar_lyrics/taskbar_lyrics_channel.dart';
import 'package:flutify_app/services/taskbar_lyrics/taskbar_lyrics_controls.dart';
import 'package:flutify_app/ui/screens/settings/sections/taskbar_lyrics_section.dart';
import 'package:flutify_app/ui/screens/settings/widgets/settings_slider_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('左右位置：拖动后保存，重新打开还在', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final storage = await StorageService.init();
    final prefs = PreferencesProvider(storage.preferences);
    prefs.update(prefs.prefs.copyWith(taskbarLyrics: true));
    final appearance = AppearanceProvider(storage.preferences);
    final controls = TaskbarLyricsControls(MethodChannelTaskbarLyrics());
    addTearDown(controls.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: prefs),
          ChangeNotifierProvider.value(value: appearance),
          Provider<TaskbarLyricsControls?>.value(value: controls),
        ],
        child: MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: appearance.theme(Brightness.light),
          home: const Scaffold(
            body: SingleChildScrollView(child: TaskbarLyricsSection()),
          ),
        ),
      ),
    );

    final tile = find.widgetWithText(SettingsSliderTile, '左右位置');
    await tester.ensureVisible(tile);
    expect(find.descendant(of: tile, matching: find.text('0%')), findsOne);

    final slider = find.descendant(of: tile, matching: find.byType(Slider));
    await tester.drag(slider, const Offset(-60, 0));
    await tester.pump();
    final offset = prefs.prefs.taskbarLyricsOffset;
    expect(offset, lessThan(0));
    expect(
      find.descendant(of: tile, matching: find.text('$offset%')),
      findsOne,
    );
    expect(
      PreferencesProvider(storage.preferences).prefs.taskbarLyricsOffset,
      offset,
    );

    // The preview's lyrics keep changing lines on a timer
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

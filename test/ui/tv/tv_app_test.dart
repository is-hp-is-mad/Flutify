import 'package:flutify_app/providers/appearance_provider.dart';
import 'package:flutify_app/ui/tv/pages/tv_lyrics_page.dart';
import 'package:flutify_app/ui/tv/pages/tv_player_page.dart';
import 'package:flutify_app/ui/tv/pages/tv_playlist_page.dart';
import 'package:flutify_app/ui/tv/pages/tv_queue_page.dart';
import 'package:flutify_app/ui/tv/pages/tv_search_page.dart';
import 'package:flutify_app/ui/tv/pages/tv_settings_page.dart';
import 'package:flutify_app/ui/tv/pages/tv_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'support/tv_app.dart';

void main() {
  testWidgets('home, a playlist, the player, lyrics and the queue', (
    tester,
  ) async {
    final app = await TvApp.start(tester);
    expect(find.byType(TvShell), findsOneWidget);

    await app.key(TvApp.right);
    await app.open();
    expect(find.byType(TvPlaylistPage), findsOneWidget);
    await app.back();
    expect(find.byType(TvPlaylistPage), findsNothing);
    // The frame is still on what was opened
    await app.open();
    expect(find.byType(TvPlaylistPage), findsOneWidget);

    await app.key(TvApp.right);
    await app.key(TvApp.down);
    await app.open();
    expect(find.byType(TvPlayerPage), findsOneWidget);
    await app.key(TvApp.right, 3);
    await app.open();
    expect(find.byType(TvLyricsPage), findsOneWidget);
    await app.back();
    await app.key(TvApp.right);
    await app.open();
    expect(find.byType(TvQueuePage), findsOneWidget);
    await app.back();
    await app.back();
    expect(find.byType(TvPlayerPage), findsNothing);
    expect(find.byType(TvPlaylistPage), findsOneWidget);
    await app.back();
    expect(find.byType(TvPlaylistPage), findsNothing);
    await app.close();
  });

  testWidgets('searches, and comes back to the main pages', (tester) async {
    final app = await TvApp.start(tester);
    await app.key(TvApp.left);
    await app.key(TvApp.down);
    await app.open();
    expect(find.byType(TvSearchPage), findsOneWidget);
    await app.open();
    await tester.enterText(find.byType(TextField).first, 'love');
    await app.settle(20);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await app.settle(30);
    expect(find.text('晴天'), findsWidgets);
    await app.close();
  });

  testWidgets('low performance mode in the settings', (tester) async {
    final app = await TvApp.start(tester);
    await app.key(TvApp.left);
    await app.key(TvApp.down, 3);
    await app.open();
    expect(find.byType(TvSettingsPage), findsOneWidget);
    await app.key(TvApp.down, 2);
    await app.open();
    expect(find.byType(TvSettingsCategoryPage), findsOneWidget);
    expect(find.text('省电模式'), findsNothing);

    await app.key(TvApp.down, 20);
    await app.key(TvApp.up, 2);
    await app.open();
    final appearance = tester
        .element(find.byType(TvSettingsCategoryPage))
        .read<AppearanceProvider>();
    expect(appearance.lowPerformance, isFalse);
    expect(find.text('打开'), findsOneWidget);
    await app.key(TvApp.down);
    await app.open();
    expect(appearance.lowPerformance, isTrue);
    expect(find.text('自动（现在关着）'), findsNothing);
    await app.back();
    await app.back();
    expect(find.byType(TvSettingsPage), findsNothing);
    expect(find.byType(TvShell), findsOneWidget);
    await app.close();
  });
}

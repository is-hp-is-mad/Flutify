import 'package:flutify_app/ui/screens/player/full_player_sheet.dart';
import 'package:flutify_app/ui/screens/player/lyrics/player_lyrics_preview.dart';
import 'package:flutify_app/ui/screens/player/player_expansion.dart';
import 'package:flutter_test/flutter_test.dart';

/// The lyrics preview under the artwork of the open player screen. The Android
/// player (the default platform in tests) has no lyrics button: tapping the
/// preview opens the lyrics, tapping the small artwork closes them.
final Finder lyricsPreview = find.descendant(
  of: find.byType(FullPlayerSheet),
  matching: find.byType(PlayerLyricsPreview),
);

Future<void> openPlayerLyrics(WidgetTester tester) => tester.tap(lyricsPreview);

/// Leaves the lyrics or the queue for the artwork view.
Future<void> closePlayerLyrics(WidgetTester tester) => tester.tapAt(
  tester.getCenter(
    find.descendant(
      of: find.byType(FullPlayerSheet),
      matching: find.byType(PlayerArtworkHero),
    ),
  ),
);

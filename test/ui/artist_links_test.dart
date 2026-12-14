import 'package:flutify_app/models/artist.dart';
import 'package:flutify_app/ui/widgets/artist_links.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// #113: for tracks with several artists, tapping an artist on the player
/// screen opens that artist, not always the first one.
void main() {
  const jay = SpotifyArtist(id: 'jay', name: 'Jay Chou');
  const lara = SpotifyArtist(id: 'lara', name: 'Lara Liang');
  const local = SpotifyArtist(id: '', name: 'Local Artist');

  Future<List<String>> pump(
    WidgetTester tester,
    List<SpotifyArtist> artists, {
    bool enabled = true,
  }) async {
    final opened = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: ArtistLinks(
              artists: artists,
              enabled: enabled,
              hoverUnderline: true,
              onOpen: (_, artist) => opened.add(artist.id),
            ),
          ),
        ),
      ),
    );
    return opened;
  }

  testWidgets('each artist name opens its own artist', (tester) async {
    final opened = await pump(tester, const [jay, lara]);

    expect(find.text('Jay Chou, Lara Liang'), findsOneWidget);

    await tester.tapOnText(find.textRange.ofSubstring('Lara Liang'));
    await tester.pump();
    expect(opened, ['lara']);

    await tester.tapOnText(find.textRange.ofSubstring('Jay Chou'));
    await tester.pump();
    expect(opened, ['lara', 'jay']);
  });

  testWidgets('disabled links and artists without an id do nothing', (
    tester,
  ) async {
    var opened = await pump(tester, const [jay, lara], enabled: false);
    await tester.tapOnText(find.textRange.ofSubstring('Lara Liang'));
    await tester.pump();
    expect(opened, isEmpty);

    opened = await pump(tester, const [local, lara]);
    await tester.tapOnText(find.textRange.ofSubstring('Local Artist'));
    await tester.pump();
    expect(opened, isEmpty);
    await tester.tapOnText(find.textRange.ofSubstring('Lara Liang'));
    await tester.pump();
    expect(opened, ['lara']);
  });

  testWidgets('switching tracks rebinds the links', (tester) async {
    final opened = <String>[];
    Widget build(List<SpotifyArtist> artists) => MaterialApp(
      home: Scaffold(
        body: ArtistLinks(
          artists: artists,
          onOpen: (_, artist) => opened.add(artist.id),
        ),
      ),
    );
    await tester.pumpWidget(build(const [jay]));
    await tester.pumpWidget(build(const [lara, jay]));
    await tester.tapOnText(find.textRange.ofSubstring('Lara Liang'));
    await tester.pump();
    expect(opened, ['lara']);
  });
}

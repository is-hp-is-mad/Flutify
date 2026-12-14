import 'package:flutify_app/l10n/app_localizations.dart';
import 'package:flutify_app/models/home_feed.dart';
import 'package:flutify_app/theme/flutify_tokens.dart';
import 'package:flutify_app/ui/screens/home/widgets/home_chip_bar.dart';
import 'package:flutify_app/ui/widgets/filter_pill.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_glass/hyper_ui.dart' show HyTextTabs;

void main() {
  testWidgets(
    'HomeChipBar in hyperMaterial mode uses HyTextTabs and expands subChips with seamless reset',
    (tester) async {
      final chips = [
        const HomeChip(
          id: 'music',
          label: 'Music',
          subChips: [HomeChip(id: 'sub-following', label: 'Following')],
        ),
        const HomeChip(id: 'podcasts', label: 'Podcasts', subChips: []),
      ];

      String selected = '';

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: ThemeData(
            useMaterial3: true,
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xff277af7),
            ),
            extensions: const [
              FlutifyTokens(
                accent: Color(0xff277af7),
                onAccent: Colors.white,
                glassSigma: 20,
                glassTint: 0.1,
                glassOpacity: 0.5,
                cornerScale: 1.0,
                squareCorners: false,
                hyperMaterial: true,
              ),
            ],
          ),
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                StatefulBuilder(
                  builder: (context, setState) => HomeChipBar(
                    chips: chips,
                    selected: selected,
                    pinned: false,
                    onSelected: (id) => setState(() => selected = id),
                  ),
                ),
                const SliverToBoxAdapter(
                  child: SizedBox(height: 1000, child: Text('Content Section')),
                ),
              ],
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Initially uses the proper HyTextTabs, and the main categories drop the
      // capsule look (no FilterPill)
      expect(find.byType(HyTextTabs), findsOneWidget);
      expect(find.byType(FilterPill), findsNothing);
      // English intercept: Music -> `音乐`, Podcasts -> `播客`
      expect(find.text('全部'), findsOneWidget);
      expect(find.text('音乐'), findsOneWidget);
      expect(find.text('播客'), findsOneWidget);

      // Tap the main category `音乐`
      await tester.tap(find.text('音乐'));
      await tester.pumpAndSettle();
      expect(selected, 'music');

      // Secondary categories (subChips) expand into lightweight secondary
      // options; English intercept: Following -> `已关注`
      expect(find.byType(FilterPill), findsOneWidget);
      expect(find.text('关注中'), findsOneWidget);
      // The Spotify-style standalone _ClearPill close button is gone completely
      expect(find.byIcon(Icons.close_rounded), findsNothing);

      // Tap the secondary option `已关注`
      await tester.tap(find.text('关注中'));
      await tester.pumpAndSettle();
      expect(selected, 'sub-following');

      // Tapping the selected secondary option again resets seamlessly to the
      // top-level category `音乐`
      await tester.tap(find.text('关注中'));
      await tester.pumpAndSettle();
      expect(selected, 'music');

      // Tapping the currently selected main category `音乐` resets seamlessly to
      // all ('')
      await tester.tap(find.text('音乐'));
      await tester.pumpAndSettle();
      expect(selected, '');
      expect(find.byType(FilterPill), findsNothing);

      // Scroll the list down 200dp; with pinned=false it scrolls up out of the
      // top of the viewport with the list
      await tester.drag(find.text('Content Section'), const Offset(0, -200));
      await tester.pumpAndSettle();
      expect(find.text('音乐'), findsNothing);

      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('HomeChipBar in non-hyper mode retains FilterPill behavior', (
    tester,
  ) async {
    final chips = [
      const HomeChip(id: 'music', label: 'Music', subChips: []),
      const HomeChip(id: 'podcasts', label: 'Podcasts', subChips: []),
    ];

    String selected = '';

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff277af7)),
        ),
        home: Scaffold(
          body: CustomScrollView(
            slivers: [
              StatefulBuilder(
                builder: (context, setState) => HomeChipBar(
                  chips: chips,
                  selected: selected,
                  pinned: false,
                  onSelected: (id) => setState(() => selected = id),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    // Outside hyperMaterial mode the FilterPill capsules are kept
    expect(find.byType(FilterPill), findsNWidgets(3));
    expect(find.text('全部'), findsOneWidget);
    expect(find.text('音乐'), findsOneWidget);
    expect(find.text('播客'), findsOneWidget);
  });

  testWidgets(
    'HomeChipBar pinned: true with subChips lays out without overflow',
    (tester) async {
      final chips = [
        const HomeChip(
          id: 'music',
          label: 'Music',
          subChips: [HomeChip(id: 'sub-following', label: 'Following')],
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: ThemeData(
            useMaterial3: true,
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xff277af7),
            ),
            extensions: const [
              FlutifyTokens(
                accent: Color(0xff277af7),
                onAccent: Colors.white,
                glassSigma: 20,
                glassTint: 0.1,
                glassOpacity: 0.5,
                cornerScale: 1.0,
                squareCorners: false,
                hyperMaterial: true,
              ),
            ],
          ),
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                HomeChipBar(
                  chips: chips,
                  selected: 'music',
                  pinned: true,
                  onSelected: (_) {},
                ),
              ],
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(find.text('关注中'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

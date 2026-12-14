import 'package:flutify_app/core/utils/artwork_palette.dart';
import 'package:flutify_app/l10n/app_localizations.dart';
import 'package:flutify_app/theme/md3e_theme.dart';
import 'package:flutify_app/ui/screens/detail/widgets/collection_hero.dart';
import 'package:flutify_app/ui/widgets/track_table/track_sort.dart';
import 'package:flutify_app/ui/widgets/track_table/track_table_columns.dart';
import 'package:flutify_app/ui/widgets/track_table/track_table_header.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() => ArtworkPalette.enabled = false);

  testWidgets(
    'TrackTableHeader scrolls smoothly and pins at exactly 64dp under collapsed hero',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      const columns = TrackTableColumns(
        compact: false,
        artist: true,
        album: true,
        addedAt: true,
      );

      TrackSort sort = const TrackSort(TrackSortKey.title);

      await tester.pumpWidget(
        MaterialApp(
          theme: MD3ETheme.dark,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          locale: const Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: CollectionTintScope(
              imageUrl: '',
              fallback: const Color(0xFF3A3A48),
              child: StatefulBuilder(
                builder: (context, setState) {
                  return CustomScrollView(
                    slivers: [
                      const CollectionHero(
                        typeLabel: '歌单',
                        title: '测试歌单',
                        imageUrl: '',
                        collapsedAction: Icon(
                          Icons.play_circle_fill_rounded,
                          key: Key('bar-play'),
                        ),
                      ),
                      const SliverToBoxAdapter(
                        child: SizedBox(key: Key('action-row'), height: 60),
                      ),
                      TrackTableHeader(
                        columns: columns,
                        sort: sort,
                        onSort: (key) => setState(() => sort = sort.tap(key)),
                      ),
                      SliverList.builder(
                        itemCount: 50,
                        itemBuilder: (_, i) => SizedBox(
                          key: Key('track-$i'),
                          height: 56,
                          child: Text('Track $i'),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      );

      // Expanded: only one table header on screen
      expect(find.byType(TrackTableHeaderContent), findsOneWidget);
      final initialPos = tester.getTopLeft(
        find.byType(TrackTableHeaderContent),
      );
      // Starts below the large header image + action row (more than 300dp)
      expect(initialPos.dy, greaterThan(300));

      // Scroll up 600dp: the header image collapses into a 64dp top bar, and the
      // table header slides up and pins at 64dp
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
      await tester.pumpAndSettle();

      // Still only this one table header
      expect(find.byType(TrackTableHeaderContent), findsOneWidget);
      // The table header pins at exactly 64dp (right below the title bar)
      final pinnedPos = tester.getTopLeft(find.byType(TrackTableHeaderContent));
      expect(pinnedPos.dy, closeTo(64.0, 0.5));

      // Tap a sortable column to check that the sort callback fires
      await tester.tap(find.text('标题'));
      await tester.pumpAndSettle();
      expect(sort.descending, isTrue);
    },
  );
}

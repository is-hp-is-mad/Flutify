// Measures FilterPill's actual rendered height in two contexts: the home
// tab bar and the sidebar filter row.
import 'package:flutify_app/ui/screens/home/widgets/home_chip_bar.dart';
import 'package:flutify_app/ui/widgets/filter_pill.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('FilterPill renders the same size in chip bar and sidebar row', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              // Sidebar usage: SizedBox(48) + horizontal ListView
              SizedBox(
                height: 48,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                  children: [
                    FilterPill(label: '歌单', isSelected: false, onTap: () {}),
                  ],
                ),
              ),
              // Home usage: horizontal SingleChildScrollView + Row + height limit (same
              // as inside HomeChipBar)
              SizedBox(
                height: 56,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
                  child: Row(
                    children: [
                      SizedBox(
                        height: HomeChipBar.pillHeight,
                        child: FilterPill(
                          label: '全部',
                          isSelected: true,
                          onTap: () {},
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    final pills = tester
        .widgetList<FilterPill>(find.byType(FilterPill))
        .toList();
    expect(pills.length, 2);
    final sizes = [for (final p in pills) tester.getSize(find.byWidget(p))];
    // ignore: avoid_print
    print('sidebar pill: ${sizes[0]}, home pill: ${sizes[1]}');
    // Both match the sidebar pill height (32px)
    expect(
      sizes[0].height,
      moreOrLessEquals(HomeChipBar.pillHeight, epsilon: 0.5),
    );
    expect(
      sizes[1].height,
      moreOrLessEquals(HomeChipBar.pillHeight, epsilon: 0.5),
    );
  });
}

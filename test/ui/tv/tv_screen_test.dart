import 'package:flutify_app/ui/tv/tv_controls.dart';
import 'package:flutify_app/ui/tv/tv_lists.dart';
import 'package:flutify_app/ui/tv/tv_menu.dart';
import 'package:flutify_app/ui/tv/tv_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final log = <String>[];
  setUp(log.clear);

  const up = LogicalKeyboardKey.arrowUp;
  const down = LogicalKeyboardKey.arrowDown;
  const left = LogicalKeyboardKey.arrowLeft;
  const right = LogicalKeyboardKey.arrowRight;
  const ok = LogicalKeyboardKey.select;

  Future<void> press(
    WidgetTester tester,
    LogicalKeyboardKey key, [
    int times = 1,
  ]) async {
    for (var i = 0; i < times; i++) {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }
  }

  Future<void> pumpPage(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: TvScreen(child: child)));
    await tester.pumpAndSettle();
  }

  TvButton button(String label) =>
      TvButton(icon: Icons.add, label: label, onPressed: () => log.add(label));

  Widget list({int count = 100, int priority = 0, bool menu = true}) => TvList(
    column: 1,
    priority: priority,
    count: count,
    extent: 60,
    onOk: (i) => log.add('row $i'),
    onMenu: menu ? (i) => log.add('menu $i') : null,
    builder: (context, i, selected) =>
        Text(selected ? '>$i<' : '$i', key: ValueKey(i)),
  );

  Widget twoColumns({required int count}) => Row(
    children: [
      SizedBox(
        width: 300,
        child: TvButtons(
          axis: Axis.vertical,
          priority: 10,
          buttons: [button('play'), button('save')],
        ),
      ),
      Expanded(child: list(count: count)),
    ],
  );

  testWidgets('starts on what matters most and remembers each column', (
    tester,
  ) async {
    await pumpPage(tester, twoColumns(count: 100));
    await press(tester, ok);
    expect(log, ['play']);

    await press(tester, down);
    await press(tester, right);
    await press(tester, down, 3);
    expect(find.text('>3<'), findsOneWidget);
    await press(tester, left);
    await press(tester, ok);
    await press(tester, right);
    await press(tester, ok);
    expect(log, ['play', 'save', 'row 3']);
  });

  testWidgets('a list scrolls with the frame and keeps it at both ends', (
    tester,
  ) async {
    await pumpPage(tester, list(count: 30));
    await press(tester, up);
    expect(find.text('>0<'), findsOneWidget);
    await press(tester, down, 40);
    expect(find.text('>29<'), findsOneWidget);
    final row = tester.getRect(find.text('>29<'));
    expect(row.top, greaterThanOrEqualTo(0));
    expect(row.bottom, lessThanOrEqualTo(540));
  });

  testWidgets('what loads later does not take the frame from the viewer', (
    tester,
  ) async {
    await pumpPage(tester, twoColumns(count: 0));
    await press(tester, down);
    await tester.pumpWidget(
      MaterialApp(home: TvScreen(child: twoColumns(count: 50))),
    );
    await tester.pumpAndSettle();
    await press(tester, ok);
    expect(log, ['save']);
  });

  testWidgets('a list that gets shorter keeps the frame', (tester) async {
    await pumpPage(tester, list(count: 30));
    await press(tester, down, 20);
    await tester.pumpWidget(MaterialApp(home: TvScreen(child: list(count: 5))));
    await tester.pumpAndSettle();
    expect(find.text('>4<'), findsOneWidget);
  });

  testWidgets('OK held down opens the menu and does not also play', (
    tester,
  ) async {
    await pumpPage(tester, list());
    await press(tester, down, 2);
    await tester.sendKeyDownEvent(ok);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.sendKeyUpEvent(ok);
    await tester.pump();
    expect(log, ['menu 2']);
    await press(tester, LogicalKeyboardKey.contextMenu);
    expect(log, ['menu 2', 'menu 2']);

    log.clear();
    await tester.sendKeyDownEvent(ok);
    await tester.sendKeyRepeatEvent(ok);
    await tester.sendKeyRepeatEvent(ok);
    await tester.sendKeyUpEvent(ok);
    await tester.pump();
    expect(log, ['menu 2']);
    await press(tester, ok);
    expect(log.last, 'row 2');
  });

  testWidgets('a held arrow moves on, but not out of the list', (tester) async {
    await pumpPage(
      tester,
      Column(
        children: [
          TvTabs(column: 1, tabs: const [TvTab('a')], onPressed: (_) {}),
          Expanded(
            child: TvList(
              column: 1,
              row: 1,
              priority: 10,
              count: 20,
              extent: 60,
              onOk: (i) => log.add('row $i'),
              builder: (context, i, selected) => Text(selected ? '>$i<' : '$i'),
            ),
          ),
        ],
      ),
    );
    await press(tester, down, 3);
    await tester.sendKeyDownEvent(up);
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.sendKeyRepeatEvent(up);
      await tester.pump();
    }
    await tester.sendKeyUpEvent(up);
    await tester.pumpAndSettle();
    expect(find.text('>0<'), findsOneWidget);
    await press(tester, up);
    expect(find.text('>0<'), findsNothing);
  });

  testWidgets('shelves remember their card, a wall keeps the column', (
    tester,
  ) async {
    List<TvShelf> rows() => [
      for (var row = 0; row < 3; row++)
        TvShelf(
          id: row,
          cards: [
            for (var i = 0; i < 6; i++)
              TvCard(title: 'card $row/$i', onOpen: () => log.add('$row/$i')),
          ],
        ),
    ];
    await pumpPage(tester, TvShelves(shelves: rows()));
    await press(tester, right, 2);
    await press(tester, down);
    await press(tester, ok);
    await press(tester, up);
    await press(tester, ok);
    expect(log, ['1/0', '0/2']);

    log.clear();
    await tester.pumpWidget(const SizedBox());
    await pumpPage(tester, TvShelves(grid: true, shelves: rows()));
    await press(tester, right, 2);
    await press(tester, down, 2);
    await press(tester, ok);
    expect(log, ['2/2']);
  });

  testWidgets('a menu gives back the frame, also after Back', (tester) async {
    String? picked;
    await pumpPage(
      tester,
      Builder(
        builder: (context) => TvButtons(
          buttons: [
            button('other'),
            TvButton(
              icon: Icons.more_horiz,
              label: 'menu',
              onPressed: () async => picked = await showTvMenu<String>(
                context,
                title: 'Song',
                items: const [
                  TvMenuItem('a', 'First'),
                  TvMenuItem('b', 'Second', selected: true),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    await press(tester, right);
    await press(tester, ok);
    // The press that opened the menu doesn't choose from it
    expect(find.text('Second'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Second'), findsNothing);
    expect(picked, isNull);
    await press(tester, ok);
    await press(tester, ok);
    expect(picked, 'b');
    await press(tester, left);
    await press(tester, ok);
    expect(log, ['other']);
  });

  testWidgets('asks before deleting, starting on the harmless answer', (
    tester,
  ) async {
    bool? answer;
    await pumpPage(
      tester,
      Builder(
        builder: (context) => TvButtons(
          buttons: [
            TvButton(
              icon: Icons.delete,
              label: 'delete',
              onPressed: () async => answer = await showTvConfirm(
                context,
                title: 'Delete?',
                message: 'Gone for good',
                confirmLabel: 'Yes',
                cancelLabel: 'No',
                destructive: true,
              ),
            ),
          ],
        ),
      ),
    );
    await press(tester, ok);
    await press(tester, ok);
    expect(answer, isFalse);
    await press(tester, ok);
    await press(tester, up);
    await press(tester, ok);
    expect(answer, isTrue);
  });
}

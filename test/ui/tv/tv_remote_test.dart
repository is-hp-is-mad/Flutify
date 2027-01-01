import 'package:flutify_app/core/platform/tv_mode.dart';
import 'package:flutify_app/ui/tv/tv_markers.dart';
import 'package:flutify_app/ui/tv/tv_remote.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _Keys implements TvPlaybackKeys {
  final List<String> log = [];

  @override
  void playPause() => log.add('playPause');
  @override
  void play() => log.add('play');
  @override
  void pause() => log.add('pause');
  @override
  void next() => log.add('next');
  @override
  void previous() => log.add('previous');
  @override
  void seekBy(Duration offset) => log.add('seek ${offset.inSeconds}');
}

void main() {
  final log = <String>[];
  late _Keys keys;

  setUp(() {
    log.clear();
    keys = _Keys();
    TvMode.debugSet(active: true);
  });
  tearDown(() => TvMode.debugSet(active: false));

  TvRemoteState remote(WidgetTester tester) => tester.state(
    find.byWidgetPredicate((w) => w is TvRemote, skipOffstage: false),
  );

  Future<void> settle(WidgetTester tester) async {
    // The frame looks for a new place a moment after a page has changed
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> press(
    WidgetTester tester,
    LogicalKeyboardKey key, [
    int times = 1,
  ]) async {
    for (var i = 0; i < times; i++) {
      await tester.sendKeyEvent(key);
      await settle(tester);
    }
  }

  Future<void> pumpApp(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: home,
        builder: (context, child) =>
            TvRemote(playback: (_) => keys, child: child!),
      ),
    );
    await settle(tester);
  }

  /// The frame is on the widget showing [text] or around it.
  void expectOn(WidgetTester tester, String text) {
    final frame = remote(tester).frame;
    expect(frame, isNotNull, reason: 'no frame, expected it on "$text"');
    final rect = tester.getRect(find.text(text));
    expect(
      frame!.inflate(1).contains(rect.center) &&
          frame.height < rect.height + 130,
      isTrue,
      reason: '"$text" is at $rect, the frame at $frame',
    );
  }

  Widget card(String name, {VoidCallback? onTap}) => SizedBox(
    width: 160,
    height: 120,
    child: InkWell(
      onTap: onTap ?? () => log.add(name),
      onLongPress: () => log.add('hold $name'),
      child: Center(child: Text(name)),
    ),
  );

  Widget track(int i) => InkWell(
    onTap: () => log.add('track $i'),
    child: SizedBox(
      height: 56,
      child: Row(
        children: [
          Expanded(child: Text('track $i')),
          IconButton(
            icon: const Icon(Icons.favorite),
            onPressed: () => log.add('like $i'),
          ),
          IconButton(
            icon: const Icon(Icons.more_horiz),
            onPressed: () => log.add('more $i'),
          ),
        ],
      ),
    ),
  );

  Widget shell({void Function(BuildContext)? onOpen}) => Scaffold(
    body: Column(
      children: [
        TvChrome(
          child: Row(
            children: [
              SizedBox(
                width: 160,
                child: TextButton(
                  onPressed: () => log.add('home'),
                  child: const Text('Home'),
                ),
              ),
              Builder(
                builder: (context) => TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (context) => AlertDialog(
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('Cancel'),
                        ),
                        TextButton(
                          onPressed: () => log.add('sure'),
                          child: const Text('Sure'),
                        ),
                      ],
                    ),
                  ),
                  child: const Text('Ask'),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: Navigator(
            onGenerateRoute: (_) => MaterialPageRoute<void>(
              builder: (context) => Material(
                child: ListView(
                  children: [
                    for (final row in ['a', 'b', 'c'])
                      SizedBox(
                        height: 140,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          children: [
                            for (var i = 0; i < 12; i++)
                              card(
                                '$row$i',
                                onTap: onOpen == null
                                    ? null
                                    : () => onOpen(context),
                              ),
                          ],
                        ),
                      ),
                    for (var i = 0; i < 40; i++) track(i),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );

  testWidgets('starts on the content, not on the bar above it', (tester) async {
    await pumpApp(tester, shell());
    expectOn(tester, 'a0');
  });

  testWidgets('moves between and along rows, scrolling with it', (
    tester,
  ) async {
    await pumpApp(tester, shell());
    await press(tester, LogicalKeyboardKey.arrowRight, 8);
    expectOn(tester, 'a8');
    await press(tester, LogicalKeyboardKey.arrowDown, 2);
    final c = ['c3', 'c4', 'c5', 'c6'];
    expect(
      c.any((name) {
        final f = find.text(name);
        return f.evaluate().isNotEmpty &&
            remote(tester).frame!.contains(tester.getCenter(f));
      }),
      isTrue,
    );
    await press(tester, LogicalKeyboardKey.arrowDown, 12);
    expectOn(tester, 'track 11');
    await press(tester, LogicalKeyboardKey.select);
    expect(log, ['track 11']);
  });

  testWidgets('left and right lead to the player bar', (tester) async {
    await pumpApp(
      tester,
      Scaffold(
        bottomNavigationBar: TvChrome(
          player: true,
          child: Row(
            children: [
              TextButton(onPressed: () {}, child: const Text('Cover')),
              TextButton(onPressed: () {}, child: const Text('Play')),
            ],
          ),
        ),
        body: ListView(
          children: [
            for (var i = 0; i < 50; i++)
              ListTile(title: Text('track $i'), onTap: () {}),
          ],
        ),
      ),
    );
    await press(tester, LogicalKeyboardKey.arrowDown, 3);
    await press(tester, LogicalKeyboardKey.arrowRight);
    expectOn(tester, 'Cover');
    await press(tester, LogicalKeyboardKey.arrowRight, 2);
    expectOn(tester, 'Play');
  });

  testWidgets('goes up to the bar and back down', (tester) async {
    await pumpApp(tester, shell());
    await press(tester, LogicalKeyboardKey.arrowUp);
    expectOn(tester, 'Home');
    await press(tester, LogicalKeyboardKey.select);
    expect(log, ['home']);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expectOn(tester, 'a0');
  });

  testWidgets('reaches the buttons on a row, and the row again', (
    tester,
  ) async {
    await pumpApp(
      tester,
      Scaffold(
        body: ListView(children: [for (var i = 0; i < 9; i++) track(i)]),
      ),
    );
    await press(tester, LogicalKeyboardKey.arrowDown);
    expectOn(tester, 'track 1');
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.select);
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.select);
    expect(log, ['like 1', 'more 1']);
    await press(tester, LogicalKeyboardKey.arrowLeft, 2);
    await press(tester, LogicalKeyboardKey.select);
    expect(log.last, 'track 1');
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.select);
    expect(log.last, 'track 2');
  });

  testWidgets('a card full of buttons is not a button itself', (tester) async {
    await pumpApp(
      tester,
      Scaffold(
        body: Center(
          child: GestureDetector(
            onTap: () => log.add('card'),
            child: SizedBox(
              width: 700,
              height: 200,
              child: Row(
                children: [
                  for (var i = 0; i < 8; i++)
                    TextButton(
                      onPressed: () => log.add('button $i'),
                      child: Text('b$i'),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await press(tester, LogicalKeyboardKey.arrowRight);
    expectOn(tester, 'b1');
    await press(tester, LogicalKeyboardKey.select);
    expect(log, ['button 1']);
  });

  testWidgets('holding OK is a long press and not a tap', (tester) async {
    await pumpApp(tester, shell());
    await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 700));
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.select);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
    await settle(tester);
    expect(log, ['hold a0']);
  });

  testWidgets('a new page gets the frame, closing it gives it back', (
    tester,
  ) async {
    await pumpApp(
      tester,
      shell(
        onOpen: (context) => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => Scaffold(
              appBar: AppBar(title: const Text('Album')),
              body: ListView(children: [for (var i = 0; i < 5; i++) track(i)]),
            ),
          ),
        ),
      ),
    );
    await press(tester, LogicalKeyboardKey.arrowRight, 2);
    await press(tester, LogicalKeyboardKey.select);
    expect(find.text('Album'), findsOneWidget);
    expectOn(tester, 'track 0');
    await press(tester, LogicalKeyboardKey.arrowDown, 2);
    await press(tester, LogicalKeyboardKey.arrowUp, 3);
    await press(tester, LogicalKeyboardKey.select);
    expect(find.text('Album'), findsNothing);
    expectOn(tester, 'a2');
  });

  testWidgets('a page opened from the bar gets the frame', (tester) async {
    final navigator = GlobalKey<NavigatorState>();
    Route<void> page(String name) => MaterialPageRoute(
      builder: (_) => Scaffold(
        body: Center(
          child: TextButton(onPressed: () {}, child: Text(name)),
        ),
      ),
    );
    await pumpApp(
      tester,
      Scaffold(
        body: Column(
          children: [
            TvChrome(
              child: TextButton(
                onPressed: () =>
                    navigator.currentState!.push<void>(page('Settings')),
                child: const Text('Me'),
              ),
            ),
            Expanded(
              child: Navigator(
                key: navigator,
                onGenerateRoute: (_) => page('Start'),
              ),
            ),
          ],
        ),
      ),
    );
    expectOn(tester, 'Start');
    await press(tester, LogicalKeyboardKey.arrowUp);
    await press(tester, LogicalKeyboardKey.select);
    await settle(tester);
    expectOn(tester, 'Settings');
    navigator.currentState!.pop();
    await settle(tester);
    expectOn(tester, 'Me');
  });

  testWidgets('a page that loads slowly gets the frame late', (tester) async {
    final loaded = ValueNotifier(false);
    addTearDown(loaded.dispose);
    await pumpApp(
      tester,
      Scaffold(
        body: Column(
          children: [
            TvChrome(
              child: TextButton(onPressed: () {}, child: const Text('Home')),
            ),
            ValueListenableBuilder(
              valueListenable: loaded,
              builder: (_, done, _) => done
                  ? TextButton(onPressed: () {}, child: const Text('Track'))
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
    for (var i = 0; i < 20; i++) {
      await settle(tester);
      if (remote(tester).frame != null) break;
    }
    expectOn(tester, 'Home');
    loaded.value = true;
    await settle(tester);
    expectOn(tester, 'Track');
  });

  testWidgets('a new page does not start on its back button', (tester) async {
    await pumpApp(
      tester,
      Scaffold(
        body: Column(
          children: [
            IconButton(
              onPressed: () {},
              icon: const Icon(Icons.arrow_back_rounded),
            ),
            TextButton(onPressed: () {}, child: const Text('Play all')),
          ],
        ),
      ),
    );
    expectOn(tester, 'Play all');
  });

  testWidgets('a dialog gets the frame, closing it gives it back', (
    tester,
  ) async {
    await pumpApp(tester, shell());
    await press(tester, LogicalKeyboardKey.arrowUp);
    await press(tester, LogicalKeyboardKey.arrowRight);
    expectOn(tester, 'Ask');
    await press(tester, LogicalKeyboardKey.select);
    expectOn(tester, 'Cancel');
    await press(tester, LogicalKeyboardKey.arrowUp);
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.select);
    expect(log, ['sure']);
    await press(tester, LogicalKeyboardKey.arrowLeft);
    await press(tester, LogicalKeyboardKey.select);
    expect(find.text('Cancel'), findsNothing);
    expectOn(tester, 'Ask');
  });

  testWidgets('a list that is built anew keeps the frame near', (tester) async {
    final version = ValueNotifier(0);
    addTearDown(version.dispose);
    await pumpApp(
      tester,
      Scaffold(
        body: ValueListenableBuilder(
          valueListenable: version,
          builder: (_, v, _) => ListView(
            key: ValueKey(v),
            children: [for (var i = 0; i < 9; i++) track(i)],
          ),
        ),
      ),
    );
    await press(tester, LogicalKeyboardKey.arrowDown, 4);
    version.value++;
    await settle(tester);
    expectOn(tester, 'track 4');
  });

  testWidgets('a list built anew while it scrolls stays in reach', (
    tester,
  ) async {
    late StateSetter rebuild;
    await pumpApp(
      tester,
      Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            return ListView(children: [for (var i = 0; i < 40; i++) track(i)]);
          },
        ),
      ),
    );
    await press(tester, LogicalKeyboardKey.arrowDown, 6);
    expectOn(tester, 'track 6');

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable))
        .position;
    expect(position.isScrollingNotifier.value, isTrue);
    rebuild(() {});
    await tester.pump(const Duration(milliseconds: 50));
    await settle(tester);
    expectOn(tester, 'track 7');
    await press(tester, LogicalKeyboardKey.arrowDown);
    expectOn(tester, 'track 8');
  });

  testWidgets('left and right change a slider, which seeks once', (
    tester,
  ) async {
    var value = 100.0;
    await pumpApp(
      tester,
      StatefulBuilder(
        builder: (context, setState) => Scaffold(
          body: Column(
            children: [
              Slider(
                value: value,
                max: 200,
                onChanged: (v) => setState(() => value = v),
                onChangeEnd: (v) => log.add('end $v'),
              ),
              TextButton(onPressed: () {}, child: const Text('below')),
            ],
          ),
        ),
      ),
    );
    for (var i = 0; i < 3; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await settle(tester);
    expect(value, 120);
    expect(log, ['end 120.0']);
    await press(tester, LogicalKeyboardKey.select);
    expect(value, 120);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expectOn(tester, 'below');
  });

  testWidgets('OK types in a text field, arrows leave it', (tester) async {
    await pumpApp(
      tester,
      Scaffold(
        body: Column(
          children: [
            const TextField(),
            TextButton(onPressed: () {}, child: const Text('below')),
          ],
        ),
      ),
    );
    expect(tester.testTextInput.isVisible, isFalse);
    await press(tester, LogicalKeyboardKey.select);
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.enterText(find.byType(TextField), 'abc');
    await press(tester, LogicalKeyboardKey.arrowDown);
    expectOn(tester, 'below');
    expect(tester.testTextInput.isVisible, isFalse);
  });

  testWidgets('a page with only text scrolls', (tester) async {
    await pumpApp(
      tester,
      Scaffold(
        appBar: AppBar(leading: BackButton(onPressed: () {})),
        body: ListView(
          children: [
            for (var i = 0; i < 60; i++)
              SizedBox(height: 40, child: Text('$i')),
          ],
        ),
      ),
    );
    // Waits whether something to choose still comes in below the bar
    for (var i = 0; i < 5; i++) {
      await settle(tester);
    }
    expect(remote(tester).frame, isNotNull);
    await press(tester, LogicalKeyboardKey.arrowDown, 2);
    expect(find.text('0'), findsNothing);
  });

  testWidgets('a pointer moves over a web page', (tester) async {
    await pumpApp(
      tester,
      Scaffold(
        appBar: AppBar(leading: BackButton(onPressed: () => log.add('back'))),
        body: PlatformViewLink(
          viewType: 'page',
          onCreatePlatformView: (params) {
            params.onPlatformViewCreated(params.id);
            return _Page(params.id);
          },
          surfaceFactory: (_, _) => Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (e) => log.add('click ${e.localPosition.dx > 500}'),
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
    expect(remote(tester).pointer, isNotNull);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 30));
    }
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.select);
    expect(log, ['click true']);
    await press(tester, LogicalKeyboardKey.arrowUp, 25);
    expect(remote(tester).pointer, isNull);
    await press(tester, LogicalKeyboardKey.select);
    expect(log.last, 'back');
  });

  testWidgets('playback keys work anywhere', (tester) async {
    await pumpApp(tester, shell());
    await press(tester, LogicalKeyboardKey.mediaPlayPause);
    await press(tester, LogicalKeyboardKey.mediaTrackNext);
    await press(tester, LogicalKeyboardKey.mediaFastForward);
    expect(keys.log, ['playPause', 'next', 'seek 10']);
  });

  testWidgets('a page can take the keys', (tester) async {
    await pumpApp(
      tester,
      StatefulBuilder(
        builder: (_, setState) => TvKeys(
          onKey: log.length > 1
              ? null
              : (event) {
                  if (event is! KeyDownEvent) return;
                  setState(() => log.add(event.logicalKey.keyLabel));
                },
          child: shell(),
        ),
      ),
    );
    expect(remote(tester).frame, isNull);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.select);
    expect(log, ['Arrow Down', 'Select']);
    await settle(tester);
    expect(remote(tester).frame, isNotNull);
    await press(tester, LogicalKeyboardKey.select);
    expect(log.last, 'a0');
  });

  testWidgets('a finger hides the frame, a key shows it again', (tester) async {
    await pumpApp(tester, shell());
    await tester.tap(find.text('b1'));
    await settle(tester);
    expect(remote(tester).frame, isNull);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expectOn(tester, 'a0');
  });

  testWidgets('the mouse that follows the frame shows hover buttons', (
    tester,
  ) async {
    await pumpApp(
      tester,
      Scaffold(
        body: ListView(
          children: [
            for (var i = 0; i < 3; i++)
              _HoverRow(name: 'row $i', onMore: () => log.add('more $i')),
          ],
        ),
      ),
    );
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(find.byIcon(Icons.more_horiz), findsOneWidget);
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.select);
    expect(log, ['more 1']);
  });

  testWidgets('without a TV nothing changes', (tester) async {
    TvMode.debugSet(active: false);
    await pumpApp(tester, shell());
    expect(find.byType(TvRemote), findsOneWidget);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.mediaPlayPause);
    expect(remote(tester).frame, isNull);
    expect(keys.log, isEmpty);
    expect(log, isEmpty);
  });
}

class _HoverRow extends StatefulWidget {
  final String name;
  final VoidCallback onMore;

  const _HoverRow({required this.name, required this.onMore});

  @override
  State<_HoverRow> createState() => _HoverRowState();
}

class _HoverRowState extends State<_HoverRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (_) => setState(() => _hovered = true),
    onExit: (_) => setState(() => _hovered = false),
    child: InkWell(
      onTap: () {},
      child: SizedBox(
        height: 56,
        child: Row(
          children: [
            Expanded(child: Text(widget.name)),
            if (_hovered)
              IconButton(
                icon: const Icon(Icons.more_horiz),
                onPressed: widget.onMore,
              ),
          ],
        ),
      ),
    ),
  );
}

class _Page extends PlatformViewController {
  @override
  final int viewId;

  _Page(this.viewId);

  @override
  Future<void> dispatchPointerEvent(PointerEvent event) async {}
  @override
  Future<void> clearFocus() async {}
  @override
  Future<void> dispose() async {}
}

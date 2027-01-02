import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutify_app/core/platform/tv_mode.dart';
import 'package:flutify_app/core/render/ui_scale.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The test binding with the same mixin as the app's own.
class _ScaledTestBinding extends AutomatedTestWidgetsFlutterBinding
    with UiScaleBinding {}

class _RecordingMessenger implements BinaryMessenger {
  final sent = <(String, ByteData?)>[];

  @override
  Future<ByteData?> send(String channel, ByteData? message) async {
    sent.add((channel, message));
    return null;
  }

  @override
  void setMessageHandler(String channel, MessageHandler? handler) {}

  @override
  Future<void> handlePlatformMessage(
    String channel,
    ByteData? data,
    ui.PlatformMessageResponseCallback? callback,
  ) async {}
}

void main() {
  _ScaledTestBinding();

  Future<void> window(WidgetTester tester, Size size, double density) async {
    tester.view.display.size = size;
    tester.view.display.devicePixelRatio = density;
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = density;
    addTearDown(() {
      UiScale.debugReset();
      tester.view.reset();
      tester.view.display.reset();
    });
  }

  /// What the engine sends for a touch at [physical].
  var last = Offset.zero;
  void send(WidgetTester tester, ui.PointerChange change, Offset physical) {
    final moved = change == ui.PointerChange.move
        ? physical - last
        : Offset.zero;
    last = physical;
    tester.platformDispatcher.onPointerDataPacket!(
      ui.PointerDataPacket(
        data: [
          ui.PointerData(
            viewId: tester.view.viewId,
            change: change,
            physicalX: physical.dx,
            physicalY: physical.dy,
            physicalDeltaX: moved.dx,
            physicalDeltaY: moved.dy,
          ),
        ],
      ),
    );
  }

  testWidgets('a TV has the same layout at any pixel density', (tester) async {
    TvMode.debugSet(active: true);
    addTearDown(() => TvMode.debugSet(active: false));
    late Size layout;
    for (final (width, height, density) in const [
      (1920.0, 1080.0, 2.0),
      (1920.0, 1080.0, 1.0),
      (1280.0, 720.0, 1.33),
      (3840.0, 2160.0, 4.0),
      (3840.0, 2160.0, 2.0),
    ]) {
      await window(tester, Size(width, height), density);
      await tester.pumpWidget(
        UiScaleMedia(
          child: Builder(
            builder: (context) {
              layout = MediaQuery.sizeOf(context);
              return const SizedBox();
            },
          ),
        ),
      );
      UiScale.refresh();
      await tester.pump();
      expect(layout.width, closeTo(960, 1), reason: '$width at $density');
      expect(layout.height, closeTo(540, 1), reason: '$width at $density');
    }
    // As large as its pages allow
    UiScale.preference = 2;
    await tester.pump();
    expect(layout.width, closeTo(770, 1));
  });

  group('automatic', () {
    double automatic(double w, double h, {bool touch = true}) =>
        UiScale.automaticFor(Size(w, h), touchSystem: touch);

    test('enlarges only big displays with a low density', () {
      // The head unit of issue #133: 2.5K at density 1
      expect(automatic(2560, 1440), closeTo(1.6, 1e-9));
      expect(automatic(1440, 2560), closeTo(1.6, 1e-9));
      expect(automatic(3840, 2160), 2);
      // Phones, tablets, a 1080p head unit
      expect(automatic(412, 915), 1);
      expect(automatic(1480, 924), 1);
      expect(automatic(1920, 1080), 1);
    });

    test('leaves desktops to the system', () {
      expect(automatic(2560, 1440, touch: false), 1);
    });
  });

  test('never leaves too little room', () {
    expect(UiScale.limitFor(const Size(2560, 1440)), closeTo(3.6, 1e-9));
    expect(UiScale.limitFor(const Size(400, 900)), 1.25);
    // Too small already: not shrunk
    expect(UiScale.limitFor(const Size(300, 300)), 1);
  });

  testWidgets(
    'lays out and draws at the scale',
    (tester) async {
      await window(tester, const Size(2560, 1440), 1);
      tester.view.padding = const FakeViewPadding(top: 80);
      tester.view.viewInsets = const FakeViewPadding(bottom: 320);
      late MediaQueryData media;
      await tester.pumpWidget(
        UiScaleMedia(
          child: Builder(
            builder: (context) {
              media = MediaQuery.of(context);
              return const SizedBox.expand();
            },
          ),
        ),
      );
      // Automatic on Android, the platform of widget tests
      expect(UiScale.value, closeTo(1.6, 1e-9));
      expect(media.size, const Size(1600, 900));
      expect(media.devicePixelRatio, closeTo(1.6, 1e-9));
      expect(media.padding.top, closeTo(50, 1e-9));
      expect(media.viewInsets.bottom, closeTo(200, 1e-9));
      expect(tester.getSize(find.byType(SizedBox)), const Size(1600, 900));

      UiScale.preference = 2;
      await tester.pump();
      expect(media.size, const Size(1280, 720));
      expect(tester.getSize(find.byType(SizedBox)), const Size(1280, 720));

      UiScale.preference = 1;
      await tester.pump();
      expect(media.size, const Size(2560, 1440));
      expect(tester.getSize(find.byType(SizedBox)), const Size(2560, 1440));
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'desktops: 100% until it is changed, on top of the system',
    (tester) async {
      await window(tester, const Size(2560, 1440), 1);
      await tester.pumpWidget(const SizedBox());
      expect(UiScale.value, 1);
      // Linux with fractional scaling
      UiScale.system = 1.5;
      expect(UiScale.value, 1.5);
      UiScale.preference = 1.2;
      expect(UiScale.value, closeTo(1.8, 1e-9));
      UiScale.preference = 0.8;
      expect(UiScale.value, closeTo(1.2, 1e-9));
    },
    variant: TargetPlatformVariant.desktop(),
  );

  testWidgets('follows the window when it becomes too small', (tester) async {
    await window(tester, const Size(1600, 1000), 1);
    await tester.pumpWidget(const SizedBox());
    UiScale.preference = 2;
    expect(UiScale.value, 2);
    expect(UiScale.largestUseful, UiScale.max);

    tester.view.physicalSize = const Size(400, 800);
    await tester.pump();
    expect(UiScale.value, 1.25);
    expect(UiScale.largestUseful, 1.25);

    // Minimized or in the background: nothing to go by
    tester.view.physicalSize = Size.zero;
    expect(UiScale.value, 1.25);

    tester.view.physicalSize = const Size(1600, 1000);
    await tester.pump();
    expect(UiScale.value, 2);
  });

  testWidgets('touches land where they are drawn', (tester) async {
    await window(tester, const Size(2400, 1600), 2);
    UiScale.preference = 1.5;
    final taps = <Offset>[];
    var dragged = Offset.zero;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.bottomRight,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) => taps.add(d.globalPosition),
            onPanUpdate: (d) => dragged += d.delta,
            child: const SizedBox(width: 40, height: 40),
          ),
        ),
      ),
    );
    // 3 physical pixels to a logical one: the box covers the last 120
    send(tester, ui.PointerChange.down, const Offset(2310, 1510));
    send(tester, ui.PointerChange.up, const Offset(2310, 1510));
    await tester.pump(const Duration(milliseconds: 400));
    expect(taps.single.dx, closeTo(770, 1e-6));
    expect(taps.single.dy, closeTo(1510 / 3, 1e-6));

    // Just outside
    send(tester, ui.PointerChange.down, const Offset(2270, 1510));
    send(tester, ui.PointerChange.up, const Offset(2270, 1510));
    await tester.pump(const Duration(milliseconds: 400));
    expect(taps, hasLength(1));

    send(tester, ui.PointerChange.down, const Offset(2310, 1510));
    send(tester, ui.PointerChange.move, const Offset(2010, 1510));
    dragged = Offset.zero;
    send(tester, ui.PointerChange.move, const Offset(1710, 1510));
    send(tester, ui.PointerChange.up, const Offset(1710, 1510));
    expect(dragged.dx, closeTo(-100, 1e-6));
  });

  testWidgets('menus and dragged rows stay under the pointer', (tester) async {
    await window(tester, const Size(1800, 1200), 1);
    UiScale.preference = 1.5;
    final order = [for (var i = 0; i < 8; i++) i];
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => UiScaleMedia(child: child!),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => ReorderableListView(
              buildDefaultDragHandles: false,
              onReorderItem: (from, to) => setState(() {
                order.insert(to, order.removeAt(from));
              }),
              children: [
                for (final (i, id) in order.indexed)
                  ReorderableDragStartListener(
                    key: ValueKey(id),
                    index: i,
                    child: SizedBox(height: 60, child: Text('row $id')),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    // The third row starts 180 px down on screen
    send(tester, ui.PointerChange.down, const Offset(300, 200));
    await tester.pump(const Duration(milliseconds: 50));
    for (var y = 220.0; y <= 470; y += 25) {
      send(tester, ui.PointerChange.move, Offset(300, y));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pump(const Duration(milliseconds: 300));
    // 270 px down on screen is 180 in the layout; it was grabbed 13.3 in
    expect(
      tester.getTopLeft(find.text('row 2')).dy,
      closeTo(470 / 1.5 - 20 / 1.5, 1),
    );
    send(tester, ui.PointerChange.up, const Offset(300, 470));
    await tester.pumpAndSettle();
    expect(order.indexOf(2), 5);
  });

  group('messenger', () {
    late _RecordingMessenger recorded;
    late UiScaleMessenger messenger;

    Map<Object?, Object?> lastArguments() =>
        (jsonDecode(utf8.decode(Uint8List.sublistView(recorded.sent.last.$2!)))
                as Map)['args']
            as Map<Object?, Object?>;

    setUp(() {
      recorded = _RecordingMessenger();
      messenger = UiScaleMessenger(recorded);
    });

    testWidgets('puts text fields where the window has them', (tester) async {
      await window(tester, const Size(1600, 1200), 2);
      UiScale.preference = 1.5;
      final transform = Matrix4.translationValues(100, 40, 0);
      unawaited(
        messenger.send(
          'flutter/textinput',
          const JSONMethodCodec().encodeMethodCall(
            MethodCall('TextInput.setEditableSizeAndTransform', {
              'width': 200.0,
              'height': 30.0,
              'transform': transform.storage,
            }),
          ),
        )!,
      );
      final sent = lastArguments();
      expect(sent['width'], 200);
      final matrix = Matrix4.fromList([
        for (final v in sent['transform']! as List) (v as num).toDouble(),
      ]);
      expect(
        MatrixUtils.transformPoint(matrix, const Offset(10, 20)),
        const Offset(165, 90),
      );

      unawaited(
        messenger.send(
          'flutter/platform',
          const JSONMethodCodec().encodeMethodCall(
            const MethodCall('ContextMenu.showSystemContextMenu', {
              'targetRect': {
                'x': 10.0,
                'y': 20.0,
                'width': 30.0,
                'height': 4.0,
              },
            }),
          ),
        )!,
      );
      expect(lastArguments()['targetRect'], {
        'x': 15,
        'y': 30,
        'width': 45,
        'height': 6,
      });
    });

    testWidgets('leaves everything else alone', (tester) async {
      await window(tester, const Size(1600, 1200), 2);
      UiScale.preference = 1.5;
      final other = ByteData(3);
      unawaited(messenger.send('flutter/mousecursor', other)!);
      expect(recorded.sent.last.$2, same(other));
      final show = const JSONMethodCodec().encodeMethodCall(
        const MethodCall('TextInput.show'),
      );
      unawaited(messenger.send('flutter/textinput', show)!);
      expect(recorded.sent.last.$2, same(show));
    });
  });
}

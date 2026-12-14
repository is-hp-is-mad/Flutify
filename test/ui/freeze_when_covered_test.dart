import 'dart:async';
import 'package:flutify_app/ui/widgets/freeze_when_covered.dart';
import 'package:flutify_app/ui/widgets/menu/apple_more_menu_route.dart';
import 'package:flutify_app/ui/widgets/menu/mobile_menu.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Counter extends CustomPainter {
  _Counter(this.tick) : super(repaint: tick);
  final ValueNotifier<int> tick;
  int paints = 0;
  @override
  void paint(Canvas canvas, Size size) {
    paints++;
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = Color(0xFF000000 | (tick.value * 40)),
    );
  }

  @override
  bool shouldRepaint(_Counter old) => false;
}

/// A page freezes while covered by an overlay: the content below stops
/// repainting every frame, and resumes as soon as the overlay's exit
/// animation stops.
void main() {
  late ValueNotifier<int> tick;
  late _Counter painter;
  setUp(() {
    tick = ValueNotifier(0);
    painter = _Counter(tick);
  });
  tearDown(() => tick.dispose());

  Future<BuildContext> pumpPage(
    WidgetTester tester, {
    bool observe = true,
    Widget Function(Widget page)? wrap,
  }) async {
    final page = SizedBox.expand(child: CustomPaint(painter: painter));
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [if (observe) FreezeWhenCovered.createObserver()],
        home: FreezeWhenCovered(child: wrap?.call(page) ?? page),
      ),
    );
    return tester.element(find.byType(FreezeWhenCovered));
  }

  /// Covers with a bottom sheet, waits for it to settle, and returns how many
  /// times the content below has painted.
  Future<int> cover(WidgetTester tester, BuildContext context) async {
    unawaited(
      showModalBottomSheet<void>(
        context: context,
        builder: (_) => const SizedBox(height: 200),
      ),
    );
    await tester.pumpAndSettle();
    final covered = painter.paints;
    for (var i = 0; i < 10; i++) {
      tick.value++;
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(painter.paints, covered, reason: '盖住后只画定格的那张图');
    return covered;
  }

  testWidgets('盖着弹层时下面不重画，退场途中仍定格，退场一停立刻恢复', (tester) async {
    final context = await pumpPage(tester);
    final before = painter.paints;
    tick.value++;
    await tester.pump();
    expect(painter.paints, before + 1, reason: '没盖住时照常重画');

    final covered = await cover(tester, context);
    Navigator.of(context).pop();
    await tester.pump();
    tick.value++;
    await tester.pump(const Duration(milliseconds: 50));
    expect(painter.paints, covered, reason: '面板退场途中还是定格');

    // Bottom sheet exit takes 200ms: resumes as soon as it stops, without
    // waiting an extra fixed period
    await tester.pump(const Duration(milliseconds: 160));
    tick.value++;
    await tester.pump();
    expect(painter.paints, greaterThan(covered), reason: '退场后恢复实时绘制');
  });

  testWidgets('弹层没有退场动画时，关掉的下一帧就恢复', (tester) async {
    final context = await pumpPage(tester);
    unawaited(
      Navigator.of(context).push(
        PageRouteBuilder<void>(
          opaque: false,
          transitionDuration: Duration.zero,
          reverseTransitionDuration: Duration.zero,
          pageBuilder: (_, _, _) => const SizedBox(height: 100),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final covered = painter.paints;
    tick.value++;
    await tester.pump();
    expect(painter.paints, covered);
    Navigator.of(context).pop();
    await tester.pump();
    tick.value++;
    await tester.pump();
    expect(painter.paints, greaterThan(covered));
  });

  testWidgets('根 Navigator 没装观察者时不知道退场多久，关掉就恢复', (tester) async {
    final context = await pumpPage(tester, observe: false);
    final covered = await cover(tester, context);
    Navigator.of(context).pop();
    await tester.pump();
    tick.value++;
    await tester.pump(const Duration(milliseconds: 16));
    expect(painter.paints, greaterThan(covered));
    await tester.pumpAndSettle();
  });

  testWidgets('关弹层后在子 Navigator 里压栈（前往专辑）：不等退场，新页面的推入动画看得见', (tester) async {
    final inner = GlobalKey<NavigatorState>();
    final context = await pumpPage(
      tester,
      wrap: (page) => Navigator(
        key: inner,
        onGenerateRoute: (_) => MaterialPageRoute<void>(builder: (_) => page),
      ),
    );
    final covered = await cover(tester, context);
    Navigator.of(context).pop();
    unawaited(
      inner.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const ColoredBox(color: Colors.red),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    // The sheet's exit has not finished, but the child Navigator changed pages:
    // live painting has already resumed, so the push animation is visible
    tick.value++;
    await tester.pump(const Duration(milliseconds: 16));
    expect(painter.paints, greaterThan(covered));
    await tester.pumpAndSettle();
  });

  testWidgets('退场途中按下屏幕（切 Tab、滚动）立刻恢复', (tester) async {
    final context = await pumpPage(tester);
    final covered = await cover(tester, context);
    Navigator.of(context).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    final gesture = await tester.startGesture(const Offset(20, 20));
    tick.value++;
    await tester.pump(const Duration(milliseconds: 16));
    expect(painter.paints, greaterThan(covered));
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('从菜单换到面板（同一帧关一个开一个）时不解冻', (tester) async {
    final context = await pumpPage(tester);
    unawaited(
      showModalBottomSheet<void>(
        context: context,
        builder: (_) => const SizedBox(height: 100),
      ),
    );
    await tester.pumpAndSettle();
    final covered = painter.paints;
    Navigator.of(context).pop();
    unawaited(
      showModalBottomSheet<void>(
        context: context,
        builder: (_) => const SizedBox(height: 300),
      ),
    );
    for (var i = 0; i < 40; i++) {
      tick.value++;
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(painter.paints, covered);
    Navigator.of(context).pop();
    await tester.pumpAndSettle();
  });

  testWidgets('refresh 按当前样子重截一张，没定格时什么都不做', (tester) async {
    final context = await pumpPage(tester);
    final page = tester.element(find.byType(CustomPaint).last);
    final covered = await cover(tester, context);
    tick.value++;
    FreezeWhenCovered.refresh(page);
    await tester.pump();
    expect(painter.paints, covered + 1);
    await tester.pump(const Duration(milliseconds: 16));
    expect(painter.paints, covered + 1, reason: '重截之后照样定格');
    Navigator.of(context).pop();
    await tester.pumpAndSettle();
  });

  testWidgets('被不透明页面整个盖住后再露出来，按当时的样子重截，不用盖上那一刻的旧图', (tester) async {
    final context = await pumpPage(tester);
    final covered = await cover(tester, context);
    unawaited(
      Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const Scaffold())),
    );
    await tester.pumpAndSettle();
    tick.value++;
    await tester.pump();
    final hidden = painter.paints;
    expect(hidden, covered, reason: '下面看不见时不画');
    Navigator.of(context).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(painter.paints, greaterThan(hidden), reason: '露出来的第一帧重截');
    Navigator.of(context).pop();
    await tester.pumpAndSettle();
  });

  testWidgets('「⋯」按钮的淡出重截进定格的图：最后一张是按钮已经隐去时截的，不留残影', (tester) async {
    late BuildContext button;
    final context = await pumpPage(
      tester,
      wrap: (page) => Stack(
        children: [
          page,
          Positioned(
            right: 8,
            top: 40,
            child: AppleMoreMenuSource(
              child: Builder(
                builder: (b) {
                  button = b;
                  return const SizedBox(
                    width: 40,
                    height: 40,
                    child: ColoredBox(color: Colors.white),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
    final source = find.descendant(
      of: find.byType(AppleMoreMenuSource),
      matching: find.byType(Opacity),
    );
    unawaited(
      AppleMoreMenu.show<String>(button, [
        MobileMenu.item('a', Icons.add, 'A'),
      ]),
    );
    final start = painter.paints;
    var lastCaptureOpacity = 1.0;
    var lastPaints = start;
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      if (painter.paints != lastPaints) {
        lastPaints = painter.paints;
        lastCaptureOpacity = tester.widget<Opacity>(source).opacity;
      }
    }
    expect(tester.widget<Opacity>(source).opacity, 0);
    expect(lastCaptureOpacity, 0, reason: '定格的图在按钮隐去后重截过');
    expect(
      painter.paints - start,
      lessThanOrEqualTo(5),
      reason: '只在淡出的几个节点重截，不是每帧',
    );
    Navigator.of(context).pop();
    await tester.pumpAndSettle();
    expect(tester.widget<Opacity>(source).opacity, 1);
  });
}

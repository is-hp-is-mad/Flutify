import 'package:flutify_app/ui/widgets/freeze_when_covered.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Counter extends CustomPainter {
  _Counter(this.tick) : super(repaint: tick);
  final ValueNotifier<int> tick;
  int paints = 0;
  @override
  void paint(Canvas canvas, Size size) {
    paints++;
    canvas.drawRect(Offset.zero & size, Paint()..color = Color(0xFF000000 | (tick.value * 40)));
  }

  @override
  bool shouldRepaint(_Counter old) => false;
}

/// 页面被弹层盖住时定格：下面的内容不再每帧重画，弹层关掉、退场动画过后恢复。
void main() {
  testWidgets('盖着弹层时下面不重画，关掉后过了退场时间恢复', (tester) async {
    final tick = ValueNotifier(0);
    final painter = _Counter(tick);
    await tester.pumpWidget(
      MaterialApp(
        home: FreezeWhenCovered(
          child: SizedBox.expand(child: CustomPaint(painter: painter)),
        ),
      ),
    );
    final context = tester.element(find.byType(FreezeWhenCovered));
    final before = painter.paints;
    tick.value++;
    await tester.pump();
    expect(painter.paints, before + 1, reason: '没盖住时照常重画');

    showModalBottomSheet<void>(context: context, builder: (_) => const SizedBox(height: 200));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    final covered = painter.paints;
    for (var i = 0; i < 10; i++) {
      tick.value++;
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(painter.paints, covered, reason: '盖住后只画定格的那张图');

    Navigator.of(context).pop();
    await tester.pump();
    tick.value++;
    await tester.pump(const Duration(milliseconds: 100));
    expect(painter.paints, covered, reason: '面板退场途中还是定格');

    await tester.pump(const Duration(milliseconds: 500));
    tick.value++;
    await tester.pump();
    expect(painter.paints, greaterThan(covered), reason: '退场后恢复实时绘制');
    tick.dispose();
  });

  testWidgets('从菜单换到面板（同一帧关一个开一个）时不解冻', (tester) async {
    final tick = ValueNotifier(0);
    final painter = _Counter(tick);
    await tester.pumpWidget(
      MaterialApp(
        home: FreezeWhenCovered(
          child: SizedBox.expand(child: CustomPaint(painter: painter)),
        ),
      ),
    );
    final context = tester.element(find.byType(FreezeWhenCovered));
    showModalBottomSheet<void>(context: context, builder: (_) => const SizedBox(height: 100));
    await tester.pumpAndSettle();
    final covered = painter.paints;
    Navigator.of(context).pop();
    showModalBottomSheet<void>(context: context, builder: (_) => const SizedBox(height: 300));
    for (var i = 0; i < 40; i++) {
      tick.value++;
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(painter.paints, covered);
    Navigator.of(context).pop();
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    tick.dispose();
  });
}

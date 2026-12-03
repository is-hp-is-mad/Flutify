// 分享面板里的 WebView（安卓上是平台视图）只在面板停稳时存在：滑入、收起时都不在，拖动时不被拿掉。
import 'package:flutify_app/ui/widgets/route_settled.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('弹层滑入时不放内容，停稳后放上，拖动时保留，关掉时先拿掉', (tester) async {
    late BuildContext root;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            root = context;
            return const Scaffold();
          },
        ),
      ),
    );
    final view = find.byKey(const ValueKey('web'));
    showModalBottomSheet<void>(
      context: root,
      builder: (_) => const SizedBox(
        height: 400,
        child: RouteSettled(child: SizedBox(key: ValueKey('web'), height: 200)),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(view, findsNothing, reason: '滑入中');
    await tester.pumpAndSettle();
    expect(view, findsOneWidget, reason: '停稳');

    final gesture = await tester.startGesture(tester.getCenter(find.byType(BottomSheet)));
    await gesture.moveBy(const Offset(0, 40));
    await tester.pump();
    expect(view, findsOneWidget, reason: '拖动中弹层还在');
    await gesture.up();
    await tester.pumpAndSettle();
    expect(view, findsOneWidget, reason: '拖回去');

    Navigator.of(root).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(view, findsNothing, reason: '收起中');
    await tester.pumpAndSettle();
  });
}

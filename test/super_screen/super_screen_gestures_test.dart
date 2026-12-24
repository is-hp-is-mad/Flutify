import 'package:flutify_app/l10n/app_locale.dart';
import 'package:flutify_app/services/super_screen/super_screen_channel.dart';
import 'package:flutify_app/ui/widgets/super_screen/super_screen_gestures.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late List<SuperScreenCommand> commands;

  setUp(() => commands = []);

  Future<void> pump(
    WidgetTester tester, {
    bool reader = false,
    VoidCallback? onAdjust,
    bool Function()? onBack,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppLocale.supportedLocales,
        localizationsDelegates: AppLocale.delegates,
        home: MediaQuery(
          data: MediaQueryData(
            size: const Size(800, 600),
            accessibleNavigation: reader,
          ),
          child: Material(
            child: SuperScreenGestures(
              onCommand: commands.add,
              onAdjust: onAdjust,
              onBack: onBack,
              child: const ColoredBox(color: Colors.black),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  double hintOpacity(WidgetTester tester) => tester
      .widget<AnimatedOpacity>(
        find.descendant(
          of: find.byType(SuperScreenGestures),
          matching: find.byType(AnimatedOpacity),
        ),
      )
      .opacity;

  Future<void> hideHint(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(seconds: 1));
    expect(hintOpacity(tester), 0);
  }

  /// Ends the timers that are still running.
  Future<void> done(WidgetTester tester) => tester.pumpWidget(const SizedBox());

  const middle = Offset(400, 200);

  testWidgets('a single tap only shows the hint again', (tester) async {
    await pump(tester);
    expect(hintOpacity(tester), 1, reason: 'explains itself at the start');
    await hideHint(tester);
    await tester.tapAt(middle);
    await tester.pump(kDoubleTapTimeout);
    await tester.pump();
    expect(hintOpacity(tester), 1);
    expect(find.textContaining('双击'), findsOneWidget);
    expect(commands, isEmpty);
    await hideHint(tester);
    await done(tester);
  });

  testWidgets('a double tap pauses without flashing the hint', (tester) async {
    await pump(tester);
    await hideHint(tester);
    await tester.tapAt(middle);
    await tester.pump(const Duration(milliseconds: 100));
    expect(hintOpacity(tester), 0);
    await tester.tapAt(middle);
    await tester.pump(const Duration(seconds: 1));
    expect(commands, [SuperScreenCommand.toggle]);
    expect(hintOpacity(tester), 0);
    await done(tester);
  });

  testWidgets('a long press leaves', (tester) async {
    await pump(tester);
    await hideHint(tester);
    await tester.longPressAt(middle);
    await tester.pump(const Duration(seconds: 1));
    expect(commands, [SuperScreenCommand.exit]);
    expect(hintOpacity(tester), 0);
    await done(tester);
  });

  testWidgets('a right click leaves', (tester) async {
    await pump(tester);
    await tester.tapAt(
      middle,
      buttons: kSecondaryMouseButton,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(const Duration(seconds: 1));
    expect(commands, [SuperScreenCommand.exit]);
    await done(tester);
  });

  testWidgets('swiping left is next, right is previous', (tester) async {
    await pump(tester);
    await tester.flingFrom(middle, const Offset(-300, 0), 1200);
    await tester.pump(const Duration(seconds: 1));
    await tester.flingFrom(middle, const Offset(300, 0), 1200);
    await tester.pump(const Duration(seconds: 1));
    expect(commands, [SuperScreenCommand.next, SuperScreenCommand.previous]);
    await done(tester);
  });

  testWidgets('a small sideways movement does nothing', (tester) async {
    await pump(tester);
    await tester.timedDragFrom(
      middle,
      const Offset(-40, 0),
      const Duration(seconds: 1),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(commands, isEmpty);
    await done(tester);
  });

  testWidgets('a trackpad swipe changes one track', (tester) async {
    await pump(tester);
    await tester.trackpadFlingFrom(middle, const Offset(-300, 0), 1200);
    await tester.pump(const Duration(seconds: 1));
    expect(commands, [SuperScreenCommand.next]);
    await done(tester);
  });

  testWidgets('scroll momentum does not skip a second track', (tester) async {
    await pump(tester);
    final pointer = TestPointer(1, PointerDeviceKind.mouse)..hover(middle);
    var time = Duration.zero;
    Future<void> scroll(double dx, {double dy = 0}) => tester
        .sendEventToBinding(pointer.scroll(Offset(dx, dy), timeStamp: time));
    for (var i = 0; i < 40; i++) {
      time += const Duration(milliseconds: 16);
      await scroll(20);
    }
    expect(commands, [SuperScreenCommand.next]);
    time += const Duration(seconds: 1);
    for (var i = 0; i < 10; i++) {
      time += const Duration(milliseconds: 16);
      await scroll(-20);
    }
    expect(commands.last, SuperScreenCommand.previous);
    expect(commands, hasLength(2));
    time += const Duration(seconds: 1);
    for (var i = 0; i < 10; i++) {
      time += const Duration(milliseconds: 16);
      await scroll(2, dy: 40);
    }
    expect(commands, hasLength(2), reason: 'vertical scrolling is ignored');
    await done(tester);
  });

  testWidgets('keys: Esc leaves, Space pauses, Ctrl + arrows skip', (
    tester,
  ) async {
    await pump(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(commands, [
      SuperScreenCommand.toggle,
      SuperScreenCommand.next,
      SuperScreenCommand.previous,
      SuperScreenCommand.exit,
    ]);
    await done(tester);
  });

  testWidgets('the back button leaves on the second press', (tester) async {
    await pump(tester);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(commands, isEmpty);
    expect(find.text('再按一次返回键退出'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(commands, isEmpty, reason: 'too long after the first');
    await tester.binding.handlePopRoute();
    expect(commands, [SuperScreenCommand.exit]);
    await done(tester);
  });

  testWidgets('back closes what is open first', (tester) async {
    var open = true;
    await pump(
      tester,
      onBack: () {
        final was = open;
        open = false;
        return was;
      },
    );
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(open, isFalse);
    expect(find.text('再按一次返回键退出'), findsNothing);
    await done(tester);
  });

  testWidgets(
    'with a screen reader the hint stays and can close',
    (tester) async {
      await pump(tester, reader: true);
      await tester.pump(const Duration(seconds: 10));
      expect(hintOpacity(tester), 1);
      await tester.tap(find.byIcon(Icons.close_rounded));
      expect(commands, [SuperScreenCommand.exit]);
      await done(tester);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets('the adjust button works while the hint shows', (tester) async {
    var opened = 0;
    await pump(tester, onAdjust: () => opened++);
    await tester.tap(find.byIcon(Icons.tune_rounded));
    expect(opened, 1);
    await hideHint(tester);
    await tester.tap(find.byIcon(Icons.tune_rounded), warnIfMissed: false);
    await tester.pump(const Duration(seconds: 1));
    expect(opened, 1, reason: 'invisible buttons cannot be pressed');
    await done(tester);
  });
}

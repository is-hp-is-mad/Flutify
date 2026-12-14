import 'package:flutify_app/theme/flutify_tokens.dart';
import 'package:flutify_app/ui/widgets/menu/desktop_menu.dart';
import 'package:flutify_app/ui/widgets/menu/mobile_menu.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Soft glass menu items with a "selected" state: no checkmark; the
/// selected item uses the theme's blue text (HyperOS).
void main() {
  Widget host({required bool hyper, required Widget child}) => MaterialApp(
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff277af7)),
      extensions: [
        FlutifyTokens(
          accent: const Color(0xff277af7),
          onAccent: Colors.white,
          glassSigma: 20,
          glassTint: 0.1,
          glassOpacity: 0.5,
          cornerScale: 1.0,
          squareCorners: false,
          hyperMaterial: hyper,
        ),
      ],
    ),
    home: Scaffold(body: Center(child: child)),
  );

  Future<void> open(WidgetTester tester, bool hyper) async {
    await tester.pumpWidget(
      host(
        hyper: hyper,
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () => DesktopMenu.show<String>(
              context,
              DesktopMenu.anchorOf(context),
              [
                DesktopMenu.check('a', 'Name', checked: true),
                DesktopMenu.check('b', 'Date', checked: false),
                MobileMenu.item(
                  'c',
                  Icons.queue_music_rounded,
                  'Mix',
                  selected: true,
                ),
                MobileMenu.item('d', Icons.queue_music_rounded, 'Chill'),
              ],
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Color? colorOf(WidgetTester tester, String label) =>
      tester.widget<Text>(find.text(label)).style?.color;

  testWidgets('柔光玻璃：选中项蓝字、不打勾', (tester) async {
    await open(tester, true);
    final primary = Theme.of(
      tester.element(find.text('Name')),
    ).colorScheme.primary;

    expect(find.byIcon(Icons.check_rounded), findsNothing);
    expect(colorOf(tester, 'Name'), primary);
    expect(colorOf(tester, 'Date'), isNot(primary));
    expect(colorOf(tester, 'Mix'), primary);
    expect(colorOf(tester, 'Chill'), isNot(primary));
  });

  testWidgets('其他材质：仍然打勾', (tester) async {
    await open(tester, false);
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
  });
}

import 'package:flutify_app/theme/flutify_tokens.dart';
import 'package:flutify_app/ui/screens/settings/widgets/settings_menu_field.dart';
import 'package:flutify_app/ui/screens/settings/widgets/settings_section.dart';
import 'package:flutify_app/ui/widgets/hyper_surface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget host(Widget child) => MaterialApp(
    theme: ThemeData(useMaterial3: true),
    home: Scaffold(
      body: Center(child: SizedBox(width: 320, child: child)),
    ),
  );

  const options = [
    SettingsMenuOption(value: 'a', label: 'Alpha'),
    SettingsMenuOption(value: 'b', label: 'Beta'),
    SettingsMenuOption(value: 'c', label: 'Gamma'),
  ];

  testWidgets('shows the current value and selects through an M3 menu', (
    tester,
  ) async {
    var value = 'a';
    await tester.pumpWidget(
      host(
        StatefulBuilder(
          builder: (context, setState) => SettingsMenuField<String>(
            semanticLabel: 'Pick one',
            value: value,
            options: options,
            buttonKey: const ValueKey('field'),
            onChanged: (v) => setState(() => value = v),
          ),
        ),
      ),
    );

    expect(find.byType(DropdownButtonFormField<String>), findsNothing);
    expect(find.text('Alpha'), findsOneWidget);
    expect(find.byIcon(Icons.expand_more_rounded), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('field')));
    await tester.pumpAndSettle();

    // Menu expanded: all three items present, the current one checked, and the
    // trigger arrow flipped
    expect(find.byType(MenuItemButton), findsNWidgets(3));
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    expect(find.byIcon(Icons.expand_less_rounded), findsOneWidget);

    await tester.tap(find.widgetWithText(MenuItemButton, 'Gamma'));
    await tester.pumpAndSettle();

    expect(value, 'c');
    expect(find.byType(MenuItemButton), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('field')),
        matching: find.text('Gamma'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('is disabled when onChanged is null', (tester) async {
    await tester.pumpWidget(
      host(
        const SettingsMenuField<String>(
          semanticLabel: 'Pick one',
          value: 'b',
          options: options,
          onChanged: null,
          buttonKey: ValueKey('field'),
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('field')));
    await tester.pumpAndSettle();

    expect(find.byType(MenuItemButton), findsNothing);
    expect(find.text('Beta'), findsOneWidget);
  });

  group('柔光玻璃（澎湃 OS 样式）', () {
    Widget hyperHost(
      Widget child, {
      Brightness brightness = Brightness.light,
    }) => MaterialApp(
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xff277af7),
          brightness: brightness,
        ),
        extensions: const [
          FlutifyTokens(
            accent: Color(0xff277af7),
            onAccent: Colors.white,
            glassSigma: 20,
            glassTint: 0.1,
            glassOpacity: 0.5,
            cornerScale: 1.0,
            squareCorners: false,
            hyperMaterial: true,
          ),
        ],
      ),
      home: Scaffold(body: Column(children: [child])),
    );

    for (final brightness in Brightness.values) {
      testWidgets('收起时右侧是当前值 ⇕，整行点开竖长列表，当前项蓝字不打勾（$brightness）', (tester) async {
        tester.view.physicalSize = const Size(360, 720);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        var value = 'b';
        await tester.pumpWidget(
          hyperHost(
            brightness: brightness,
            StatefulBuilder(
              builder: (context, setState) => SettingsTile(
                title: 'Mode',
                subtitle: 'How it repeats',
                below: SettingsMenuField<String>(
                  semanticLabel: 'Mode',
                  icon: Icons.repeat_rounded,
                  value: value,
                  options: options,
                  buttonKey: const ValueKey('field'),
                  onChanged: (v) => setState(() => value = v),
                ),
              ),
            ),
          ),
        );

        // Collapsed: not a pill button; the current value and ⇕ are on the right of
        // the title row, with no leading icon
        expect(find.byType(FilledButton), findsNothing);
        expect(find.byIcon(Icons.unfold_more_rounded), findsOneWidget);
        expect(find.byIcon(Icons.repeat_rounded), findsNothing);
        final title = tester.getRect(find.text('Mode'));
        final current = tester.getRect(find.text('Beta'));
        expect(current.left, greaterThan(title.right));
        expect(current.top, lessThan(title.bottom + 24));
        expect(
          tester.getRect(find.byIcon(Icons.unfold_more_rounded)).left,
          greaterThan(current.right),
        );

        // Tapping the title (the whole row) also opens it
        await tester.tap(find.text('How it repeats'));
        await tester.pumpAndSettle();

        final items = find.byWidgetPredicate((w) => w is PopupMenuItem<String>);
        expect(items, findsNWidgets(3));
        expect(find.byIcon(Icons.check_rounded), findsNothing);

        // Tall: the menu is taller than wide, and narrower than the old 280-wide
        // menu
        final menu = tester.getRect(find.byType(HyperBlendSurface));
        expect(menu.height, greaterThan(menu.width));
        expect(menu.width, lessThan(280));

        final colors = Theme.of(tester.element(items.first)).colorScheme;
        Color? colorOf(String label) => tester
            .widget<Text>(
              find.descendant(of: items, matching: find.text(label)),
            )
            .style
            ?.color;
        expect(colorOf('Beta'), colors.primary);
        expect(colorOf('Alpha'), colors.onSurface);

        await tester.tap(
          find.descendant(of: items, matching: find.text('Gamma')),
        );
        await tester.pumpAndSettle();

        expect(value, 'c');
        expect(items, findsNothing);
        expect(find.text('Gamma'), findsOneWidget);
      });
    }

    testWidgets('禁用时整行和下拉都点不开', (tester) async {
      await tester.pumpWidget(
        hyperHost(
          const SettingsTile(
            title: 'Mode',
            below: SettingsMenuField<String>(
              semanticLabel: 'Mode',
              value: 'b',
              options: options,
              onChanged: null,
              buttonKey: ValueKey('field'),
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const ValueKey('field')));
      await tester.tap(find.text('Mode'));
      await tester.pumpAndSettle();

      expect(find.byWidgetPredicate((w) => w is PopupMenuItem), findsNothing);
    });
  });
}

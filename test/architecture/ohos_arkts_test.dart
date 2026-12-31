import 'dart:convert';
import 'dart:io';

import 'package:flutify_app/services/widget/widget_bridge.dart';
import 'package:flutter_test/flutter_test.dart';

/// ArkTS mistakes that compile without a warning and only show on a HarmonyOS
/// device, where they leave the native menus and bar dead.
void main() {
  final sources = {
    for (final file in Directory(
      'ohos/entry/src/main/ets',
    ).listSync(recursive: true).whereType<File>())
      if (file.path.endsWith('.ets')) file.path: file.readAsStringSync(),
  };

  test('An observed class does not create itself in a static field', () {
    // Static fields are filled in before @ObservedV2 and @Trace are applied:
    // such an object is never observed, and the interface ignores its changes.
    final observed = RegExp(r'@ObservedV2\s+(?:export\s+)?class\s+(\w+)');
    final found = <String>[];
    var classes = 0;
    for (final MapEntry(key: path, value: text) in sources.entries) {
      for (final match in observed.allMatches(text)) {
        classes++;
        final name = match[1]!;
        if (RegExp('static\\s[^;(){}]*=\\s*new\\s+$name\\b').hasMatch(text)) {
          found.add('$path: $name');
        }
      }
    }
    expect(classes, greaterThan(0), reason: 'the pattern still finds them');
    expect(found, isEmpty);
  });

  test('A menu line of its own is not passed as a submenu', () {
    // `MenuItem({ builder })` makes an empty line that opens the builder as a
    // submenu; a line drawn by a builder is `MenuItem(this.row(item))`.
    final submenu = RegExp(r'MenuItem\(\s*\{[^}]*\bbuilder\s*:');
    expect([
      for (final MapEntry(key: path, value: text) in sources.entries)
        if (submenu.hasMatch(text)) path,
    ], isEmpty);
  });

  group('Home screen cards', () {
    const main = 'ohos/entry/src/main';
    Object? read(String path) =>
        jsonDecode(File('$main/$path').readAsStringSync());
    final forms =
        ((read('resources/base/profile/form_config.json')! as Map)['forms']
                as List)
            .cast<Map<String, Object?>>();
    final plugin = sources['$main/ets/plugins/HomeCardsPlugin.ets']!;

    test('The app asks for the cards by the names and sizes they have', () {
      expect(
        [for (final form in forms) form['name']],
        [for (final style in HomeWidgetStyle.values) style.id],
      );
      for (final form in forms) {
        expect(form['supportDimensions'], contains(form['defaultDimension']));
        expect(File('$main/${form['src']}').existsSync(), isTrue);
        final size = (form['defaultDimension']! as String).replaceAll('*', '_');
        expect(
          plugin,
          contains("'${form['name']}': formInfo.FormDimension.Dimension_$size"),
        );
      }
    });

    test('Every text of the cards is there in every language', () {
      Set<String> names(String folder) => {
        for (final entry
            in (read('resources/$folder/element/string.json')! as Map)['string']
                as List)
          if ((entry as Map)['name'] case final String name
              when name.startsWith('card_'))
            name,
      };
      final base = names('base');
      for (final folder in ['zh_CN', 'zh_TW', 'zh_HK', 'ja_JP']) {
        expect(names(folder), base, reason: folder);
      }
      final used = {
        for (final form in forms)
          for (final key in ['displayName', 'description'])
            (form[key]! as String).replaceFirst(r'$string:', ''),
        for (final match in RegExp(
          r"(?:text|getStringByNameSync)\('(card_\w+)'",
        ).allMatches(sources['$main/ets/cards/CardStore.ets']!))
          match[1]!,
      };
      expect(used, base);
    });

    test('The card process loads no module the system forbids there', () {
      // It would exit: audio, camera, media and background tasks.
      final cards = {
        for (final MapEntry(key: path, value: text) in sources.entries)
          if (path.startsWith('$main/ets/cards/')) path: text,
      };
      expect(cards, isNotEmpty);
      final forbidden = RegExp(
        r"from '(?:@kit\.(?:AudioKit|CameraKit|MediaKit|BackgroundTasksKit)|@ohos/flutter_ohos|\.\./plugins)",
      );
      expect([
        for (final MapEntry(key: path, value: text) in cards.entries)
          if (forbidden.hasMatch(text)) path,
      ], isEmpty);
    });
  });
}

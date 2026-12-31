import 'dart:io';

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
}

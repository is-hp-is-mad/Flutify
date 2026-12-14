import 'dart:io';

import 'package:flutify_app/core/constants/app_info.dart';
import 'package:flutter_test/flutter_test.dart';

/// The version shown in Settings' "About" must match pubspec.yaml (guards
/// against forgetting one when bumping the version for a release).
void main() {
  test('AppInfo version matches pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final match = RegExp(
      r'^version:\s*([\d.]+)\+(\d+)\s*$',
      multiLine: true,
    ).firstMatch(pubspec);
    expect(match, isNotNull, reason: 'pubspec.yaml 缺少 version: x.y.z+n');
    expect(AppInfo.version, match!.group(1));
    expect(AppInfo.build, int.parse(match.group(2)!));
    expect(AppInfo.displayVersion, '${AppInfo.version} (${AppInfo.build})');
  });
}

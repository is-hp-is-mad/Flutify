import 'package:flutify_app/models/update_release.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  int cmp(String a, String b) =>
      UpdateVersion.parse(a)!.compareTo(UpdateVersion.parse(b)!).sign;

  test('两段式与三段式 tag 按同一规则排序', () {
    const ordered = [
      'v0.07',
      'v0.14-beta',
      'v0.14',
      'v0.15',
      'v0.16',
      'v0.16.1',
      'v0.17-rc1',
      'v0.17',
      'v1.0',
      'v1.0.1',
    ];
    for (var i = 0; i < ordered.length; i++) {
      for (var j = 0; j < ordered.length; j++) {
        expect(
          cmp(ordered[i], ordered[j]),
          (i - j).sign,
          reason: '${ordered[i]} vs ${ordered[j]}',
        );
      }
    }
  });

  test('v0.16 与 v0.16.0 相同', () {
    expect(cmp('v0.16', 'v0.16.0'), 0);
  });

  test('只往高版本更新，v0.19 能更新到 v1.0', () {
    bool upgrade(String from, String to) =>
        UpdateVersion.parse(to)!.isUpgradeFrom(UpdateVersion.parse(from)!);

    expect(upgrade('v0.19.626-beta', 'v1.0.630-beta'), isTrue);
    expect(upgrade('v0.19.626-selftest', 'v1.0.630-selftest'), isTrue);
    expect(upgrade('v0.19.447', 'v1.0.630'), isTrue);
    expect(upgrade('v1.0.630-beta', 'v1.0.630'), isTrue);
    expect(upgrade('v1.0.630-beta', 'v1.1.640-beta'), isTrue);
    // Never back to a lower base version, even with a higher build number
    expect(upgrade('v1.0.630-beta', 'v0.19.640-beta'), isFalse);
    expect(upgrade('v1.1.640', 'v1.0.650'), isFalse);
    expect(upgrade('v1.0.630-beta', 'v1.0.629-beta'), isFalse);
  });
}

import 'package:flutify_app/services/eme/webview_runtime.dart';
import 'package:flutter_test/flutter_test.dart';

/// Which WebView2 versions count as too old to get a license (issue #195).
void main() {
  // The newest version on this day was 159.
  final now = DateTime.utc(2026, 12, 30);

  test('停在 122 的 WebView2 算太旧', () {
    expect(WebViewRuntime.isOutdated('122.0.2365.59', now), isTrue);
  });

  test('会自己更新的 WebView2 不算旧，差几个版本也不算', () {
    for (final version in ['159.0.4402.55', '158.0.4370.61', '146.0.1.1']) {
      expect(WebViewRuntime.isOutdated(version, now), isFalse, reason: version);
    }
  });

  test('122 刚出来的时候不算旧', () {
    expect(
      WebViewRuntime.isOutdated('122.0.2365.59', DateTime.utc(2024, 3, 1)),
      isFalse,
    );
  });

  test('读不到版本时不下结论', () {
    for (final version in [null, '', 'unknown']) {
      expect(WebViewRuntime.isOutdated(version, now), isFalse);
    }
  });
}

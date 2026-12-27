import 'dart:async';

import 'package:flutify_app/l10n/app_locale.dart';
import 'package:flutify_app/ui/screens/auth/ios_account_links.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';

NavigationAction navigation(
  String url, {
  String method = 'GET',
  bool newWindow = false,
  bool subframe = false,
}) => NavigationAction(
  request: URLRequest(url: WebUri(url), method: method),
  isForMainFrame: !newWindow && !subframe,
  sourceFrame: FrameInfo(isMainFrame: !subframe),
  targetFrame: newWindow ? null : FrameInfo(isMainFrame: !subframe),
);

Future<BuildContext> pumpLinks(
  WidgetTester tester,
  IosAccountLinks links,
) async {
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocale.supportedLocales,
      localizationsDelegates: AppLocale.delegates,
      home: Scaffold(
        body: SizedBox(width: 320, child: IosLoginActions(links: links)),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return tester.element(find.byType(IosLoginActions));
}

void main() {
  test('Only top-level Spotify signup links use Safari', () {
    for (final url in [
      'https://accounts.spotify.com/zh-CN/login/signup?continue=https%3A%2F%2Fopen.spotify.com',
      'https://accounts.spotify.com/login/signup',
      'https://www.spotify.com/us/signup/',
      'https://www.spotify.com/signup',
    ]) {
      expect(IosAccountPage.isSignup(navigation(url)), isTrue);
      expect(IosAccountPage.isSignup(navigation(url, newWindow: true)), isTrue);
      expect(IosAccountPage.isSignup(navigation(url, subframe: true)), isFalse);
      expect(IosAccountPage.isSignup(navigation(url, method: 'POST')), isFalse);
    }
    for (final url in [
      'https://accounts.spotify.com/login',
      'https://accounts.spotify.com/login/code/send',
      'https://accounts.spotify.com/authorize',
      'https://www.spotify.com/signup/profile',
      'https://open.spotify.com/',
      'https://www.spotify.com.example.org/signup',
      'https://user@www.spotify.com/signup',
      'https://www.spotify.com:444/signup',
      'http://www.spotify.com/signup',
    ]) {
      expect(IosAccountPage.isSignup(navigation(url)), isFalse, reason: url);
    }
  });

  testWidgets('Open signup once and strip the original redirect parameters', (
    tester,
  ) async {
    final opened = <Uri>[];
    final loading = Completer<bool>();
    final links = IosAccountLinks(
      launch: (url) {
        opened.add(url);
        return loading.future;
      },
    );
    final context = await pumpLinks(tester, links);
    final signup = navigation(
      'https://accounts.spotify.com/zh-CN/login/signup?continue=https://open.spotify.com/',
    );
    expect(
      await links.navigate(context, signup),
      NavigationActionPolicy.CANCEL,
    );
    await tester.tap(find.text('注册 Spotify'));
    expect(opened, [Uri.parse('https://www.spotify.com/signup/')]);
    loading.complete(true);
    await tester.pump();
    expect(
      await links.navigate(
        context,
        navigation('https://accounts.spotify.com/login'),
      ),
      NavigationActionPolicy.ALLOW,
    );
    await tester.tap(find.text('去设置密码'));
    expect(opened.last, Uri.parse('https://www.spotify.com/password-reset/'));
    expect(opened.length, 2);
  });

  testWidgets('A failed presentation shows an actionable retry', (
    tester,
  ) async {
    var attempts = 0;
    final links = IosAccountLinks(
      launch: (url) async {
        if (++attempts == 1) throw StateError('presentation failed');
        return true;
      },
    );
    await pumpLinks(tester, links);
    await tester.tap(find.text('注册 Spotify'));
    await tester.pumpAndSettle();
    expect(find.text('无法打开 Spotify 页面，请检查网络后重试。'), findsOneWidget);
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
  });
}

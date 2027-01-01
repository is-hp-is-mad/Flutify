import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutify_app/providers/preferences_provider.dart';
import 'package:flutify_app/services/auth/playplay_desktop_auth_service.dart';
import 'package:flutify_app/services/auth/web_token_service.dart';
import 'package:flutify_app/services/storage/auth_session_store.dart';
import 'package:flutify_app/services/storage/key_value_store.dart';
import 'package:flutify_app/services/storage/preferences_store.dart';
import 'package:flutify_app/ui/screens/auth/desktop_oauth_screen.dart';
import 'package:flutify_app/ui/shell/desktop/desktop_window.dart';
import 'package:flutify_app/ui/shell/desktop/window_frame.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _PendingGrant extends PlayPlayDesktopAuthService {
  _PendingGrant(super.storage, PreferencesProvider prefs)
    : super(isEnabled: () => prefs.prefs.useDesktopPlayPlayApi);

  final response = Completer<bool>();
  int attempts = 0;

  @override
  Future<bool> authorizeViaWebView(
    Future<void> Function(String url) navigateWebView, {
    Duration timeout = const Duration(minutes: 2),
  }) {
    attempts++;
    return response.future;
  }

  @override
  void cancelAuthorization() {
    if (!response.isCompleted) response.complete(false);
  }
}

void main() {
  Future<(_PendingGrant, PreferencesProvider, AuthSessionStore)> pumpEntry(
    WidgetTester tester,
  ) async {
    final store = MemoryKeyValueStore();
    final storage = AuthSessionStore(store);
    final preferences = PreferencesProvider(PreferencesStore(store));
    final auth = _PendingGrant(storage, preferences);
    await storage.markDesktopSession();
    await storage.setSpDc('web');
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<PlayPlayDesktopAuthService?>.value(value: auth),
          Provider<WebTokenService>.value(value: WebTokenService(storage)),
          ChangeNotifierProvider.value(value: preferences),
        ],
        child: MaterialApp(
          builder: (_, child) => WindowFrame(child: child!),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => DesktopOAuthScreen.authorizeIfNeeded(
                  context,
                  userInitiated: true,
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    return (auth, preferences, storage);
  }

  testWidgets('开启时已有 Web 登录会打开授权页，取消后仍可使用原账号', (tester) async {
    final (auth, preferences, storage) = await pumpEntry(tester);
    await tester.tap(find.text('Open'));
    await tester.pump();
    expect(auth.attempts, 0);
    preferences.update(preferences.prefs.copyWith(useDesktopPlayPlayApi: true));
    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(DesktopOAuthScreen), findsOneWidget);
    expect(auth.attempts, 1);
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    expect(preferences.prefs.useDesktopPlayPlayApi, isFalse);
    expect(storage.spDc, 'web');
    expect(storage.isLoggedIn, isTrue);
    expect(auth.response.isCompleted, isTrue);
    expect(find.byType(DesktopOAuthScreen), findsNothing);
  });

  testWidgets('回退后自动授权保持静默，手动重试取消后保留开关和 Web 登录', (tester) async {
    final (auth, preferences, storage) = await pumpEntry(tester);
    preferences.update(preferences.prefs.copyWith(useDesktopPlayPlayApi: true));
    await storage.setUsername('alice');
    await storage.setPlayPlayCredentials(
      fallbackOwner: 'alice',
      refreshToken: '',
      dpopPem: '',
      accessToken: '',
      accessExpiryMs: 0,
    );
    final context = tester.element(find.text('Open'));
    await DesktopOAuthScreen.authorizeIfNeeded(context);
    await tester.pump();
    expect(auth.attempts, 0);
    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(auth.attempts, 1);
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    expect(preferences.prefs.useDesktopPlayPlayApi, isTrue);
    expect(auth.playbackStatus, DesktopPlaybackStatus.webFallback);
    expect(storage.spDc, 'web');
    expect(storage.desktopGrantLost, isTrue);
  });

  testWidgets('旧授权页关闭时不改变新登录账号的开关', (tester) async {
    final (auth, preferences, storage) = await pumpEntry(tester);
    preferences.update(preferences.prefs.copyWith(useDesktopPlayPlayApi: true));
    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(auth.attempts, 1);
    await storage.beginLoginSession();
    await storage.setUsername('another-account');
    await storage.setSpDc('new-session');
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    expect(preferences.prefs.useDesktopPlayPlayApi, isTrue);
    expect(auth.playbackStatus, DesktopPlaybackStatus.webWithoutGrant);
    expect(storage.spDc, 'new-session');
  });

  for (final width in [360.0, 800.0, 1280.0]) {
    testWidgets(
      'macOS 授权页保留窗口按钮空间和拖动区域，宽度 $width',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 800);
        addTearDown(tester.view.reset);
        DesktopWindow.debugEnabledOverride = true;
        DesktopWindow.debugMacNativeWindowOverride = true;
        const channel = MethodChannel('window_manager');
        final calls = <String>[];
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          return false;
        });
        addTearDown(() {
          DesktopWindow.debugEnabledOverride = null;
          DesktopWindow.debugMacNativeWindowOverride = null;
          messenger.setMockMethodCallHandler(channel, null);
        });

        final (auth, preferences, _) = await pumpEntry(tester);
        preferences.update(
          preferences.prefs.copyWith(useDesktopPlayPlayApi: true),
        );
        await tester.tap(find.text('Open'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        final close = tester.getRect(find.byType(CloseButton));
        final title = tester.getRect(find.text('Spotify Desktop'));
        const lights = Rect.fromLTWH(
          0,
          0,
          DesktopWindow.macTrafficLightsInset,
          WindowFrame.captionHeightMac,
        );
        expect(close.overlaps(lights), isFalse);
        expect(title.overlaps(lights), isFalse);
        expect(close.overlaps(title), isFalse);
        expect(find.byType(WindowDragArea), findsOneWidget);
        if (width >= 800) {
          expect(title.center, Offset(width / 2, lights.center.dy));
          expect(close.left, greaterThan(title.right));
          expect(close.center.dy, lights.center.dy);
        } else {
          expect(close.top, greaterThanOrEqualTo(lights.bottom));
        }
        await tester.dragFrom(
          Offset(width / 2, lights.center.dy),
          const Offset(50, 20),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        expect(calls, contains('startDragging'));
        expect(auth.response.isCompleted, isFalse);
        await tester.tap(find.byType(CloseButton));
        await tester.pumpAndSettle();
        expect(auth.response.isCompleted, isTrue);
        expect(find.byType(DesktopOAuthScreen), findsNothing);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    );
  }
}

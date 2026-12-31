import 'dart:async';
import 'dart:io';

import 'package:flutify_app/l10n/app_localizations.dart';
import 'package:flutify_app/models/appearance.dart';
import 'package:flutify_app/models/update_release.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/services/updates/update_installer.dart';
import 'package:flutify_app/services/updates/update_service.dart';
import 'package:flutify_app/theme/flutify_tokens.dart';
import 'package:flutify_app/theme/m3e_theme_bridge.dart';
import 'package:flutify_app/ui/widgets/app_button.dart';
import 'package:flutify_app/ui/widgets/flutify_dialog.dart';
import 'package:flutify_app/ui/widgets/update_prompt.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart' show M3ETheme;
import 'package:shared_preferences/shared_preferences.dart';

class _FakeUpdateInstaller implements UpdateInstaller {
  @override
  Future<Directory> downloadDirectory() async => Directory.systemTemp;

  @override
  Future<UpdateTarget> target() async =>
      const UpdateTarget(UpdatePlatform.android, 'arm64-v8a');

  @override
  Future<bool> install(File package, String checksum) async => true;
}

UpdateRelease _sampleRelease() => UpdateRelease(
  tag: 'v0.19.604-selftest',
  notes: 'Bug fixes and improvements',
  page: Uri.https(
    'github.com',
    '/is-hp-is-mad/Flutify/releases/tag/v0.19.604-selftest',
  ),
  version: UpdateVersion.parse('v0.19.604-selftest')!,
  assets: [
    UpdateAsset(
      'Flutify-v0.19.604-selftest-android-arm64-v8a.apk',
      Uri.https(
        'github.com',
        '/is-hp-is-mad/Flutify/releases/download/v0.19.604-selftest/Flutify-v0.19.604-selftest-android-arm64-v8a.apk',
      ),
      10 * 1024 * 1024,
    ),
    UpdateAsset(
      'SHA256SUMS.txt',
      Uri.https(
        'github.com',
        '/is-hp-is-mad/Flutify/releases/download/v0.19.604-selftest/SHA256SUMS.txt',
      ),
      128,
    ),
  ],
);

void main() {
  testWidgets('长内容在矮窗口里可滚动，按钮仍可见', (tester) async {
    tester.view.physicalSize = const Size(900, 500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FlutifyDialog(
            icon: const Icon(Icons.download_done_rounded),
            title: '更新已就绪',
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [for (var i = 0; i < 60; i++) Text('line $i')],
              ),
            ),
            actions: [TextButton(onPressed: () {}, child: const Text('稍后'))],
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    final action = find.text('稍后');
    expect(action, findsOneWidget);
    expect(tester.getBottomLeft(action).dy, lessThanOrEqualTo(500));
    expect(find.text('line 59').hitTestable(), findsNothing);

    await tester.dragUntilVisible(
      find.text('line 59'),
      find.byType(SingleChildScrollView),
      const Offset(0, -200),
    );
    expect(find.text('line 59').hitTestable(), findsOneWidget);
  });

  testWidgets('短内容按内容高度显示', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: FlutifyDialog(title: '标题', content: Text('正文')),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    final surface = find
        .descendant(
          of: find.byType(FlutifyDialog),
          matching: find.byType(Container),
        )
        .first;
    expect(tester.getSize(surface).height, lessThan(300));
  });

  testWidgets('键盘弹起时对话框整体上移，输入框与按钮不被遮挡', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = const FakeViewPadding(bottom: 360);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: FlutifyDialog(
          title: '反代',
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < 6; i++) const SizedBox(height: 40),
                const TextField(key: ValueKey('field')),
              ],
            ),
          ),
          actions: [TextButton(onPressed: () {}, child: const Text('应用'))],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(tester.getBottomLeft(find.text('应用')).dy, lessThanOrEqualTo(440));

    await tester.tap(find.byKey(const ValueKey('field')));
    await tester.pumpAndSettle();
    expect(
      tester.getBottomLeft(find.byKey(const ValueKey('field'))).dy,
      lessThanOrEqualTo(440),
    );
  });

  testWidgets(
    'update dialog three action buttons fit within narrow Android width without overflow',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues({});
      final storage = await StorageService.init();
      final service = UpdateService(
        storage: storage.updates,
        installer: _FakeUpdateInstaller(),
        currentTag: 'v0.19.602-selftest',
      );
      service.target = const UpdateTarget(UpdatePlatform.android, 'arm64-v8a');
      service.release = _sampleRelease();
      service.status = UpdateStatus.downloading;
      service.received = 2 * 1024 * 1024;
      service.total = 10 * 1024 * 1024;
      addTearDown(service.dispose);

      late BuildContext hostContext;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: ThemeData.dark(),
          builder: (context, child) =>
              M3ETheme(data: m3eThemeFrom(Theme.of(context)), child: child!),
          home: Scaffold(
            body: Builder(
              builder: (context) {
                hostContext = context;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      unawaited(showUpdateDialog(hostContext, service));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final dialogSurface = find
          .descendant(
            of: find.byType(FlutifyDialog),
            matching: find.byType(Container),
          )
          .first;
      var dialogRect = tester.getRect(dialogSurface);
      expect(dialogRect.left, greaterThanOrEqualTo(0));
      expect(dialogRect.right, lessThanOrEqualTo(360));

      for (final label in const ['Later', 'Skip this version', 'Cancel']) {
        final button = find.text(label);
        expect(button, findsOneWidget);
        expect(button.hitTestable(), findsOneWidget);
        final rect = tester.getRect(button);
        expect(rect.left, greaterThanOrEqualTo(dialogRect.left));
        expect(rect.right, lessThanOrEqualTo(dialogRect.right));
        expect(rect.top, greaterThanOrEqualTo(dialogRect.top));
        expect(rect.bottom, lessThanOrEqualTo(dialogRect.bottom));
      }

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(service.status, UpdateStatus.available);

      // Now in available state: Later, Skip this version, Download update.
      expect(tester.takeException(), isNull);
      dialogRect = tester.getRect(dialogSurface);
      for (final label in const [
        'Later',
        'Skip this version',
        'Download update',
      ]) {
        final button = find.text(label);
        expect(button, findsOneWidget);
        expect(button.hitTestable(), findsOneWidget);
        final rect = tester.getRect(button);
        expect(rect.left, greaterThanOrEqualTo(dialogRect.left));
        expect(rect.right, lessThanOrEqualTo(dialogRect.right));
      }

      await tester.tap(find.text('Later'));
      await tester.pumpAndSettle();
      expect(find.byType(FlutifyDialog), findsNothing);
    },
  );

  testWidgets(
    'dialog actions stay within bounds with long labels, large text scale, and hyper glass',
    (tester) async {
      tester.view.physicalSize = const Size(320, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      var tapped = '';
      const materials = [GlassMaterial.liquid, GlassMaterial.hyper];
      for (final material in materials) {
        tapped = '';
        final tokens = FlutifyTokens.from(
          AppearanceSettings(glassMaterial: material),
          const Color(0xFF1ED760),
        );
        final theme = ThemeData.dark().copyWith(extensions: [tokens]);

        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(1.25)),
              child: M3ETheme(
                data: m3eThemeFrom(Theme.of(context)),
                child: child!,
              ),
            ),
            home: Scaffold(
              body: FlutifyDialog(
                icon: const Icon(Icons.system_update_rounded),
                title: 'New version available v0.19.604-selftest',
                content: const Text('Release notes'),
                actions: [
                  AppButton.text(
                    onPressed: () => tapped = 'later',
                    child: const Text('Remind me later'),
                  ),
                  AppButton.text(
                    onPressed: () => tapped = 'skip',
                    child: const Text('Skip this version'),
                  ),
                  AppButton.filled(
                    onPressed: () => tapped = 'cancel',
                    child: const Text('Cancel download'),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final dialogRect = tester.getRect(find.byType(FlutifyDialog));
        for (final label in const [
          'Remind me later',
          'Skip this version',
          'Cancel download',
        ]) {
          final button = find.text(label);
          expect(button, findsOneWidget);
          expect(button.hitTestable(), findsOneWidget);
          final rect = tester.getRect(button);
          expect(rect.left, greaterThanOrEqualTo(dialogRect.left));
          expect(rect.right, lessThanOrEqualTo(dialogRect.right));
        }

        await tester.tap(find.text('Cancel download'));
        await tester.pumpAndSettle();
        expect(tapped, 'cancel');
      }
    },
  );
}

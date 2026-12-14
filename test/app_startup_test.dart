import 'dart:async';

import 'package:flutify_app/l10n/app_localizations.dart';
import 'package:flutify_app/ui/widgets/app_startup.dart';
import 'package:flutify_app/ui/widgets/flutify_progress.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // The test environment's system locale is en_US: the startup failure page
  // takes its copy from the system locale.
  final l10n = lookupAppLocalizations(const Locale('en'));
  testWidgets(
    'first frame is visible while initialization waits, then opens app',
    (tester) async {
      final pending = Completer<Widget>();
      await tester.pumpWidget(
        AppStartup(
          initialize: (report) {
            report('准备缓存目录');
            return pending.future;
          },
        ),
      );
      await tester.pump();
      expect(find.text('Flutify'), findsNothing);
      expect(find.text('准备缓存目录'), findsNothing);
      expect(_anySpinner, findsNothing);
      pending.complete(const MaterialApp(home: Text('Ready')));
      await tester.pumpAndSettle();
      expect(find.text('Ready'), findsOneWidget);
      expect(_anySpinner, findsNothing);
    },
  );

  testWidgets('startup failure shows phase and copies useful diagnostics', (
    tester,
  ) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await tester.pumpWidget(
      AppStartup(
        initialize: (report) async {
          report('准备缓存目录');
          throw StateError('cache unavailable');
        },
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(l10n.startupFailed('准备缓存目录')), findsOneWidget);
    expect(find.text('Bad state: cache unavailable'), findsOneWidget);
    expect(_anySpinner, findsNothing);
    // File I/O in readLogTail needs real async execution in a widget test.
    await tester.runAsync(() async {
      await tester.tap(find.text(l10n.startupCopyDiagnostics));
      for (var i = 0; copied == null && i < 100; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    expect(copied, contains('准备缓存目录'));
    expect(copied, contains('cache unavailable'));
  });

  testWidgets(
    'stalled initialization exposes diagnostics and can still finish',
    (tester) async {
      final pending = Completer<Widget>();
      await tester.pumpWidget(
        AppStartup(
          initialize: (report) {
            report('连接系统媒体控制');
            return pending.future;
          },
        ),
      );
      // Cold starts are slow on Xiaomi and similar devices: stay quiet for 60
      // seconds and show the stuck step only at 90 seconds
      await tester.pump(const Duration(seconds: 61));
      expect(find.text(l10n.startupCopyDiagnostics), findsNothing);
      expect(_anySpinner, findsNothing);
      await tester.pump(const Duration(seconds: 30));
      expect(
        find.textContaining(l10n.startupTimeout('连接系统媒体控制')),
        findsOneWidget,
      );
      expect(find.text(l10n.startupCopyDiagnostics), findsOneWidget);
      // The test environment is not Android and no restart action is given: do
      // not show `重新启动`
      expect(find.text(l10n.startupRestart), findsNothing);
      pending.complete(const MaterialApp(home: Text('Ready')));
      await tester.pumpAndSettle();
      expect(find.text('Ready'), findsOneWidget);
    },
  );

  testWidgets('stalled startup offers restart and logs how long it waited', (
    tester,
  ) async {
    final pending = Completer<Widget>();
    final logs = <String>[];
    final originalPrint = debugPrint;
    debugPrint = (message, {wrapWidth}) => logs.add(message ?? '');
    try {
      var restarts = 0;
      await tester.pumpWidget(
        AppStartup(
          watchdog: const Duration(seconds: 5),
          restart: () async => restarts++,
          initialize: (report) {
            report('Preparing runtime');
            return pending.future;
          },
        ),
      );
      await tester.pump(const Duration(seconds: 6));
      expect(
        find.textContaining(l10n.startupTimeout('Preparing runtime')),
        findsOneWidget,
      );
      expect(find.text(l10n.startupRestartHint), findsOneWidget);
      expect(
        logs,
        contains(startsWith('[Startup] Still at Preparing runtime after')),
      );
      await tester.tap(find.text(l10n.startupRestart));
      await tester.pump();
      await tester.tap(find.text(l10n.startupRestart));
      await tester.pump();
      expect(restarts, 1, reason: '重启进行中不重复触发');
      pending.complete(const MaterialApp(home: Text('Ready')));
      await tester.pumpAndSettle();
      expect(find.text('Ready'), findsOneWidget);
    } finally {
      debugPrint = originalPrint;
    }
  });

  testWidgets('each startup stage logs its duration', (tester) async {
    final logs = <String>[];
    final originalPrint = debugPrint;
    debugPrint = (message, {wrapWidth}) => logs.add(message ?? '');
    try {
      await tester.pumpWidget(
        AppStartup(
          initialize: (report) async {
            report('Preparing runtime');
            report('Loading settings');
            return const MaterialApp(home: Text('Ready'));
          },
        ),
      );
      await tester.pumpAndSettle();
      expect(
        logs,
        contains(matches(r'^\[Startup\] Preparing runtime took \d+ms$')),
      );
      expect(
        logs,
        contains(matches(r'^\[Startup\] Loading settings took \d+ms$')),
      );
      expect(logs, contains(matches(r'^\[Startup\] Ready in \d+ms$')));
    } finally {
      debugPrint = originalPrint;
    }
  });
}

/// No loading spinner (native or MD3E) should appear during startup.
final Finder _anySpinner = find.byWidgetPredicate(
  (w) =>
      w is CircularProgressIndicator ||
      w is FlutifySpinner ||
      w is FlutifyLoadingIndicator,
);

import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutify_app/ui/widgets/liquid_artwork_background.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget host({required bool animate, bool tickers = true}) => MaterialApp(
    home: TickerMode(
      enabled: tickers,
      child: SizedBox.expand(
        child: LiquidArtworkBackground(
          imageUrl: '',
          fallback: Colors.indigo,
          animate: animate,
        ),
      ),
    ),
  );

  /// Advances time without producing frames, to see whether anyone scheduled
  /// a new frame during that time.
  Future<bool> framesRequestedWithin(
    WidgetTester tester,
    Duration duration,
  ) async {
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.binding.delayed(duration);
    return tester.binding.hasScheduledFrame;
  }

  testWidgets(
    'can remove an initially paused background without starting a ticker',
    (tester) async {
      await tester.pumpWidget(host(animate: false));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.binding.hasScheduledFrame, isFalse);

      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(), isNull);
      expect(tester.binding.transientCallbackCount, 0);
    },
  );

  testWidgets('requests frames only when the phase advances, not every vsync', (
    tester,
  ) async {
    await tester.pumpWidget(host(animate: true));
    // No frame scheduled between two phase updates: high-refresh displays don't
    // repaint the whole window on every vsync
    expect(
      await framesRequestedWithin(tester, const Duration(milliseconds: 5)),
      isFalse,
    );
    // The phase advances after about 1/30 s, and only then is the next frame
    // scheduled
    expect(
      await framesRequestedWithin(tester, const Duration(milliseconds: 40)),
      isTrue,
    );
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('stops when paused or when tickers are muted, and resumes', (
    tester,
  ) async {
    await tester.pumpWidget(host(animate: true));
    expect(
      await framesRequestedWithin(tester, const Duration(milliseconds: 40)),
      isTrue,
    );

    await tester.pumpWidget(host(animate: false));
    expect(
      await framesRequestedWithin(tester, const Duration(milliseconds: 100)),
      isFalse,
    );

    await tester.pumpWidget(host(animate: true, tickers: false));
    expect(
      await framesRequestedWithin(tester, const Duration(milliseconds: 100)),
      isFalse,
    );

    await tester.pumpWidget(host(animate: true));
    expect(
      await framesRequestedWithin(tester, const Duration(milliseconds: 40)),
      isTrue,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });
  group('luminance', () {
    late List<Completer<ByteData?>> reads;

    setUp(() {
      reads = [];
      LiquidArtworkBackground.luminance.value = null;
      LiquidArtworkBackground.debugReadPixels = (_) {
        final read = Completer<ByteData?>();
        reads.add(read);
        return read.future;
      };
    });

    tearDown(() {
      LiquidArtworkBackground.debugReadPixels = null;
      LiquidArtworkBackground.luminance.value = null;
      PaintingBinding.instance.imageCache.clear();
    });

    // Put the cover in the image cache so the widget resolves it synchronously,
    // without network
    Future<void> preload(WidgetTester tester, String url) async {
      final image = (await tester.runAsync(
        () => createTestImage(width: 4, height: 4),
      ))!;
      final key = await ResizeImage(
        CachedNetworkImageProvider(url),
        width: 128,
      ).obtainKey(ImageConfiguration.empty);
      PaintingBinding.instance.imageCache.putIfAbsent(
        key,
        () => OneFrameImageStreamCompleter(
          SynchronousFuture(ImageInfo(image: image)),
        ),
      );
    }

    ByteData solid(int v) {
      final bytes = Uint8List(4 * 4 * 4);
      for (var i = 0; i < bytes.length; i += 4) {
        bytes[i] = bytes[i + 1] = bytes[i + 2] = v;
        bytes[i + 3] = 255;
      }
      return bytes.buffer.asByteData();
    }

    Widget background(String url, {required bool dark}) => MaterialApp(
      home: LiquidArtworkBackground(imageUrl: url, animate: false, dark: dark),
    );

    testWidgets(
      'an older measurement finishing late does not overwrite a newer one',
      (tester) async {
        await preload(tester, 'https://img/white');
        await preload(tester, 'https://img/black');
        await tester.pumpWidget(background('https://img/white', dark: true));
        expect(reads, hasLength(1));
        reads[0].complete(solid(255));
        await tester.pump();
        expect(LiquidArtworkBackground.luminance.value, closeTo(0.5, 1e-6));

        // Switch to light: resample the current (white) cover; before the result
        // comes back, switch to a black cover
        await tester.pumpWidget(background('https://img/white', dark: false));
        await tester.pumpWidget(background('https://img/black', dark: false));
        expect(reads, hasLength(3));
        reads[2].complete(solid(0));
        await tester.pump();
        expect(LiquidArtworkBackground.luminance.value, 0);
        // The white cover's sample returns later and must not overwrite the black
        // cover's brightness
        reads[1].complete(solid(255));
        await tester.pump();
        expect(LiquidArtworkBackground.luminance.value, 0);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 1));
      },
    );
  });
}

// The soft glass top fade has to be continuous: measured on real pixels, row
// by row. Verify also runs this with `flutter test --enable-impeller`, because
// Android blurs through Impeller and desktop through Skia.
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutify_app/core/utils/artwork_palette.dart';
import 'package:flutify_app/models/appearance.dart';
import 'package:flutify_app/theme/md3e_theme.dart';
import 'package:flutify_app/ui/screens/detail/widgets/collection_hero.dart';
import 'package:flutify_app/ui/widgets/hyper_surface.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

const _width = 60.0;
const _height = 132.0;
const _dpr = 3.0;

/// Vertical black and white stripes, 4dp each: the difference between the
/// brightest and the darkest pixel of a row is what is left of the content.
class _Stripes extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    for (var x = 0.0; x < size.width; x += 8) {
      canvas.drawRect(
        Rect.fromLTWH(x, 0, 4, size.height),
        Paint()..color = Colors.black,
      );
    }
  }

  @override
  bool shouldRepaint(_Stripes old) => false;
}

ThemeData _hyper(Brightness brightness, {bool powerSaving = false}) =>
    MD3ETheme.build(
      brightness,
      AppearanceSettings(
        glassMaterial: GlassMaterial.hyper,
        powerSaving: powerSaving,
      ),
      const Color(0xFF1ED760),
    );

/// What is left of the stripes in each physical row, 0 to 255.
Future<List<int>> _contrast(WidgetTester tester, GlobalKey key) async {
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  late ByteData data;
  late int width, height;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: _dpr);
    width = image.width;
    height = image.height;
    data = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    image.dispose();
  });
  return [
    for (var y = 0; y < height; y++)
      () {
        var lo = 255, hi = 0;
        // Away from the sides, where the blur mirrors the stripes
        for (var x = width ~/ 4; x < width * 3 ~/ 4; x++) {
          final v = data.getUint8((y * width + x) * 4 + 1);
          lo = math.min(lo, v);
          hi = math.max(hi, v);
        }
        return hi - lo;
      }(),
  ];
}

void main() {
  Future<List<int>> contrast(WidgetTester tester, Widget fade) async {
    tester.view.physicalSize = const Size(_width * _dpr, 200 * _dpr);
    tester.view.devicePixelRatio = _dpr;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        theme: _hyper(Brightness.light),
        home: RepaintBoundary(
          key: key,
          child: Stack(
            children: [
              Positioned.fill(child: CustomPaint(painter: _Stripes())),
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: _height,
                child: fade,
              ),
            ],
          ),
        ),
      ),
    );
    return _contrast(tester, key);
  }

  testWidgets('从上到下连续过渡，没有分段', (tester) async {
    final rows = await contrast(
      tester,
      const HyperProgressiveBlur(color: Colors.white),
    );
    final end = (_height * _dpr).round();
    debugPrint(
      '[fade] ${[for (var y = 0; y <= end + 6; y += 12) rows[y]].join(' ')}',
    );
    var steepest = 0;
    for (var y = 1; y < end + 6; y++) {
      final step = rows[y] - rows[y - 1];
      // Impeller's downsampled blur wobbles by a level or three
      expect(step, greaterThanOrEqualTo(-4), reason: '第 $y 行又变模糊了');
      steepest = math.max(steepest, step);
    }
    debugPrint('[fade] 相邻两行最大差 $steepest / 255');
    // The whole way from hidden to untouched takes about 190 rows; a visible
    // edge would be a jump of tens of levels within one row
    expect(steepest, lessThanOrEqualTo(6));
    expect(rows.first, lessThan(12), reason: '最上面几乎看不到内容');
    expect(rows[end + 2], 255, reason: '下面的内容不受影响');
  });

  testWidgets('渐显到一半时模糊还在，一样连续', (tester) async {
    final rows = await contrast(
      tester,
      const HyperProgressiveBlur(color: Colors.white, opacity: 0.5),
    );
    final end = (_height * _dpr).round();
    for (var y = 1; y < end + 6; y++) {
      expect((rows[y] - rows[y - 1]).abs(), lessThanOrEqualTo(6));
    }
    // Tint alone at half strength would leave 51% of the stripes
    expect(rows.first, lessThan(255 * 0.45));
  });

  for (final wide in [false, true]) {
    testWidgets('歌单标题栏收起后往下连续过渡（${wide ? '宽' : '窄'}布局）', (tester) async {
      ArtworkPalette.enabled = false;
      final size = wide ? const Size(900, 500) : const Size(390, 600);
      tester.view.physicalSize = size * _dpr;
      tester.view.devicePixelRatio = _dpr;
      addTearDown(tester.view.reset);
      final key = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: _hyper(Brightness.light),
          home: RepaintBoundary(
            key: key,
            child: Scaffold(
              body: CollectionTintScope(
                imageUrl: '',
                fallback: const Color(0xFF7A4A58),
                child: CustomScrollView(
                  slivers: [
                    const CollectionHero(
                      typeLabel: '',
                      title: '',
                      imageUrl: '',
                    ),
                    SliverToBoxAdapter(
                      child: CustomPaint(
                        painter: _Stripes(),
                        child: const SizedBox(height: 3000),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -700));
      await tester.pumpAndSettle();
      final rows = await _contrast(tester, key);
      const end = 64 + HyperAppBarBackground.overhang;
      for (var y = 1; y < (end + 10) * _dpr; y++) {
        expect(
          (rows[y] - rows[y - 1]).abs(),
          lessThanOrEqualTo(10),
          reason: '第 $y 行有分界',
        );
      }
      expect(rows.first, lessThan(12));
      expect(rows[((end + 2) * _dpr).round()], 255);
    });
  }

  testWidgets('AppBar 只在内容滑到下面时出现，回到顶部收起', (tester) async {
    Widget page({bool powerSaving = false}) => MaterialApp(
      theme: _hyper(Brightness.dark, powerSaving: powerSaving),
      home: Scaffold(
        extendBodyBehindAppBar: true,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          flexibleSpace: HyperAppBarBackground.appBar(),
        ),
        body: ListView(
          children: [
            // A sideways shelf inside the page doesn't count
            SizedBox(
              height: 200,
              child: ListView(
                key: const Key('shelf'),
                scrollDirection: Axis.horizontal,
                children: const [SizedBox(width: 3000)],
              ),
            ),
            const SizedBox(height: 3000),
          ],
        ),
      ),
    );
    final fade = find.byType(HyperProgressiveBlur);
    final filters = find.byType(BackdropFilter);

    await tester.pumpWidget(page());
    await tester.pumpAndSettle();
    expect(filters, findsNothing);

    await tester.drag(find.byKey(const Key('shelf')), const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(filters, findsNothing);

    await tester.dragFrom(const Offset(300, 500), const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(filters, findsNWidgets(HyperProgressiveBlur.radii.length));
    expect(
      tester.getSize(fade).height,
      kToolbarHeight + HyperAppBarBackground.overhang,
    );

    await tester.dragFrom(const Offset(300, 300), const Offset(0, 400));
    await tester.pumpAndSettle();
    expect(filters, findsNothing);

    // Battery saver: a plain bar, no taller than the bar
    await tester.pumpWidget(page(powerSaving: true));
    await tester.pumpAndSettle();
    expect(filters, findsNothing);
    expect(
      tester
          .getSize(
            find.descendant(
              of: find.byType(HyperAppBarBackground),
              matching: find.byType(ColoredBox),
            ),
          )
          .height,
      kToolbarHeight,
    );
  });
}

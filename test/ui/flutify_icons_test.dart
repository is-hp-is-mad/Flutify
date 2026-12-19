import 'dart:ui' as ui;

import 'package:flutify_app/ui/widgets/flutify_icons.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Sample points in the font's 512-unit glyph space (y up): the centers of the
/// eleven dots (the fourth one is the dot the stock glyph draws twice), three
/// points on the rounded corner, and four empty spots.
const _dots = [
  (85, 85),
  (170, 85),
  (256, 85),
  (341, 85),
  (426, 85),
  (85, 170),
  (85, 256),
  (85, 341),
  (85, 426),
  (170, 426),
  (426, 170),
];
const _corner = [(256, 426), (426, 256), (400, 400)];
const _gaps = [(128, 85), (298, 85), (256, 256), (430, 430)];

void main() {
  testWidgets('圆角图标：字体能载入，十一个点和圆角都画出来', (tester) async {
    await tester.runAsync(() async {
      final loader = FontLoader('FlutifyIcons')
        ..addFont(rootBundle.load('assets/fonts/FlutifyIcons.otf'));
      await loader.load();
    });

    const size = 128.0;
    final key = GlobalKey();
    await tester.pumpWidget(
      Center(
        child: RepaintBoundary(
          key: key,
          child: const ColoredBox(
            color: Color(0xFFFFFFFF),
            child: Icon(
              FlutifyIcons.roundedCorner,
              size: size,
              color: Color(0xFF000000),
              textDirection: TextDirection.ltr,
            ),
          ),
        ),
      ),
    );

    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await boundary.toImage();
      final bytes = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      expect(image.width, size);
      expect(image.height, size);
      int red((int, int) point) {
        final x = point.$1 * image.width ~/ 512;
        final y = image.height - 1 - point.$2 * image.height ~/ 512;
        return bytes.getUint8((y * image.width + x) * 4);
      }

      for (final point in [..._dots, ..._corner]) {
        expect(red(point), lessThan(96), reason: '$point should be inked');
      }
      for (final point in _gaps) {
        expect(red(point), greaterThan(160), reason: '$point should be blank');
      }
      image.dispose();
    });
  });
}

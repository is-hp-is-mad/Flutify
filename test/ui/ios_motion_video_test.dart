import 'package:flutify_app/ui/widgets/motion_video.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('feed reveals a sized texture, pauses and releases it', (
    tester,
  ) async {
    const channel = MethodChannel('com.flutify/motion_video');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return call.method == 'create' ? 0 : null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    Widget feed({bool playing = true, bool active = true}) => Directionality(
      textDirection: TextDirection.ltr,
      child: MotionVideo(
        url: 'https://example.invalid/clip.mp4',
        placeholder: const ColoredBox(color: Colors.black),
        playing: playing,
        active: active,
      ),
    );

    await tester.pumpWidget(feed());
    await tester.pump();
    expect(calls.single.method, 'create');
    expect(find.byType(Texture), findsNothing);
    for (final event in ['size', 'ready']) {
      await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(
          MethodCall(event, {'id': 0, 'width': 360, 'height': 640}),
        ),
        (_) {},
      );
    }
    await tester.pumpAndSettle();
    expect(tester.widget<Texture>(find.byType(Texture)).textureId, 0);
    expect(
      tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity,
      0,
    );
    await tester.pumpWidget(feed(playing: false));
    expect(calls.last.method, 'setPlaying');
    expect(calls.last.arguments['playing'], false);
    await tester.pumpWidget(feed(active: false));
    expect(calls.last.method, 'dispose');
    expect(find.byType(Texture), findsNothing);
  });
}

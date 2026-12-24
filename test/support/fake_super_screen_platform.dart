import 'dart:async';

import 'package:flutify_app/services/super_screen/super_screen_channel.dart';
import 'package:flutify_app/services/super_screen/super_screen_state.dart';

/// In-memory native side of the super screen: a phone with its main display,
/// an external one and a rear display.
class FakeSuperScreenPlatform implements SuperScreenPlatform {
  final StreamController<SuperScreenEvent> controller =
      StreamController.broadcast();

  List<SuperScreenDisplay> connected = const [
    SuperScreenDisplay(
      id: 'main',
      name: '',
      width: 2608,
      height: 1200,
      current: true,
    ),
    SuperScreenDisplay(
      id: 'external:TV',
      name: 'TV',
      width: 1920,
      height: 1080,
    ),
    SuperScreenDisplay(
      id: 'rear',
      name: '',
      width: 976,
      height: 596,
      rear: true,
    ),
  ];

  final Set<String> opened = {};
  final Map<String, List<SuperScreenMessage>> sent = {};
  bool refuse = false;

  /// Holds back [open] until completed.
  Completer<void>? gate;

  @override
  Stream<SuperScreenEvent> get events => controller.stream;

  @override
  Future<List<SuperScreenDisplay>> displays() async => connected;

  @override
  Future<bool> open(String id) async {
    await gate?.future;
    if (refuse) return false;
    opened.add(id);
    return true;
  }

  @override
  Future<void> close(String id) async => opened.remove(id);

  @override
  Future<void> send(String id, SuperScreenMessage message) async =>
      (sent[id] ??= []).add(message);
}

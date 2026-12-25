import '../services/super_screen/super_screen_channel.dart';
import '../services/super_screen/super_screen_state.dart';

/// Lists the one display of a CI machine twice, as the app's own and as
/// [other], so that the self test runs the real native side without a second
/// monitor.
class MockSuperScreenPlatform implements SuperScreenPlatform {
  static const String other = 'self-test-other';

  final SuperScreenPlatform _native = MethodChannelSuperScreen();
  String _id = '';

  /// How many times the view on [other] has started.
  int started = 0;

  @override
  late final Stream<SuperScreenEvent> events = _native.events
      .map(
        (event) => switch (event) {
          SuperScreenReady() => const SuperScreenReady(other),
          SuperScreenClosed() => const SuperScreenClosed(other),
          _ => event,
        },
      )
      .map((event) {
        if (event is SuperScreenReady) started++;
        return event;
      })
      .asBroadcastStream();

  @override
  Future<List<SuperScreenDisplay>> displays() async {
    final display = (await _native.displays()).firstOrNull;
    if (display == null) return const [];
    _id = display.id;
    SuperScreenDisplay copy(String id, {bool current = false}) =>
        SuperScreenDisplay(
          id: id,
          name: display.name,
          width: display.width,
          height: display.height,
          current: current,
        );
    return [copy(display.id, current: true), copy(other)];
  }

  @override
  Future<bool> open(String id) => _native.open(_id);

  @override
  Future<void> close(String id) => _native.close(_id);

  @override
  Future<void> send(String id, SuperScreenMessage message) =>
      _native.send(_id, message);
}

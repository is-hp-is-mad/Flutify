import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'super_screen_state.dart';

/// A display the super screen can appear on.
@immutable
class SuperScreenDisplay {
  /// Stable enough to remember between runs (device name / display id).
  final String id;
  final String name;

  /// Size in physical pixels.
  final int width;
  final int height;

  /// Flutify's own window is on this display.
  final bool current;

  /// The small display on the back of a phone.
  final bool rear;

  const SuperScreenDisplay({
    required this.id,
    required this.name,
    required this.width,
    required this.height,
    this.current = false,
    this.rear = false,
  });

  static SuperScreenDisplay? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    if (id is! String || id.isEmpty) return null;
    int number(String key) => raw[key] is int ? raw[key] as int : 0;
    return SuperScreenDisplay(
      id: id,
      name: raw['name'] is String ? raw['name'] as String : '',
      width: number('width'),
      height: number('height'),
      current: raw['current'] == true,
      rear: raw['rear'] == true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SuperScreenDisplay &&
      other.id == id &&
      other.name == name &&
      other.width == width &&
      other.height == height &&
      other.current == current &&
      other.rear == rear;

  @override
  int get hashCode => Object.hash(id, name, width, height, current, rear);
}

/// What the native side reports about the other displays.
sealed class SuperScreenEvent {
  const SuperScreenEvent();
}

/// A display was plugged in, removed or resized.
class SuperScreenDisplaysChanged extends SuperScreenEvent {
  const SuperScreenDisplaysChanged();
}

/// The displays were switched off to save power, or are on again. Only
/// reported where sleeping displays count as disconnected.
class SuperScreenSleep extends SuperScreenEvent {
  final bool asleep;
  const SuperScreenSleep({required this.asleep});
}

/// The view on display [id] runs and waits for its content. Also sent when it
/// was opened from outside the app (adb on a phone's rear display).
class SuperScreenReady extends SuperScreenEvent {
  final String id;
  const SuperScreenReady(this.id);
}

/// The view on display [id] is gone: closed there, or the display was
/// unplugged.
class SuperScreenClosed extends SuperScreenEvent {
  final String id;
  const SuperScreenClosed(this.id);
}

/// What the user can do on the super screen, on whichever display.
enum SuperScreenCommand { exit, toggle, next, previous }

/// The user gave [command] on another display.
class SuperScreenCommanded extends SuperScreenEvent {
  final SuperScreenCommand command;
  const SuperScreenCommanded(this.command);
}

/// Native side of the super screen: lists displays and shows a view on each
/// chosen one (tests use an in-memory implementation).
abstract class SuperScreenPlatform {
  Stream<SuperScreenEvent> get events;

  Future<List<SuperScreenDisplay>> displays();

  /// Shows a view on display [id]; false when that fails or the system
  /// refuses.
  Future<bool> open(String id);

  Future<void> close(String id);

  /// Sends [message] to the view on display [id].
  Future<void> send(String id, SuperScreenMessage message);
}

/// MethodChannel `flutify/super_screen`; see SuperScreenPlugin.kt (Android),
/// super_screen.cpp (Windows), SuperScreenChannel.swift (macOS) and
/// super_screen.cc (Linux).
///
/// Each view runs its own Flutter engine with the argument
/// [mirrorArgument]; the native side only carries the messages between the
/// engines and never looks into them.
class MethodChannelSuperScreen implements SuperScreenPlatform {
  static const MethodChannel _channel = MethodChannel('flutify/super_screen');

  /// Command-line argument that makes `main` run only the super screen view.
  static const String mirrorArgument = '--super-screen-mirror';

  final StreamController<SuperScreenEvent> _events =
      StreamController.broadcast();

  MethodChannelSuperScreen() {
    _channel.setMethodCallHandler((call) async {
      // The command for 'command', the display for everything else.
      final id = call.arguments is String ? call.arguments as String : '';
      switch (call.method) {
        case 'displaysChanged':
          _events.add(const SuperScreenDisplaysChanged());
        case 'sleep':
          _events.add(const SuperScreenSleep(asleep: true));
        case 'wake':
          _events.add(const SuperScreenSleep(asleep: false));
        case 'ready':
          _events.add(SuperScreenReady(id));
        case 'closed':
          _events.add(SuperScreenClosed(id));
        case 'command':
          final command = SuperScreenCommand.values.asNameMap()[id];
          if (command != null) _events.add(SuperScreenCommanded(command));
      }
    });
  }

  @override
  Stream<SuperScreenEvent> get events => _events.stream;

  @override
  Future<List<SuperScreenDisplay>> displays() async {
    final raw = await _invoke<List<Object?>>('displays');
    return [
      for (final item in raw ?? const <Object?>[])
        ?SuperScreenDisplay.fromMap(item),
    ];
  }

  @override
  Future<bool> open(String id) async =>
      await _invoke<bool>('open', id) ?? false;

  @override
  Future<void> close(String id) => _invoke<void>('close', id);

  @override
  Future<void> send(String id, SuperScreenMessage message) =>
      _invoke<void>('send', {'id': id, 'message': message});

  Future<T?> _invoke<T>(String method, [Object? arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e) {
      debugPrint('[super_screen] $method failed: $e');
      return null;
    }
  }
}

/// The other end: used inside the engine behind another display.
class SuperScreenMirrorChannel {
  static const MethodChannel _channel = MethodChannel(
    'flutify/super_screen_mirror',
  );

  /// Starts feeding [state] and tells the app that this view is ready.
  void attach(SuperScreenState state) {
    _channel.setMethodCallHandler((call) async {
      final message = call.arguments;
      if (call.method == 'message' && message is Map) state.apply(message);
    });
    unawaited(_tell('ready'));
  }

  Future<void> command(SuperScreenCommand command) =>
      _tell('command', command.name);

  Future<void> _tell(String event, [String? argument]) async {
    try {
      await _channel.invokeMethod<void>(event, argument);
    } on MissingPluginException {
      // Widget tests.
    }
  }
}

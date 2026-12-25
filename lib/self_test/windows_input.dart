import 'dart:ffi';

/// Presses real keys and mouse buttons on the Windows desktop, for the part of
/// the self test that happens outside the app's own window.
class WindowsInput {
  WindowsInput() : this._(DynamicLibrary.open('user32.dll'));

  WindowsInput._(DynamicLibrary user32)
    : _key = user32
          .lookupFunction<
            Void Function(Uint8, Uint8, Uint32, IntPtr),
            void Function(int, int, int, int)
          >('keybd_event'),
      _move = user32
          .lookupFunction<
            Int32 Function(Int32, Int32),
            int Function(int, int)
          >('SetCursorPos'),
      _mouse = user32
          .lookupFunction<
            Void Function(Uint32, Uint32, Uint32, Uint32, IntPtr),
            void Function(int, int, int, int, int)
          >('mouse_event');

  final void Function(int, int, int, int) _key;
  final int Function(int, int) _move;
  final void Function(int, int, int, int, int) _mouse;

  Future<void> escape() async {
    _key(0x1B, 1, 0, 0);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    _key(0x1B, 1, 2, 0);
  }

  /// Presses at ([x], [y]) in screen pixels and lets go after [hold].
  Future<void> press(
    int x,
    int y, {
    bool right = false,
    Duration hold = const Duration(milliseconds: 60),
  }) async {
    _move(x, y);
    _mouse(right ? 0x08 : 0x02, 0, 0, 0, 0);
    await Future<void>.delayed(hold);
    _mouse(right ? 0x10 : 0x04, 0, 0, 0, 0);
  }
}

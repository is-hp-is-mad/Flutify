/// Performance diagnostic switches, only for tracking down sources of dropped
/// frames. All are off by default, so normal builds behave the same.
///
/// Turn them on with `--dart-define`, e.g.:
///   flutter build apk --release --dart-define=FLUTIFY_PERF_NO_BACKDROP=true
///
/// Each switch removes exactly one kind of cost; turn them on one at a time
/// on a real device and compare to find the main culprit.
abstract final class PerfFlags {
  /// No [LiquidGlass] applies a BackdropFilter any more (copies and blurs what
  /// is below on every frame).
  static const noBackdrop = bool.fromEnvironment('FLUTIFY_PERF_NO_BACKDROP');

  /// The lyrics list drops the full offscreen mask (ShaderMask) that fades its
  /// top and bottom edges.
  static const noLyricsMask = bool.fromEnvironment(
    'FLUTIFY_PERF_NO_LYRICS_MASK',
  );

  /// The native Android flowing background stays on a static frame instead of
  /// producing frames continuously.
  static const staticBackground = bool.fromEnvironment(
    'FLUTIFY_PERF_STATIC_BG',
  );

  /// Shows Flutter's built-in GPU / UI frame time overlay (also works in
  /// release builds).
  static const overlay = bool.fromEnvironment('FLUTIFY_PERF_OVERLAY');
}

import 'dart:io' show HttpDate;

/// Device clock offsets below this are ignored: the web player TOTP window is
/// 30 s and token expiry has its own leeway, so only a clearly wrong clock
/// matters.
const int clockSkewThresholdMs = 120 * 1000;

/// Rough offset of Spotify's clock from the device clock (server minus
/// local, in ms), or 0 when the difference is small. Network delay is not
/// compensated: an approximate value is enough here (same rule as the Rust
/// core's `clock_offset_ms`).
int clockOffsetMs(int serverMs, int localMs) {
  final offset = serverMs - localMs;
  return offset.abs() > clockSkewThresholdMs ? offset : 0;
}

/// Server time from an HTTP `Date` header in Unix ms, or null when missing
/// or malformed.
int? httpDateMs(String? date) {
  if (date == null) return null;
  try {
    return HttpDate.parse(date).millisecondsSinceEpoch;
  } catch (_) {
    return null;
  }
}

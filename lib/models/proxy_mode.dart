/// Network proxy mode (Settings -> "Network").
///
/// Kept in its own pure Dart file (no Flutter dependency): the command-line
/// probes (tool/) need to go online through [NetworkProxy] / access points,
/// and importing this enum from app_preferences.dart would drag in the whole
/// Flutter dependency chain.
enum ProxyMode { system, none, manual }

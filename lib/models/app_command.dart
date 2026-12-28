/// Commands the system sends to Flutify from outside its window (jump list,
/// Dock menu, ...). They travel as `flutify:<name>` over the same path as
/// `spotify:` links.
enum AppCommand {
  toggle,
  next,
  previous;

  static const String scheme = 'flutify:';

  String get uri => '$scheme$name';

  static AppCommand? parse(String raw) {
    if (!raw.startsWith(scheme)) return null;
    final name = raw.substring(scheme.length);
    return values.where((c) => c.name == name).firstOrNull;
  }
}

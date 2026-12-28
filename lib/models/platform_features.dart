import 'package:flutter/foundation.dart';

/// Switches for what Flutify adds to the system outside its own window. Each
/// platform only shows the ones it has.
///
/// Stored as the nested `platformFeatures` object of `AppPreferences`; a
/// missing or mistyped field falls back to its default.
@immutable
class PlatformFeatures {
  /// Linux: media card of the desktop, media keys and headset buttons (MPRIS).
  final bool mediaControls;

  /// Playback controls and recently played on the app icon: Windows jump
  /// list, macOS Dock menu.
  final bool iconMenu;

  /// macOS: small player in the menu bar. Off by default because it takes up
  /// space there.
  final bool menuBarPlayer;

  const PlatformFeatures({
    this.mediaControls = true,
    this.iconMenu = true,
    this.menuBarPlayer = false,
  });

  static const PlatformFeatures defaults = PlatformFeatures();

  PlatformFeatures copyWith({
    bool? mediaControls,
    bool? iconMenu,
    bool? menuBarPlayer,
  }) => PlatformFeatures(
    mediaControls: mediaControls ?? this.mediaControls,
    iconMenu: iconMenu ?? this.iconMenu,
    menuBarPlayer: menuBarPlayer ?? this.menuBarPlayer,
  );

  Map<String, Object?> toJson() => {
    'mediaControls': mediaControls,
    'iconMenu': iconMenu,
    'menuBarPlayer': menuBarPlayer,
  };

  factory PlatformFeatures.fromJson(Object? json) {
    const d = defaults;
    if (json is! Map) return d;
    bool flag(String key, bool fallback) {
      final value = json[key];
      return value is bool ? value : fallback;
    }

    return PlatformFeatures(
      mediaControls: flag('mediaControls', d.mediaControls),
      iconMenu: flag('iconMenu', d.iconMenu),
      menuBarPlayer: flag('menuBarPlayer', d.menuBarPlayer),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PlatformFeatures &&
      other.mediaControls == mediaControls &&
      other.iconMenu == iconMenu &&
      other.menuBarPlayer == menuBarPlayer;

  @override
  int get hashCode => Object.hash(mediaControls, iconMenu, menuBarPlayer);
}

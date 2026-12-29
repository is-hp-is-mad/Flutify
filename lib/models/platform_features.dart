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

  /// Shortcuts and recently played on the app icon: Windows jump list, macOS
  /// Dock menu, long press on Android and iOS.
  final bool iconMenu;

  /// macOS: small player in the menu bar. Off by default because it takes up
  /// space there.
  final bool menuBarPlayer;

  /// Android 14+: the page below shows while the back gesture is held.
  final bool backPreview;

  /// Android 16+: lyrics in a live notification and its status bar chip. iOS
  /// 17+: on the lock screen and in the Dynamic Island. Off by default because
  /// it comes on top of the system's own player.
  final bool liveLyrics;

  const PlatformFeatures({
    this.mediaControls = true,
    this.iconMenu = true,
    this.menuBarPlayer = false,
    this.backPreview = true,
    this.liveLyrics = false,
  });

  static const PlatformFeatures defaults = PlatformFeatures();

  PlatformFeatures copyWith({
    bool? mediaControls,
    bool? iconMenu,
    bool? menuBarPlayer,
    bool? backPreview,
    bool? liveLyrics,
  }) => PlatformFeatures(
    mediaControls: mediaControls ?? this.mediaControls,
    iconMenu: iconMenu ?? this.iconMenu,
    menuBarPlayer: menuBarPlayer ?? this.menuBarPlayer,
    backPreview: backPreview ?? this.backPreview,
    liveLyrics: liveLyrics ?? this.liveLyrics,
  );

  Map<String, Object?> toJson() => {
    'mediaControls': mediaControls,
    'iconMenu': iconMenu,
    'menuBarPlayer': menuBarPlayer,
    'backPreview': backPreview,
    'liveLyrics': liveLyrics,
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
      backPreview: flag('backPreview', d.backPreview),
      liveLyrics: flag('liveLyrics', d.liveLyrics),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PlatformFeatures &&
      other.mediaControls == mediaControls &&
      other.iconMenu == iconMenu &&
      other.menuBarPlayer == menuBarPlayer &&
      other.backPreview == backPreview &&
      other.liveLyrics == liveLyrics;

  @override
  int get hashCode => Object.hash(
    mediaControls,
    iconMenu,
    menuBarPlayer,
    backPreview,
    liveLyrics,
  );
}

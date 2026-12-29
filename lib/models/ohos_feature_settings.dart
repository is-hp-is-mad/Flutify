import 'package:flutter/foundation.dart';

/// Switches of the features only HarmonyOS has.
///
/// Stored as the nested `ohosFeatures` object of `AppPreferences`; a missing
/// or mistyped field falls back to its default. A switch says what the user
/// wants, not what the system can do: see `OhosFeatures.supports`.
@immutable
class OhosFeatureSettings {
  /// Moves the player's buttons to the side of the hand holding the phone.
  final bool holdingHand;

  /// Lyrics in the system's playback controls.
  final bool controlCenterLyrics;

  /// The system's own floating lyrics, on top of other apps.
  final bool desktopLyrics;

  /// Opens the super lyrics when the phone is stood up while playing.
  final bool standLyrics;

  /// Offers the current track to the user's other HarmonyOS devices.
  final bool continuation;

  const OhosFeatureSettings({
    this.holdingHand = true,
    this.controlCenterLyrics = true,
    this.desktopLyrics = false,
    this.standLyrics = false,
    this.continuation = true,
  });

  static const OhosFeatureSettings defaults = OhosFeatureSettings();

  OhosFeatureSettings copyWith({
    bool? holdingHand,
    bool? controlCenterLyrics,
    bool? desktopLyrics,
    bool? standLyrics,
    bool? continuation,
  }) => OhosFeatureSettings(
    holdingHand: holdingHand ?? this.holdingHand,
    controlCenterLyrics: controlCenterLyrics ?? this.controlCenterLyrics,
    desktopLyrics: desktopLyrics ?? this.desktopLyrics,
    standLyrics: standLyrics ?? this.standLyrics,
    continuation: continuation ?? this.continuation,
  );

  Map<String, dynamic> toJson() => {
    'holdingHand': holdingHand,
    'controlCenterLyrics': controlCenterLyrics,
    'desktopLyrics': desktopLyrics,
    'standLyrics': standLyrics,
    'continuation': continuation,
  };

  factory OhosFeatureSettings.fromJson(Object? json) {
    if (json is! Map) return defaults;
    bool flag(String key, bool fallback) {
      final value = json[key];
      return value is bool ? value : fallback;
    }

    return OhosFeatureSettings(
      holdingHand: flag('holdingHand', defaults.holdingHand),
      controlCenterLyrics: flag(
        'controlCenterLyrics',
        defaults.controlCenterLyrics,
      ),
      desktopLyrics: flag('desktopLyrics', defaults.desktopLyrics),
      standLyrics: flag('standLyrics', defaults.standLyrics),
      continuation: flag('continuation', defaults.continuation),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is OhosFeatureSettings &&
      other.holdingHand == holdingHand &&
      other.controlCenterLyrics == controlCenterLyrics &&
      other.desktopLyrics == desktopLyrics &&
      other.standLyrics == standLyrics &&
      other.continuation == continuation;

  @override
  int get hashCode => Object.hash(
    holdingHand,
    controlCenterLyrics,
    desktopLyrics,
    standLyrics,
    continuation,
  );
}

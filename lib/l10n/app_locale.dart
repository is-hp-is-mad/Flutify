import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import '../models/app_preferences.dart';
import 'app_localizations.dart';

/// App language configuration (used by MaterialApp).
///
/// Rules:
/// * Simplified Chinese by default; Traditional Chinese, English, Japanese or
///   follow system are available ([localeFor]).
///   Following the system recognizes Chinese scripts and regions; unsupported
///   languages fall back to Simplified Chinese.
/// * Global*Localizations make system widgets (date picker, text selection
///   menu, Tooltip, back button, etc.) switch along with it.
/// * The language actually in effect is written back by [resolved] and
///   determines the Accept-Language sent to Spotify.
class AppLocale {
  AppLocale._();

  /// The fixed language for the preference; returns null when following the
  /// system, leaving MaterialApp to resolve it from the system language.
  static Locale? localeFor(AppLanguage language) => switch (language) {
    AppLanguage.system => null,
    AppLanguage.zh => const Locale.fromSubtags(
      languageCode: 'zh',
      scriptCode: 'Hans',
    ),
    AppLanguage.zhHant => const Locale.fromSubtags(
      languageCode: 'zh',
      scriptCode: 'Hant',
    ),
    AppLanguage.en => const Locale('en'),
    AppLanguage.ja => const Locale('ja'),
  };

  static String _spotifyLanguage = 'zh-CN';

  /// Accept-Language for Spotify requests: zh-CN Simplified, zh-TW
  /// Traditional, en English, ja Japanese.
  /// The server uses it to localize home greetings, section titles, filter
  /// chips and other copy.
  static String get spotifyLanguage => _spotifyLanguage;

  /// Called once the UI language is settled (inside MaterialApp.builder);
  /// returns whether it changed.
  static bool resolved(Locale locale) {
    final traditional =
        locale.scriptCode == 'Hant' ||
        const ['TW', 'HK', 'MO'].contains(locale.countryCode);
    final next = locale.languageCode == 'zh'
        ? (traditional ? 'zh-TW' : 'zh-CN')
        : locale.languageCode == 'ja'
        ? 'ja'
        : 'en';
    if (next == _spotifyLanguage) return false;
    _spotifyLanguage = next;
    return true;
  }

  /// All supported languages (matching the generated AppLocalizations); zh
  /// comes first, so Chinese is the fallback when no system language matches.
  static const List<Locale> supportedLocales = [
    Locale('zh'),
    Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
    Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
    Locale.fromSubtags(
      languageCode: 'zh',
      scriptCode: 'Hant',
      countryCode: 'TW',
    ),
    Locale.fromSubtags(
      languageCode: 'zh',
      scriptCode: 'Hant',
      countryCode: 'HK',
    ),
    Locale.fromSubtags(
      languageCode: 'zh',
      scriptCode: 'Hant',
      countryCode: 'MO',
    ),
    Locale('en'),
    Locale('ja'),
  ];

  /// App strings + Material / Cupertino / Widgets system strings.
  static const List<LocalizationsDelegate<dynamic>> delegates = [
    AppLocalizations.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
  ];
}

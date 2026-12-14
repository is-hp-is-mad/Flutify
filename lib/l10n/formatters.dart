import 'package:intl/intl.dart';

import 'app_localizations.dart';

/// Formatting for times, numbers and greetings. Strings with units come from
/// [AppLocalizations] in the current language.
class Formatters {
  Formatters._();

  /// Format milliseconds into mm:ss or hh:mm:ss
  static String formatDurationMs(int? milliseconds) {
    if (milliseconds == null || milliseconds <= 0) return '0:00';
    return formatDuration(Duration(milliseconds: milliseconds));
  }

  /// Format Duration into mm:ss or hh:mm:ss
  static String formatDuration(Duration duration) {
    final hours = duration.inHours;
    final minutes = duration.inMinutes.remainder(60);
    final seconds = duration.inSeconds.remainder(60);

    if (hours > 0) {
      return '$hours:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
    }
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  /// Total playlist / album duration: `1 小时 23 分钟` once it reaches an
  /// hour, otherwise `23 分 12 秒` (Spotify format).
  static String formatLongDuration(AppLocalizations l10n, int milliseconds) {
    final d = Duration(milliseconds: milliseconds);
    final hours = d.inHours;
    final minutes = d.inMinutes.remainder(60);
    if (hours > 0) return l10n.durationHoursMinutes(hours, minutes);
    return l10n.durationMinutesSeconds(minutes, d.inSeconds.remainder(60));
  }

  /// Compact numbers (follower counts, etc.).
  ///
  /// Chinese rolls over at `万` / `亿` with a half-width space between number
  /// and unit (`1.2 万`, `3.4 亿`), and uses thousands separators below ten
  /// thousand (8,532); other languages use intl's compact format (1.2M).
  static String formatCompactNumber(AppLocalizations l10n, int? number) {
    final n = number ?? 0;
    if (!l10n.localeName.startsWith('zh')) {
      return NumberFormat.compact(locale: l10n.localeName).format(n);
    }
    if (n < 10000) return NumberFormat.decimalPattern('zh').format(n);
    // Traditional Chinese uses `萬 / 億`
    final hant = l10n.localeName.contains('Hant');
    final (value, unit) = n < 100000000
        ? (n / 10000, hant ? '萬' : '万')
        : (n / 100000000, hant ? '億' : '亿');
    // Keep one decimal place, dropping ".0" for whole numbers
    final text = value >= 100
        ? value.round().toString()
        : value.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '');
    return '$text $unit';
  }

  /// Spotify release date (precision may be year / year-month /
  /// year-month-day) -> a date in the current language, e.g. `2020年3月20日`.
  /// Returned unchanged if it cannot be parsed. Date symbols are loaded by
  /// GlobalMaterialLocalizations.
  static String formatReleaseDate(AppLocalizations l10n, String raw) {
    final parts = raw.split('-').map(int.tryParse).toList();
    if (parts.isEmpty || parts.contains(null)) return raw;
    final date = DateTime(
      parts[0]!,
      parts.length > 1 ? parts[1]! : 1,
      parts.length > 2 ? parts[2]! : 1,
    );
    try {
      return switch (parts.length) {
        1 => DateFormat.y(l10n.localeName).format(date),
        2 => DateFormat.yMMMM(l10n.localeName).format(date),
        _ => DateFormat.yMMMMd(l10n.localeName).format(date),
      };
    } catch (_) {
      return raw;
    }
  }

  /// Home greeting: good morning before 12:00, good afternoon before 18:00,
  /// good evening otherwise.
  static String getGreeting(AppLocalizations l10n) {
    final hour = DateTime.now().hour;
    if (hour < 12) return l10n.greetingMorning;
    if (hour < 18) return l10n.greetingAfternoon;
    return l10n.greetingEvening;
  }
}

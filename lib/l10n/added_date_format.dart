import 'package:intl/intl.dart';

import 'app_localizations.dart';

/// Text for the "Date added" column (matching the Spotify desktop app):
/// - today -> "Today";
/// - 1-6 days -> "3 days ago";
/// - 1-4 weeks -> "2 weeks ago";
/// - earlier -> the full date (`2026年9月1日` / "Sep 1, 2026").
///
/// Counted in calendar days (added at 11 PM last night shows as "1 day ago"
/// today).
class AddedDateFormat {
  AddedDateFormat._();

  static String format(
    AppLocalizations l10n,
    DateTime addedAt, {
    DateTime? now,
  }) {
    final today = _day(now ?? DateTime.now());
    final local = addedAt.toLocal();
    final days = today.difference(_day(local)).inDays;
    if (days <= 0) return l10n.addedToday;
    if (days < 7) return l10n.addedDaysAgo(days);
    if (days < 35) return l10n.addedWeeksAgo(days ~/ 7);
    return DateFormat.yMMMd(l10n.localeName).format(local);
  }

  // UTC midnight: the day difference stays an integer across DST changes
  static DateTime _day(DateTime t) => DateTime.utc(t.year, t.month, t.day);
}

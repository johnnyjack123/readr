import 'package:intl/intl.dart';

import '../../l10n/l10n.dart';

/// Locale-aware formatting helpers; they follow the app language
/// ([L10n.current]).
abstract final class Fmt {
  static AppLocalizations get _l => L10n.current;

  static String get _locale => _l.localeName;

  static String date(DateTime d) => DateFormat(_l.fmtDatePattern, _locale).format(d);

  static String dateMs(int ms) => date(DateTime.fromMillisecondsSinceEpoch(ms));

  /// Abbreviated weekday ("Mon" / "Mo").
  static String weekday(DateTime d) => DateFormat('ccc', _locale).format(d).replaceAll('.', '');

  /// Abbreviated month ("Jan" / "Mär").
  static String month(int month) => DateFormat('LLL', _locale).format(DateTime(2000, month)).replaceAll('.', '');

  /// Formats free-form publication dates ("2021-03-04", "1997", ISO stamps).
  static String? published(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(raw);
    if (m != null) return date(DateTime(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!)));
    final y = RegExp(r'^\d{4}').firstMatch(raw);
    return y?.group(0) ?? raw;
  }

  static String duration(int seconds) {
    if (seconds < 60) return seconds <= 0 ? _l.fmtMinutes(0) : _l.fmtUnderAMinute;
    final h = seconds ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    if (h == 0) return _l.fmtMinutes(m);
    return m == 0 ? _l.fmtHours(h) : _l.fmtHoursMinutes(h, m);
  }

  static String minutes(int minutes) => duration(minutes * 60);

  static String percent(double v) => NumberFormat.percentPattern(_locale).format(v);

  static String number(num v) => NumberFormat.decimalPattern(_locale).format(v);

  /// Fixed number of fraction digits ("1.55" / "1,55").
  static String decimal(double v, int digits) =>
      NumberFormat.decimalPatternDigits(locale: _locale, decimalDigits: digits).format(v);

  static String bytes(int b) {
    if (b < 1024) return '$b B';
    if (b < 1024 * 1024) return '${decimal(b / 1024, 0)} KB';
    if (b < 1024 * 1024 * 1024) return '${decimal(b / 1024 / 1024, 1)} MB';
    return '${decimal(b / 1024 / 1024 / 1024, 2)} GB';
  }

  /// "5 min ago", "yesterday", "on Feb 3, 2025".
  static String relative(int ms) {
    final d = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(ms));
    if (d.inMinutes < 1) return _l.fmtJustNow;
    if (d.inMinutes < 60) return _l.fmtMinutesAgo(d.inMinutes);
    if (d.inHours < 24) return _l.fmtHoursAgo(d.inHours);
    if (d.inDays == 1) return _l.fmtYesterday;
    if (d.inDays < 7) return _l.fmtDaysAgo(d.inDays);
    return _l.fmtOnDate(dateMs(ms));
  }
}

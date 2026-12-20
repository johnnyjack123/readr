/// German formatting helpers (no intl dependency needed for these few cases).
abstract final class Fmt {
  static String twoDigits(int n) => n.toString().padLeft(2, '0');

  static String date(DateTime d) => '${twoDigits(d.day)}.${twoDigits(d.month)}.${d.year}';

  static String dateMs(int ms) => date(DateTime.fromMillisecondsSinceEpoch(ms));

  /// Formats free-form publication dates ("2021-03-04", "1997", ISO stamps).
  static String? published(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(raw);
    if (m != null) return '${m[3]}.${m[2]}.${m[1]}';
    final y = RegExp(r'^\d{4}').firstMatch(raw);
    return y?.group(0) ?? raw;
  }

  static String duration(int seconds) {
    if (seconds < 60) return seconds <= 0 ? '0 Min' : '< 1 Min';
    final h = seconds ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    if (h == 0) return '$m Min';
    return m == 0 ? '$h Std' : '$h Std $m Min';
  }

  static String minutes(int minutes) => duration(minutes * 60);

  static String percent(double v) => '${(v * 100).round()} %';

  static String bytes(int b) {
    if (b < 1024) return '$b B';
    if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(0)} KB';
    if (b < 1024 * 1024 * 1024) return '${(b / 1024 / 1024).toStringAsFixed(1).replaceAll('.', ',')} MB';
    return '${(b / 1024 / 1024 / 1024).toStringAsFixed(2).replaceAll('.', ',')} GB';
  }

  /// "vor 5 Min", "gestern", "am 03.02.2025".
  static String relative(int ms) {
    final d = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(ms));
    if (d.inMinutes < 1) return 'gerade eben';
    if (d.inMinutes < 60) return 'vor ${d.inMinutes} Min';
    if (d.inHours < 24) return 'vor ${d.inHours} Std';
    if (d.inDays == 1) return 'gestern';
    if (d.inDays < 7) return 'vor ${d.inDays} Tagen';
    return 'am ${dateMs(ms)}';
  }
}

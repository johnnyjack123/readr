import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/providers.dart';
import '../../core/design/tokens.dart';
import '../../core/util/format.dart';
import '../../core/widgets/widgets.dart';
import '../../data/models/models.dart';
import '../common/cover.dart';
import '../shell/app_shell.dart';

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

/// Aggregated reading statistics derived from session records.
class ReadingStats {
  ReadingStats(List<ReadingSession> sessions, List<LibraryItem> items, int goalMinutes) {
    for (final s in sessions) {
      final d = _day(DateTime.fromMillisecondsSinceEpoch(s.start));
      byDay[d] = (byDay[d] ?? 0) + s.seconds;
      totalSeconds += s.seconds;
      pagesTurned += s.pagesTurned;
    }
    sessionCount = sessions.length;
    final today = _day(DateTime.now());
    todaySeconds = byDay[today] ?? 0;
    bool met(DateTime d) => (byDay[d] ?? 0) >= goalMinutes * 60;
    // A streak survives a day that has not met the goal *yet*.
    var cursor = met(today) ? today : today.subtract(const Duration(days: 1));
    while (met(cursor)) {
      streak++;
      cursor = cursor.subtract(const Duration(days: 1));
    }
    final days = byDay.keys.toList()..sort();
    var run = 0;
    DateTime? prev;
    for (final d in days) {
      if (!met(d)) {
        run = 0;
        prev = d;
        continue;
      }
      run = prev != null && d.difference(prev).inDays == 1 && met(prev) ? run + 1 : 1;
      longestStreak = math.max(longestStreak, run);
      prev = d;
    }
    final year = DateTime.now().year;
    finishedThisYear = [
      for (final i in items)
        if (i.book.finishedAt != null && DateTime.fromMillisecondsSinceEpoch(i.book.finishedAt!).year == year) i,
    ]..sort((a, b) => b.book.finishedAt!.compareTo(a.book.finishedAt!));
    finishedTotal = items.where((i) => i.isFinished).length;
    var last30 = 0;
    for (var i = 0; i < 30; i++) {
      last30 += byDay[today.subtract(Duration(days: i))] ?? 0;
    }
    avgPerDay30 = last30 ~/ 30;
  }

  final byDay = <DateTime, int>{};
  int totalSeconds = 0;
  int pagesTurned = 0;
  int sessionCount = 0;
  int todaySeconds = 0;
  int streak = 0;
  int longestStreak = 0;
  int avgPerDay30 = 0;
  late final List<LibraryItem> finishedThisYear;
  int finishedTotal = 0;

  /// Seconds for each of the last 7 days, oldest first.
  List<(DateTime, int)> lastDays(int n) {
    final today = _day(DateTime.now());
    return [
      for (var i = n - 1; i >= 0; i--)
        () {
          final d = today.subtract(Duration(days: i));
          return (d, byDay[d] ?? 0);
        }(),
    ];
  }

  /// Seconds per month of the current year.
  List<(int, int)> months() {
    final year = DateTime.now().year;
    final out = List.filled(12, 0);
    byDay.forEach((d, s) {
      if (d.year == year) out[d.month - 1] += s;
    });
    return [for (var m = 0; m < 12; m++) (m + 1, out[m])];
  }
}

const _weekday = ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'];
const _month = ['Jan', 'Feb', 'Mär', 'Apr', 'Mai', 'Jun', 'Jul', 'Aug', 'Sep', 'Okt', 'Nov', 'Dez'];

class StatsScreen extends ConsumerWidget {
  const StatsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final c = t.colors;
    final settings = ref.watch(settingsProvider);
    final sessions = ref.watch(sessionsProvider).value ?? const [];
    final items = ref.watch(libraryProvider).value ?? const [];
    final stats = ReadingStats(sessions, items, settings.dailyGoalMinutes);
    final goal = settings.dailyGoalMinutes * 60;
    final days = stats.lastDays(7);
    final months = stats.months();
    final wide = MediaQuery.sizeOf(context).width >= 900;

    Widget card({required Widget child, EdgeInsets? padding}) => DecoratedBox(
      decoration: t.depth.decoration(color: c.surface, radius: t.shape.cardRadius, level: 1),
      child: Padding(padding: padding ?? EdgeInsets.all(t.space.xl), child: child),
    );

    final today = card(
      child: Row(
        children: [
          ProgressRing(
            value: goal == 0 ? 0 : stats.todaySeconds / goal,
            size: 116,
            stroke: 12,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('${stats.todaySeconds ~/ 60}', style: t.text.numeric.copyWith(color: c.onSurface)),
                Text('Min', style: t.text.caption.copyWith(color: c.onSurfaceMuted)),
              ],
            ),
          ),
          SizedBox(width: t.space.xl),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('HEUTE', style: t.text.overline.copyWith(color: c.onSurfaceMuted)),
                SizedBox(height: t.space.xs),
                Text(
                  stats.todaySeconds >= goal
                      ? 'Tagesziel erreicht!'
                      : 'Noch ${Fmt.duration(goal - stats.todaySeconds)} bis zum Tagesziel',
                  style: t.text.title.copyWith(color: c.onSurface),
                ),
                SizedBox(height: t.space.md),
                Row(
                  children: [
                    Icon(LucideIcons.flame, size: 20, color: c.accent),
                    SizedBox(width: t.space.xs),
                    Flexible(
                      child: Text(
                        stats.streak == 1 ? '1 Tag in Folge' : '${stats.streak} Tage in Folge',
                        style: t.text.label.copyWith(color: c.onSurface),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );

    final week = card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('LETZTE 7 TAGE', style: t.text.overline.copyWith(color: c.onSurfaceMuted)),
          SizedBox(height: t.space.xs),
          Text(Fmt.duration(days.fold(0, (a, d) => a + d.$2)), style: t.text.headline.copyWith(color: c.onSurface)),
          SizedBox(height: t.space.lg),
          BarChart(
            height: 150,
            values: [for (final d in days) d.$2 / 60],
            labels: [for (final d in days) _weekday[d.$1.weekday - 1]],
            tooltips: [for (final d in days) '${_weekday[d.$1.weekday - 1]}, ${Fmt.date(d.$1)}: ${Fmt.duration(d.$2)}'],
            reference: settings.dailyGoalMinutes.toDouble(),
            referenceLabel: 'Ziel',
            highlightLast: true,
          ),
        ],
      ),
    );

    final year = card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('JAHRESZIEL ${DateTime.now().year}', style: t.text.overline.copyWith(color: c.onSurfaceMuted)),
          SizedBox(height: t.space.xs),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text('${stats.finishedThisYear.length}', style: t.text.numeric.copyWith(color: c.onSurface)),
              SizedBox(width: t.space.sm),
              Text('von ${settings.yearlyGoalBooks} Titeln', style: t.text.body.copyWith(color: c.onSurfaceMuted)),
            ],
          ),
          SizedBox(height: t.space.md),
          ProgressLine(value: stats.finishedThisYear.length / math.max(1, settings.yearlyGoalBooks), height: 8),
          if (stats.finishedThisYear.isNotEmpty) ...[
            SizedBox(height: t.space.lg),
            SizedBox(
              height: 96,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: stats.finishedThisYear.length,
                separatorBuilder: (_, _) => SizedBox(width: t.space.sm),
                itemBuilder: (context, i) => Cover(book: stats.finishedThisYear[i].book, width: 64, height: 96),
              ),
            ),
          ],
        ],
      ),
    );

    final monthly = card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('LESEZEIT PRO MONAT', style: t.text.overline.copyWith(color: c.onSurfaceMuted)),
          SizedBox(height: t.space.lg),
          BarChart(
            height: 130,
            values: [for (final m in months) m.$2 / 3600],
            labels: [for (final m in months) _month[m.$1 - 1].substring(0, 1)],
            tooltips: [for (final m in months) '${_month[m.$1 - 1]}: ${Fmt.duration(m.$2)}'],
            highlightIndex: DateTime.now().month - 1,
          ),
        ],
      ),
    );

    Widget tile(IconData icon, String value, String label) => card(
      padding: EdgeInsets.all(t.space.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 22, color: c.accent),
          SizedBox(height: t.space.md),
          Text(
            value,
            style: t.text.title.copyWith(color: c.onSurface),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          Text(
            label,
            style: t.text.caption.copyWith(color: c.onSurfaceMuted),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );

    final tiles = GridView.count(
      crossAxisCount: wide ? 3 : 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: t.space.md,
      crossAxisSpacing: t.space.md,
      childAspectRatio: 1.5,
      children: [
        tile(LucideIcons.clock, Fmt.duration(stats.totalSeconds), 'Gesamte Lesezeit'),
        tile(LucideIcons.bookCheck, '${stats.finishedTotal}', 'Titel beendet'),
        tile(LucideIcons.files, '${stats.pagesTurned}', 'Seiten umgeblättert'),
        tile(LucideIcons.flame, '${stats.longestStreak} Tage', 'Längste Serie'),
        tile(LucideIcons.timer, Fmt.duration(stats.avgPerDay30), 'Ø pro Tag (30 Tage)'),
        tile(LucideIcons.bookOpen, '${stats.sessionCount}', 'Lesesitzungen'),
      ],
    );

    return SafeArea(
      bottom: false,
      child: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(t.space.gutter, t.space.lg, t.space.gutter, navReserve(context)),
            sliver: SliverList.list(
              children: [
                Text('Statistik', style: t.text.display.copyWith(color: c.onCanvas)),
                SizedBox(height: t.space.xl),
                if (wide)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          children: [
                            today,
                            SizedBox(height: t.space.lg),
                            year,
                          ],
                        ),
                      ),
                      SizedBox(width: t.space.lg),
                      Expanded(
                        child: Column(
                          children: [
                            week,
                            SizedBox(height: t.space.lg),
                            monthly,
                          ],
                        ),
                      ),
                    ],
                  )
                else ...[
                  today,
                  SizedBox(height: t.space.lg),
                  week,
                  SizedBox(height: t.space.lg),
                  year,
                  SizedBox(height: t.space.lg),
                  monthly,
                ],
                SizedBox(height: t.space.lg),
                tiles,
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Single-series bar chart: thin bars with rounded data ends anchored to the
/// baseline, an optional dashed reference line, recessive axis labels and a
/// tooltip on hover/tap. Values are also exposed to screen readers.
class BarChart extends StatefulWidget {
  const BarChart({
    super.key,
    required this.values,
    required this.labels,
    required this.tooltips,
    this.height = 140,
    this.reference,
    this.referenceLabel,
    this.highlightLast = false,
    this.highlightIndex,
  });

  final List<double> values;
  final List<String> labels;
  final List<String> tooltips;
  final double height;
  final double? reference;
  final String? referenceLabel;
  final bool highlightLast;
  final int? highlightIndex;

  @override
  State<BarChart> createState() => _BarChartState();
}

class _BarChartState extends State<BarChart> {
  int? _active;

  int? _hit(Offset p, double width) {
    final n = widget.values.length;
    if (n == 0) return null;
    return (p.dx / (width / n)).floor().clamp(0, n - 1);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = t.colors;
    final m = context.motion;
    final highlight = widget.highlightIndex ?? (widget.highlightLast ? widget.values.length - 1 : null);
    return Semantics(
      label: widget.tooltips.join('; '),
      child: LayoutBuilder(
        builder: (context, box) {
          final width = box.maxWidth;
          return Column(
            children: [
              MouseRegion(
                onHover: (e) => setState(() => _active = _hit(e.localPosition, width)),
                onExit: (_) => setState(() => _active = null),
                child: GestureDetector(
                  onTapDown: (d) => setState(() => _active = _hit(d.localPosition, width)),
                  onTapUp: (_) => Future.delayed(const Duration(seconds: 2), () {
                    if (mounted) setState(() => _active = null);
                  }),
                  child: SizedBox(
                    height: widget.height,
                    width: width,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        TweenAnimationBuilder<double>(
                          tween: Tween(begin: 0, end: 1),
                          duration: m.slow,
                          curve: m.enter,
                          builder: (context, v, _) => CustomPaint(
                            size: Size(width, widget.height),
                            painter: _BarPainter(
                              values: widget.values,
                              progress: v,
                              bar: c.accent,
                              barMuted: c.accent.withValues(alpha: 0.55),
                              highlight: highlight,
                              active: _active,
                              reference: widget.reference,
                              referenceColor: c.onSurfaceMuted,
                              gridColor: c.divider,
                            ),
                          ),
                        ),
                        if (widget.reference != null && widget.referenceLabel != null)
                          Positioned(
                            right: 0,
                            top: _refY(widget.height) - 18,
                            child: Text(
                              widget.referenceLabel!,
                              style: t.text.caption.copyWith(color: c.onSurfaceMuted),
                            ),
                          ),
                        if (_active != null)
                          Positioned(
                            left: ((_active! + 0.5) * width / widget.values.length - 80).clamp(
                              0.0,
                              math.max(0.0, width - 160),
                            ),
                            top: -8,
                            child: IgnorePointer(
                              child: Container(
                                width: 160,
                                padding: EdgeInsets.symmetric(horizontal: t.space.sm, vertical: t.space.xs),
                                decoration: BoxDecoration(color: c.onSurface, borderRadius: t.shape.controlRadius),
                                child: Text(
                                  widget.tooltips[_active!],
                                  textAlign: TextAlign.center,
                                  style: t.text.caption.copyWith(color: c.surface),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              SizedBox(height: t.space.xs),
              Row(
                children: [
                  for (var i = 0; i < widget.labels.length; i++)
                    Expanded(
                      child: Text(
                        widget.labels[i],
                        textAlign: TextAlign.center,
                        style: t.text.caption.copyWith(
                          color: i == highlight ? c.onSurface : c.onSurfaceMuted,
                          fontWeight: i == highlight ? FontWeight.w600 : null,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  double _max() {
    var max = widget.values.fold<double>(0, math.max);
    if (widget.reference != null) max = math.max(max, widget.reference! * 1.15);
    return max <= 0 ? 1 : max;
  }

  double _refY(double h) => h - (widget.reference ?? 0) / _max() * h;
}

class _BarPainter extends CustomPainter {
  _BarPainter({
    required this.values,
    required this.progress,
    required this.bar,
    required this.barMuted,
    required this.highlight,
    required this.active,
    required this.reference,
    required this.referenceColor,
    required this.gridColor,
  });

  final List<double> values;
  final double progress;
  final Color bar;
  final Color barMuted;
  final int? highlight;
  final int? active;
  final double? reference;
  final Color referenceColor;
  final Color gridColor;

  @override
  void paint(Canvas canvas, Size size) {
    final n = values.length;
    if (n == 0) return;
    var max = values.fold<double>(0, math.max);
    if (reference != null) max = math.max(max, reference! * 1.15);
    if (max <= 0) max = 1;
    // Baseline.
    canvas.drawLine(
      Offset(0, size.height),
      Offset(size.width, size.height),
      Paint()
        ..color = gridColor
        ..strokeWidth = 1,
    );
    final slot = size.width / n;
    final w = math.min(28.0, slot * 0.56);
    for (var i = 0; i < n; i++) {
      final h = values[i] / max * size.height * progress;
      if (h <= 0) continue;
      final x = slot * i + (slot - w) / 2;
      final r = math.min(4.0, h / 2);
      final rect = RRect.fromRectAndCorners(
        Rect.fromLTWH(x, size.height - h, w, h),
        topLeft: Radius.circular(r),
        topRight: Radius.circular(r),
      );
      final emphasised = i == highlight || i == active || (highlight == null && active == null);
      canvas.drawRRect(rect, Paint()..color = emphasised ? bar : barMuted);
    }
    if (reference != null) {
      final y = size.height - reference! / max * size.height;
      final p = Paint()
        ..color = referenceColor
        ..strokeWidth = 1.5;
      for (var x = 0.0; x < size.width - 40; x += 8) {
        canvas.drawLine(Offset(x, y), Offset(math.min(x + 4, size.width - 40), y), p);
      }
    }
  }

  @override
  bool shouldRepaint(_BarPainter old) =>
      old.progress != progress || old.active != active || old.values != values || old.bar != bar;
}

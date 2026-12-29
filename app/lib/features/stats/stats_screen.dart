import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/providers.dart';
import '../../core/design/tokens.dart';
import '../../core/util/format.dart';
import '../../core/widgets/widgets.dart';
import '../../data/models/models.dart';
import '../../l10n/l10n.dart';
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

class StatsScreen extends ConsumerWidget {
  const StatsScreen({super.key});

  /// Widest the grid grows; beyond it cells would be larger than their
  /// content needs, so it stays left-aligned under the title instead.
  static const _maxGridWidth = 1040.0;

  /// Narrowest grid that still gets four columns (cells of about 130 px).
  static const _fourColumnsFrom = 560.0;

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
    final l = context.l10n;
    final pad = t.space.lg;

    Widget overline(String text) => Text(
      text.toUpperCase(),
      style: t.text.overline.copyWith(color: c.onSurfaceMuted),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );

    final today = _Tile(
      child: LayoutBuilder(
        builder: (context, box) {
          final ring = math.min(box.maxHeight * 0.9, box.maxWidth * 0.42);
          return Row(
            children: [
              ProgressRing(
                value: goal == 0 ? 0 : stats.todaySeconds / goal,
                size: ring,
                stroke: ring / 12,
                child: Padding(
                  padding: EdgeInsets.all(ring * 0.2),
                  child: FittedBox(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(Fmt.number(stats.todaySeconds ~/ 60), style: t.text.numeric.copyWith(color: c.onSurface)),
                        Text(l.statsMinutesUnit, style: t.text.caption.copyWith(color: c.onSurfaceMuted)),
                      ],
                    ),
                  ),
                ),
              ),
              SizedBox(width: pad),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    overline(l.statsToday),
                    SizedBox(height: t.space.xs),
                    Flexible(
                      child: Text(
                        stats.todaySeconds >= goal
                            ? l.statsGoalReached
                            : l.statsGoalRemaining(Fmt.duration(goal - stats.todaySeconds)),
                        style: t.text.title.copyWith(color: c.onSurface),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    SizedBox(height: t.space.sm),
                    Row(
                      children: [
                        Icon(LucideIcons.flame, size: 18, color: c.accent),
                        SizedBox(width: t.space.xs),
                        Flexible(
                          child: Text(
                            l.statsStreak(stats.streak),
                            style: t.text.caption.copyWith(color: c.onSurface),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );

    Widget chartTile({required String title, required String total, required BarChart chart}) => _Tile(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(child: overline(title)),
              SizedBox(width: t.space.sm),
              Text(total, style: t.text.label.copyWith(color: c.onSurface)),
            ],
          ),
          SizedBox(height: t.space.md),
          Expanded(child: chart),
        ],
      ),
    );

    final week = chartTile(
      title: l.statsLast7Days,
      total: Fmt.duration(days.fold(0, (a, d) => a + d.$2)),
      chart: BarChart(
        values: [for (final d in days) d.$2 / 60],
        labels: [for (final d in days) Fmt.weekday(d.$1)],
        tooltips: [for (final d in days) '${Fmt.weekday(d.$1)}, ${Fmt.date(d.$1)}: ${Fmt.duration(d.$2)}'],
        reference: settings.dailyGoalMinutes.toDouble(),
        referenceLabel: l.statsGoal,
        highlightLast: true,
      ),
    );

    final monthly = chartTile(
      title: l.statsMonthly,
      total: Fmt.duration(months.fold(0, (a, m) => a + m.$2)),
      chart: BarChart(
        values: [for (final m in months) m.$2 / 3600],
        labels: [for (final m in months) Fmt.month(m.$1).characters.first],
        tooltips: [for (final m in months) '${Fmt.month(m.$1)}: ${Fmt.duration(m.$2)}'],
        highlightIndex: DateTime.now().month - 1,
      ),
    );

    final finished = stats.finishedThisYear;
    final year = _Tile(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          overline(l.statsYearGoal('${DateTime.now().year}')),
          SizedBox(height: t.space.sm),
          Text(Fmt.number(finished.length), style: t.text.numeric.copyWith(color: c.onSurface)),
          Text(
            l.statsOfTitles(settings.yearlyGoalBooks),
            style: t.text.caption.copyWith(color: c.onSurfaceMuted),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          SizedBox(height: pad),
          Expanded(
            child: _GoalShelf(finished: [for (final i in finished) i.book], goal: settings.yearlyGoalBooks),
          ),
        ],
      ),
    );

    Widget square(IconData icon, String value, String label) => _Tile(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 22, color: c.accent),
          const Spacer(),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: t.text.headline.copyWith(color: c.onSurface), maxLines: 1),
          ),
          SizedBox(height: t.space.xxs),
          Text(
            label,
            style: t.text.caption.copyWith(color: c.onSurfaceMuted),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );

    final reading = items.where((i) => i.isStarted && !i.isFinished).length;
    // Order matters: dense packing fills every gap in both four and two
    // columns with exactly this sequence (see bento_grid_test.dart).
    final tiles = [
      BentoTile(span: TileSpan.wide, child: today),
      BentoTile(span: TileSpan.wide, child: week),
      BentoTile(span: TileSpan.tall, child: year),
      BentoTile(span: TileSpan.wide, child: monthly),
      BentoTile(
        span: TileSpan.square,
        child: square(LucideIcons.clock, Fmt.duration(stats.totalSeconds), l.statsTotalTime),
      ),
      BentoTile(
        span: TileSpan.square,
        child: square(LucideIcons.bookCheck, Fmt.number(stats.finishedTotal), l.statsFinished),
      ),
      BentoTile(
        span: TileSpan.square,
        child: square(LucideIcons.files, Fmt.number(stats.pagesTurned), l.statsPagesTurned),
      ),
      BentoTile(
        span: TileSpan.square,
        child: square(LucideIcons.flame, l.commonDayCount(stats.longestStreak), l.statsLongestStreak),
      ),
      BentoTile(
        span: TileSpan.square,
        child: square(LucideIcons.timer, Fmt.duration(stats.avgPerDay30), l.statsDailyAverage),
      ),
      BentoTile(
        span: TileSpan.square,
        child: square(LucideIcons.bookOpen, Fmt.number(stats.sessionCount), l.statsSessions),
      ),
      BentoTile(
        span: TileSpan.square,
        child: square(LucideIcons.libraryBig, Fmt.number(items.length), l.statsInLibrary),
      ),
      BentoTile(span: TileSpan.square, child: square(LucideIcons.bookMarked, Fmt.number(reading), l.statsReadingNow)),
    ];

    return SafeArea(
      bottom: false,
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(child: PageHeader(title: l.statsTitle)),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(t.space.gutter, t.space.lg, t.space.gutter, navReserve(context)),
            sliver: SliverToBoxAdapter(
              child: Align(
                alignment: AlignmentDirectional.topStart,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: _maxGridWidth),
                  child: LayoutBuilder(
                    builder: (context, box) =>
                        BentoGrid(columns: box.maxWidth >= _fourColumnsFrom ? 4 : 2, gap: t.space.md, tiles: tiles),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One slot per title of the yearly goal, filled with the covers of the
/// titles finished so far, so progress reads at a glance and the tall tile
/// is never empty.
class _GoalShelf extends StatelessWidget {
  const _GoalShelf({required this.finished, required this.goal});

  final List<Book> finished;
  final int goal;

  /// Slots are book-shaped (2:3) and never wider than this.
  static const _maxSlot = 56.0;

  /// Width of the largest slots that let [count] of them fit the box.
  static double _slotWidth(int count, double width, double height, double gap) {
    for (var cols = 1; cols <= count; cols++) {
      final w = (width - gap * (cols - 1)) / cols;
      final rows = (count / cols).ceil();
      if (rows * w * 1.5 + (rows - 1) * gap <= height) return math.min(w, _maxSlot);
    }
    return math.max(4, (width - gap * (count - 1)) / count);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = t.colors;
    final count = math.max(goal, finished.length);
    if (count == 0) return const SizedBox.shrink();
    final gap = t.space.xs + t.space.xxs;
    return LayoutBuilder(
      builder: (context, box) {
        final w = _slotWidth(count, box.maxWidth, box.maxHeight, gap);
        final r = BorderRadius.circular(math.min(t.shape.cover, w / 6));
        return Align(
          alignment: AlignmentDirectional.bottomStart,
          child: Wrap(
            spacing: gap,
            runSpacing: gap,
            clipBehavior: Clip.hardEdge,
            children: [
              for (var i = 0; i < count; i++)
                i < finished.length
                    ? Cover(book: finished[i], width: w, height: w * 1.5, radius: r)
                    : Container(
                        width: w,
                        height: w * 1.5,
                        decoration: BoxDecoration(color: c.onSurface.withValues(alpha: 0.07), borderRadius: r),
                      ),
            ],
          ),
        );
      },
    );
  }
}

/// A stats card: one surface with uniform padding that its content fills.
class _Tile extends StatelessWidget {
  const _Tile({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return DecoratedBox(
      decoration: t.depth.decoration(color: t.colors.surface, radius: t.shape.cardRadius, level: 1),
      child: Padding(padding: EdgeInsets.all(t.space.lg), child: child),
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
    this.height,
    this.reference,
    this.referenceLabel,
    this.highlightLast = false,
    this.highlightIndex,
  });

  final List<double> values;
  final List<String> labels;
  final List<String> tooltips;

  /// Height of the plot area; without it the chart fills its parent's
  /// height (which must be bounded), labels included.
  final double? height;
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
          Widget plot(double h) => MouseRegion(
            onHover: (e) => setState(() => _active = _hit(e.localPosition, width)),
            onExit: (_) => setState(() => _active = null),
            child: GestureDetector(
              onTapDown: (d) => setState(() => _active = _hit(d.localPosition, width)),
              onTapUp: (_) => Future.delayed(const Duration(seconds: 2), () {
                if (mounted) setState(() => _active = null);
              }),
              child: SizedBox(
                height: h,
                width: width,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: 1),
                      duration: m.slow,
                      curve: m.enter,
                      builder: (context, v, _) => CustomPaint(
                        size: Size(width, h),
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
                        top: _refY(h) - 18,
                        child: Text(widget.referenceLabel!, style: t.text.caption.copyWith(color: c.onSurfaceMuted)),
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
          );
          final labels = Row(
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
          );
          final fixed = widget.height;
          return Column(
            children: [
              if (fixed != null)
                plot(fixed)
              else
                Expanded(child: LayoutBuilder(builder: (context, b) => plot(b.maxHeight))),
              SizedBox(height: t.space.xs),
              labels,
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

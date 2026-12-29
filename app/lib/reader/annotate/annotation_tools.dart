import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/repositories.dart';
import '../../core/design/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../data/models/models.dart';
import '../../l10n/l10n.dart';
import '../../core/util/haptics.dart';

enum InkTool { pen, marker, textbox, eraser }

String colorToHex(Color c) =>
    '#${[c.r, c.g, c.b, c.a].map((v) => (v * 255).round().toRadixString(16).padLeft(2, '0')).join()}';

Color? colorFromHex(String? s) {
  if (s == null || !s.startsWith('#')) return null;
  final v = int.tryParse(s.substring(1), radix: 16);
  if (v == null) return null;
  return switch (s.length) {
    9 => Color((v & 0xff) << 24 | v >> 8),
    7 => Color(0xff000000 | v),
    _ => null,
  };
}

/// Stroke being drawn, in normalised page coordinates.
class LiveStroke {
  LiveStroke(this.page, this.tool, this.color, this.width);

  final int page;
  final InkTool tool;
  final Color color;
  final double width;
  final points = <Offset>[];
}

/// Undo/redo over annotation records. Undoing an add deletes the record,
/// undoing a delete restores it (tombstones keep the data), so history
/// survives sync.
class AnnotationHistory {
  AnnotationHistory(this.repo);

  final ReadingRepo repo;
  final _undo = <(bool added, String id)>[];
  final _redo = <(bool added, String id)>[];

  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  void added(String id) {
    _undo.add((true, id));
    _redo.clear();
  }

  void deleted(String id) {
    _undo.add((false, id));
    _redo.clear();
  }

  void undo() {
    if (_undo.isEmpty) return;
    final (added, id) = _undo.removeLast();
    added ? repo.deleteAnnotation(id) : repo.restoreAnnotation(id);
    _redo.add((added, id));
  }

  void redo() {
    if (_redo.isEmpty) return;
    final (added, id) = _redo.removeLast();
    added ? repo.restoreAnnotation(id) : repo.deleteAnnotation(id);
    _undo.add((added, id));
  }
}

/// Paints ink strokes and highlights of one page. Text boxes are widgets.
class AnnotationPainter extends CustomPainter {
  AnnotationPainter({required this.items, required this.live, required this.page, this.rectsFor = rectsOf})
    : super(repaint: live);

  final List<Annotation> items;
  final ValueNotifier<LiveStroke?> live;
  final int page;

  /// Highlight geometry; the PDF reader also resolves highlights that were
  /// made in the reflow view and carry only their quote.
  final List<Rect> Function(Annotation) rectsFor;

  static void paintStroke(Canvas canvas, Size size, List<Offset> pts, Color color, double width, bool marker) {
    if (pts.isEmpty) return;
    final paint = Paint()
      ..color = marker ? color.withValues(alpha: math.min(color.a, 0.42)) : color
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1, width * size.width)
      ..strokeCap = marker ? StrokeCap.square : StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..blendMode = marker ? BlendMode.multiply : BlendMode.srcOver;
    final p = [for (final o in pts) Offset(o.dx * size.width, o.dy * size.height)];
    final path = Path()..moveTo(p.first.dx, p.first.dy);
    if (p.length == 1) {
      path.lineTo(p.first.dx + 0.1, p.first.dy);
    }
    // Quadratic curves through midpoints smooth the polyline.
    for (var i = 1; i < p.length - 1; i++) {
      final mid = Offset((p[i].dx + p[i + 1].dx) / 2, (p[i].dy + p[i + 1].dy) / 2);
      path.quadraticBezierTo(p[i].dx, p[i].dy, mid.dx, mid.dy);
    }
    if (p.length > 1) path.lineTo(p.last.dx, p.last.dy);
    canvas.drawPath(path, paint);
  }

  static List<Offset> pointsOf(Annotation a) {
    final v = a.points;
    return [for (var i = 0; i + 1 < v.length; i += 2) Offset(v[i], v[i + 1])];
  }

  static List<Rect> rectsOf(Annotation a) {
    final v = a.points;
    return [for (var i = 0; i + 3 < v.length; i += 4) Rect.fromLTWH(v[i], v[i + 1], v[i + 2], v[i + 3])];
  }

  @override
  void paint(Canvas canvas, Size size) {
    for (final a in items) {
      final color = colorFromHex(a.color) ?? const Color(0xFFFFD54F);
      switch (a.kind) {
        case AnnotationKind.highlight:
          final paint = Paint()
            ..color = color.withValues(alpha: math.min(color.a, 0.42))
            ..blendMode = BlendMode.multiply;
          for (final r in rectsFor(a)) {
            final rect = Rect.fromLTRB(
              r.left * size.width,
              r.top * size.height,
              r.right * size.width,
              r.bottom * size.height,
            ).inflate(size.height * 0.002);
            canvas.drawRRect(RRect.fromRectAndRadius(rect, Radius.circular(rect.height * 0.18)), paint);
          }
        case AnnotationKind.ink:
          paintStroke(canvas, size, pointsOf(a), color, a.width, a.tool == 'marker');
        case AnnotationKind.textbox || AnnotationKind.note:
          break;
      }
    }
    final l = live.value;
    if (l != null && l.page == page && l.tool != InkTool.eraser) {
      paintStroke(canvas, size, l.points, l.color, l.width, l.tool == InkTool.marker);
    }
  }

  @override
  bool shouldRepaint(AnnotationPainter old) => old.items != items || old.page != page;
}

/// The annotation under [p] (normalised), for the eraser and for taps.
Annotation? hitAnnotation(
  Iterable<Annotation> items,
  Offset p, {
  double tolerance = 0.015,
  List<Rect> Function(Annotation) rectsFor = AnnotationPainter.rectsOf,
}) {
  Annotation? hit;
  for (final a in items) {
    switch (a.kind) {
      case AnnotationKind.highlight:
        if (rectsFor(a).any((r) => r.inflate(tolerance * 0.5).contains(p))) hit = a;
      case AnnotationKind.textbox || AnnotationKind.note:
        final r = a.rect;
        if (r.length == 4 && Rect.fromLTWH(r[0], r[1], r[2], r[3]).inflate(tolerance).contains(p)) hit = a;
      case AnnotationKind.ink:
        final pts = AnnotationPainter.pointsOf(a);
        final tol = tolerance + a.width / 2;
        for (var i = 0; i < pts.length; i++) {
          final d = i == 0 ? (pts[i] - p).distance : _segmentDistance(p, pts[i - 1], pts[i]);
          if (d < tol) {
            hit = a;
            break;
          }
        }
    }
  }
  return hit;
}

double _segmentDistance(Offset p, Offset a, Offset b) {
  final ab = b - a;
  final len2 = ab.dx * ab.dx + ab.dy * ab.dy;
  if (len2 == 0) return (p - a).distance;
  final t = (((p.dx - a.dx) * ab.dx + (p.dy - a.dy) * ab.dy) / len2).clamp(0.0, 1.0);
  return (p - Offset(a.dx + ab.dx * t, a.dy + ab.dy * t)).distance;
}

/// Floating tool palette while annotating.
class AnnotationToolbar extends StatelessWidget {
  const AnnotationToolbar({
    super.key,
    required this.tool,
    required this.color,
    required this.onTool,
    required this.onColor,
    required this.onUndo,
    required this.onRedo,
    required this.onDone,
    this.tools = InkTool.values,
    this.grip,
  });

  /// Tools offered; the reflow view has no page geometry for pen strokes.
  final List<InkTool> tools;

  /// Drag handle of the panel the toolbar floats in.
  final Widget? grip;
  final InkTool tool;
  final Color color;
  final ValueChanged<InkTool> onTool;
  final ValueChanged<Color> onColor;
  final VoidCallback? onUndo;
  final VoidCallback? onRedo;
  final VoidCallback onDone;

  static List<Color> paletteFor(InkTool tool) => tool == InkTool.marker ? DocumentInks.highlighters : DocumentInks.pens;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = t.colors;
    final palette = paletteFor(tool);
    final l = context.l10n;
    final tools = [
      (InkTool.pen, LucideIcons.penLine, l.annotPen),
      (InkTool.marker, LucideIcons.highlighter, l.annotMarker),
      (InkTool.textbox, LucideIcons.type, l.annotTextbox),
      (InkTool.eraser, LucideIcons.eraser, l.annotEraser),
    ].where((x) => this.tools.contains(x.$1));
    // Round buttons sit one small step inside the panel; the panel's corner
    // shares their centre instead of turning the two-row panel into a pill.
    return Glass(
      radius: BorderRadius.circular(ReadrShape.enclosing(t.space.hitTarget / 2, t.space.xs)),
      padding: EdgeInsets.all(t.space.xs),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedSize(
            duration: context.motion.medium,
            curve: context.motion.standard,
            child: tool == InkTool.eraser
                ? const SizedBox(width: 0)
                : Padding(
                    padding: EdgeInsets.symmetric(vertical: t.space.xs),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final p in palette)
                          Semantics(
                            button: true,
                            selected: p == color,
                            label: l.annotColor,
                            child: Pressable(
                              onTap: () => onColor(p),
                              radius: BorderRadius.circular(99),
                              pressedScale: 1.12,
                              bulge: true,
                              child: SizedBox.square(
                                dimension: t.space.hitTarget,
                                child: Center(
                                  child: AnimatedContainer(
                                    duration: context.motion.fast,
                                    width: p == color ? 28 : 22,
                                    height: p == color ? 28 : 22,
                                    decoration: BoxDecoration(
                                      color: p.withValues(alpha: 1),
                                      shape: BoxShape.circle,
                                      border: Border.all(color: c.onChrome, width: p == color ? 3 : 1),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ?grip,
              for (final (k, icon, label) in tools)
                IconBtn(
                  icon: icon,
                  label: label,
                  color: c.onChrome,
                  active: tool == k,
                  activeColor: c.onChrome,
                  activeBackground: c.onChrome.withValues(alpha: 0.16),
                  onTap: () {
                    Haptics.selection();
                    onTool(k);
                  },
                ),
              SizedBox(width: t.space.xs),
              IconBtn(icon: LucideIcons.undo2, label: l.annotUndo, color: c.onChrome, onTap: onUndo),
              IconBtn(icon: LucideIcons.redo2, label: l.annotRedo, color: c.onChrome, onTap: onRedo),
              IconBtn(icon: LucideIcons.check, label: l.commonDone, color: c.onChrome, onTap: onDone),
            ],
          ),
        ],
      ),
    );
  }
}

/// A text box annotation positioned on its page.
class TextboxView extends StatelessWidget {
  const TextboxView({super.key, required this.annotation, required this.pageSize, this.onTap});

  final Annotation annotation;
  final Size pageSize;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final r = annotation.rect;
    if (r.length != 4) return const SizedBox();
    final color = colorFromHex(annotation.color) ?? Colors.black;
    final fontSize = math.max(6.0, annotation.fontSize * pageSize.width);
    return Positioned(
      left: r[0] * pageSize.width,
      top: r[1] * pageSize.height,
      width: math.max(r[2] * pageSize.width, fontSize * 4),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.all(fontSize * 0.25),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.55),
            border: Border.all(color: color.withValues(alpha: 0.5), width: 1),
            borderRadius: BorderRadius.circular(fontSize * 0.2),
          ),
          child: Text(
            annotation.text?.isNotEmpty == true ? annotation.text! : '…',
            style: TextStyle(fontSize: fontSize, color: color, height: 1.25),
          ),
        ),
      ),
    );
  }
}

/// Edits a text box; returns the new text, '' to delete, null to cancel.
Future<String?> editTextbox(BuildContext context, {String? initial}) {
  final ctrl = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(context.l10n.annotTextbox),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        minLines: 2,
        maxLines: 6,
        decoration: InputDecoration(hintText: context.l10n.annotTextHint),
      ),
      actions: [
        if (initial != null)
          TextButton(onPressed: () => Navigator.pop(context, ''), child: Text(context.l10n.commonDelete)),
        TextButton(onPressed: () => Navigator.pop(context), child: Text(context.l10n.commonCancel)),
        FilledButton(onPressed: () => Navigator.pop(context, ctrl.text), child: Text(context.l10n.commonDone)),
      ],
    ),
  ).whenComplete(ctrl.dispose);
}

/// Actions for a tapped highlight: copy, note, colour, delete.
Future<void> showHighlightActions(
  BuildContext context, {
  required Annotation annotation,
  required ReadingRepo repo,
  required List<Color> palette,
  AnnotationHistory? history,
}) {
  return showReadrSheet(context, scrollable: false, (sheetContext) {
    final t = sheetContext.tokens;
    final c = t.colors;
    final quote = annotation.quote ?? '';
    final l = sheetContext.l10n;
    return Padding(
      padding: EdgeInsets.fromLTRB(t.space.xl, 0, t.space.xl, t.space.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (quote.isNotEmpty)
            Container(
              padding: EdgeInsets.all(t.space.lg),
              decoration: BoxDecoration(color: c.sunken, borderRadius: t.shape.controlRadius),
              child: Text(
                l.commonQuoted(quote),
                maxLines: 6,
                overflow: TextOverflow.ellipsis,
                style: t.text.body.copyWith(color: c.onSurface, fontStyle: FontStyle.italic),
              ),
            ),
          if (annotation.note?.isNotEmpty == true) ...[
            SizedBox(height: t.space.md),
            Text(annotation.note!, style: t.text.body.copyWith(color: c.onSurface)),
          ],
          SizedBox(height: t.space.lg),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (final p in palette)
                Pressable(
                  onTap: () {
                    repo.updateAnnotation(annotation.id, {'color': colorToHex(p)});
                    Navigator.pop(sheetContext);
                  },
                  radius: BorderRadius.circular(99),
                  pressedScale: 1.12,
                  semanticLabel: l.annotChangeColor,
                  child: SizedBox.square(
                    dimension: t.space.hitTarget,
                    child: Center(
                      child: Container(
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                          color: p.withValues(alpha: 1),
                          shape: BoxShape.circle,
                          border: Border.all(color: c.outline),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          SizedBox(height: t.space.md),
          SettingsGroup(
            children: [
              if (quote.isNotEmpty)
                SettingsTile(
                  icon: LucideIcons.copy,
                  title: l.annotCopyText,
                  onTap: () {
                    unawaited(Clipboard.setData(ClipboardData(text: quote)));
                    Navigator.pop(sheetContext);
                    toast(context, l.commonCopied);
                  },
                ),
              SettingsTile(
                icon: LucideIcons.stickyNote,
                title: annotation.note?.isNotEmpty == true ? l.annotEditNote : l.readerAddNote,
                onTap: () async {
                  Navigator.pop(sheetContext);
                  final note = await editTextbox(context, initial: annotation.note);
                  if (note != null) repo.updateAnnotation(annotation.id, {'note': note.isEmpty ? null : note});
                },
              ),
              SettingsTile(
                icon: LucideIcons.trash2,
                title: l.annotDeleteHighlight,
                danger: true,
                onTap: () {
                  repo.deleteAnnotation(annotation.id);
                  history?.deleted(annotation.id);
                  Navigator.pop(sheetContext);
                },
              ),
            ],
          ),
        ],
      ),
    );
  });
}

import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../design/tokens.dart';

/// Liquid glass that refracts whatever lies behind it.
///
/// Flutter only lets a backdrop filter run a custom shader on Impeller, which
/// Windows, Linux and the web do not use. So instead of a backdrop filter,
/// every pane takes a small snapshot of the [GlassBackdrop] layer under its
/// own bounds (`OffsetLayer.toImageSync`, rendered on the GPU) and draws it
/// through `shaders/liquid_glass.frag`. That works on every renderer and
/// costs one small offscreen texture per pane and frame.
///
/// Structure:
///
/// ```dart
/// GlassStage(
///   child: Stack(children: [
///     GlassBackdrop(child: content),   // what the glass refracts
///     LiquidGlass(material: …, radius: 24, child: navBar),
///   ]),
/// )
/// ```
///
/// A pane must not sit inside its own backdrop; such panes fall back to a
/// tinted fill.
class GlassStage extends StatefulWidget {
  const GlassStage({super.key, required this.child});

  final Widget child;

  static GlassStageController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_GlassStageScope>()?.controller;

  @override
  State<GlassStage> createState() => _GlassStageState();
}

class _GlassStageState extends State<GlassStage> {
  final _controller = GlassStageController._();

  @override
  Widget build(BuildContext context) => _GlassStageScope(controller: _controller, child: widget.child);
}

class _GlassStageScope extends InheritedWidget {
  const _GlassStageScope({required this.controller, required super.child});

  final GlassStageController controller;

  @override
  bool updateShouldNotify(_GlassStageScope old) => old.controller != controller;
}

/// Connects the panes of one [GlassStage] with its backdrop.
class GlassStageController {
  GlassStageController._();

  RenderGlassBackdrop? _backdrop;
  final _panes = <RenderLiquidGlass>{};

  /// Repaints the panes in the current frame, e.g. while the backdrop scrolls.
  void invalidate() {
    for (final p in _panes) {
      if (p.attached) p.markNeedsPaint();
    }
  }
}

/// Loads the glass shader once per app run.
abstract final class LiquidGlassShader {
  static ui.FragmentProgram? _program;
  static Future<void>? _loading;

  static ui.FragmentProgram? get program => _program;

  static void ensureLoaded() {
    _loading ??= ui.FragmentProgram.fromAsset('shaders/liquid_glass.frag')
        .then((p) {
          _program = p;
          _GlassFrames.refreshAll();
        })
        .catchError((Object e) {
          debugPrint('Liquid glass shader unavailable: $e');
        });
  }
}

/// Repaints panes once after every frame that changed anything, so glass
/// follows animations behind it (image fades, transitions) and the app goes
/// idle again right after: the refresh frame itself triggers nothing.
///
/// Within a frame, deeper render objects paint first, so a backdrop that
/// repaints in a refresh frame (a PDF page image that just finished, say)
/// does so after the panes took their snapshot. Such panes refresh once
/// more; otherwise they would show the old backdrop until the next change.
abstract final class _GlassFrames {
  static final _panes = <RenderLiquidGlass>{};
  static bool _hooked = false;
  static bool _refreshing = false;

  /// Orders backdrop paints and pane snapshots within and across frames.
  static int serial = 0;

  static void add(RenderLiquidGlass pane) {
    _panes.add(pane);
    if (!_hooked) {
      _hooked = true;
      SchedulerBinding.instance.addPersistentFrameCallback(_afterFrame);
    }
  }

  static void remove(RenderLiquidGlass pane) => _panes.remove(pane);

  static void _afterFrame(Duration _) {
    if (_panes.isEmpty) return;
    var panes = _panes.toList();
    if (_refreshing) {
      _refreshing = false;
      panes = [
        for (final p in panes)
          if (p._missedBackdropPaint) p,
      ];
      if (panes.isEmpty) return;
    }
    // Marking during the persistent-callback phase does not schedule a frame
    // on its own, so ask for one explicitly.
    SchedulerBinding.instance.addPostFrameCallback((_) => _refresh(panes));
  }

  static void refreshAll() => _refresh(_panes.toList());

  static void _refresh(List<RenderLiquidGlass> panes) {
    var any = false;
    for (final p in panes) {
      if (p.attached) {
        p.markNeedsPaint();
        any = true;
      }
    }
    if (any) _refreshing = true;
  }
}

/// The content liquid glass panes of the enclosing [GlassStage] refract.
class GlassBackdrop extends StatelessWidget {
  const GlassBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final stage = GlassStage.maybeOf(context);
    if (stage == null) return child;
    return NotificationListener<ScrollUpdateNotification>(
      onNotification: (_) {
        stage.invalidate();
        return false;
      },
      child: _BackdropBoundary(stage: stage, child: child),
    );
  }
}

class _BackdropBoundary extends SingleChildRenderObjectWidget {
  const _BackdropBoundary({required this.stage, super.child});

  final GlassStageController stage;

  @override
  RenderGlassBackdrop createRenderObject(BuildContext context) => RenderGlassBackdrop(stage);

  @override
  void updateRenderObject(BuildContext context, RenderGlassBackdrop renderObject) => renderObject.stage = stage;
}

/// A repaint boundary whose layer panes snapshot.
class RenderGlassBackdrop extends RenderProxyBox {
  RenderGlassBackdrop(this._stage);

  GlassStageController _stage;

  set stage(GlassStageController value) {
    if (value == _stage) return;
    if (_stage._backdrop == this) _stage._backdrop = null;
    _stage = value;
    if (attached) _stage._backdrop = this;
  }

  /// When this boundary last painted, in [_GlassFrames.serial] order.
  int _paintedAt = 0;

  @override
  bool get isRepaintBoundary => true;

  @override
  void paint(PaintingContext context, Offset offset) {
    _paintedAt = ++_GlassFrames.serial;
    super.paint(context, offset);
  }

  OffsetLayer? get snapshotLayer => layer as OffsetLayer?;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _stage._backdrop = this;
  }

  @override
  void detach() {
    if (_stage._backdrop == this) _stage._backdrop = null;
    super.detach();
  }
}

/// A rounded pane of liquid glass with [child] on top.
class LiquidGlass extends SingleChildRenderObjectWidget {
  const LiquidGlass({super.key, required this.material, required this.radius, super.child});

  final GlassMaterial material;
  final double radius;

  @override
  RenderLiquidGlass createRenderObject(BuildContext context) {
    LiquidGlassShader.ensureLoaded();
    return RenderLiquidGlass(
      stage: GlassStage.maybeOf(context),
      material: material,
      radius: radius,
      devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
    );
  }

  @override
  void updateRenderObject(BuildContext context, RenderLiquidGlass renderObject) {
    renderObject
      ..stage = GlassStage.maybeOf(context)
      ..material = material
      ..radius = radius
      ..devicePixelRatio = MediaQuery.devicePixelRatioOf(context);
  }
}

class RenderLiquidGlass extends RenderProxyBox {
  RenderLiquidGlass({
    required this._stage,
    required this._material,
    required this._radius,
    required this._devicePixelRatio,
  });

  /// Snapshot texels per logical pixel. Bilinear magnification of the
  /// coarse snapshot adds to the frost, so text behind the glass turns into
  /// soft texture instead of competing with the labels on it, and the
  /// texture stays small.
  static const _quality = 0.35;

  /// Direction towards the light (top left, like Apple's).
  static const _light = Offset(-0.6, -0.8);

  GlassStageController? _stage;
  set stage(GlassStageController? value) {
    if (value == _stage) return;
    _stage?._panes.remove(this);
    _stage = value;
    if (attached) _stage?._panes.add(this);
    markNeedsPaint();
  }

  GlassMaterial _material;
  set material(GlassMaterial value) {
    if (value == _material) return;
    _material = value;
    markNeedsPaint();
  }

  double _radius;
  set radius(double value) {
    if (value == _radius) return;
    _radius = value;
    markNeedsPaint();
  }

  double _devicePixelRatio;
  set devicePixelRatio(double value) {
    if (value == _devicePixelRatio) return;
    _devicePixelRatio = value;
    markNeedsPaint();
  }

  ui.FragmentShader? _shader;
  ui.Image? _lastSnapshot;
  RenderGlassBackdrop? _snappedFrom;
  int _snappedAt = 0;

  /// Whether the backdrop repainted after this pane took its snapshot.
  bool get _missedBackdropPaint {
    final b = _snappedFrom;
    return attached && b != null && b.attached && b._paintedAt > _snappedAt;
  }

  @override
  bool get isRepaintBoundary => true;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _stage?._panes.add(this);
    _GlassFrames.add(this);
  }

  @override
  void detach() {
    _stage?._panes.remove(this);
    _GlassFrames.remove(this);
    super.detach();
  }

  @override
  void dispose() {
    _lastSnapshot?.dispose();
    _lastSnapshot = null;
    _shader?.dispose();
    _shader = null;
    super.dispose();
  }

  bool _isInside(RenderObject ancestor) {
    for (RenderObject? node = parent; node != null; node = node.parent) {
      if (identical(node, ancestor)) return true;
    }
    return false;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!_paintGlass(context.canvas, offset)) _paintFallback(context.canvas, offset);
    super.paint(context, offset);
  }

  /// Tinted fill with a rim, for the first frame and for panes without a
  /// backdrop. Opaque enough to keep labels readable.
  void _paintFallback(Canvas canvas, Offset offset) {
    final rrect = RRect.fromRectAndRadius(offset & size, Radius.circular(_radius));
    final tint = _material.tint;
    canvas.drawRRect(rrect, Paint()..color = tint.withValues(alpha: tint.a < 0.72 ? 0.72 : tint.a));
    canvas.drawRRect(
      rrect.deflate(0.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = const Color(0x59FFFFFF),
    );
  }

  bool _paintGlass(Canvas canvas, Offset offset) {
    final program = LiquidGlassShader.program;
    final backdrop = _stage?._backdrop;
    final layer = backdrop?.snapshotLayer;
    if (program == null ||
        backdrop == null ||
        layer == null ||
        !backdrop.attached ||
        !backdrop.hasSize ||
        size.isEmpty ||
        _isInside(backdrop)) {
      return false;
    }

    final inBackdrop = MatrixUtils.transformRect(getTransformTo(backdrop), Offset.zero & size);
    final scale = inBackdrop.width / size.width;
    final m = _material;
    final pad = (m.refraction * (1 + m.dispersion) + m.frost + 2) * scale;
    final snapRect = inBackdrop.inflate(pad).intersect(Offset.zero & backdrop.size);
    if (snapRect.isEmpty || !scale.isFinite || scale <= 0) return false;

    final ratio = (_devicePixelRatio * _quality).clamp(0.25, 1.0);
    final ui.Image image;
    try {
      image = layer.toImageSync(snapRect, pixelRatio: ratio);
    } on Object catch (e) {
      debugPrint('Liquid glass snapshot failed: $e');
      return false;
    }

    _snappedFrom = backdrop;
    _snappedAt = ++_GlassFrames.serial;

    final shader = _shader ??= program.fragmentShader();
    var i = 0;
    void f(double v) => shader.setFloat(i++, v);
    f(size.width);
    f(size.height);
    f(_radius);
    f(inBackdrop.left - snapRect.left);
    f(inBackdrop.top - snapRect.top);
    f(snapRect.width);
    f(snapRect.height);
    f(scale);
    f(m.refraction);
    f(m.bevel);
    f(m.dispersion);
    f(m.frost);
    f(m.tint.r);
    f(m.tint.g);
    f(m.tint.b);
    f(m.tint.a);
    f(m.saturation);
    f(m.highlight);
    f(_light.dx);
    f(_light.dy);
    shader.setImageSampler(0, image, filterQuality: FilterQuality.low);

    canvas
      ..save()
      ..translate(offset.dx, offset.dy)
      ..drawRect(Offset.zero & size, Paint()..shader = shader)
      ..restore();

    // The previous snapshot is no longer referenced by any pending frame.
    _lastSnapshot?.dispose();
    _lastSnapshot = image;
    return true;
  }
}

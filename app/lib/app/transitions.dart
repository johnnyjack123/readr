import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../core/design/tokens.dart';

/// How a page enters and leaves.
enum PageMotion {
  /// Slides in from the trailing edge; the page below drifts back.
  push,

  /// Grows out of the tapped card (see [ReaderLaunch]) and shrinks back
  /// into it; the page below dims.
  zoom,

  /// Cross-fade, for overlays like search.
  fade,
}

/// Where the next reader opens from, so it can grow out of the tapped card
/// and shrink back into it on the way out.
abstract final class ReaderLaunch {
  static (Rect, double)? _next;

  /// Records [context]'s box (the card that was tapped) as the origin of the
  /// next zoom page.
  static void from(BuildContext context, {double radius = 0}) {
    final box = context.findRenderObject();
    if (box is RenderBox && box.attached && box.hasSize) {
      _next = (box.localToGlobal(Offset.zero) & box.size, radius);
    }
  }

  static (Rect, double)? _take() {
    final o = _next;
    _next = null;
    return o;
  }
}

/// A page whose route animates with the theme's motion tokens and tells
/// the page below how to move along (a delegated transition), so both
/// halves of a transition share one curve and one duration.
class ReadrPage<T> extends Page<T> {
  ReadrPage({required this.child, required this.motion, required this.tokens, super.key, super.name, super.arguments})
    : origin = motion == PageMotion.zoom ? ReaderLaunch._take() : null;

  final Widget child;
  final PageMotion motion;

  /// Motion and colour tokens at the time of the push.
  final ReadrTokens tokens;

  /// Card the page grows out of (zoom only).
  final (Rect, double)? origin;

  @override
  Route<T> createRoute(BuildContext context) => _ReadrRoute<T>(this);
}

class _ReadrRoute<T> extends PageRoute<T> {
  // The origin is kept from the first page: go_router may rebuild the page,
  // and the way back should still lead into the card.
  _ReadrRoute(ReadrPage<T> page) : _origin = page.origin, super(settings: page);

  final (Rect, double)? _origin;
  CurvedAnimation? _curved;
  CurvedAnimation? _belowCurved;

  /// A back swipe is moving this page: the transition follows the finger
  /// (linear) until the page has settled again.
  bool _swiping = false;
  NavigatorState? _swipeNavigator;
  final _guards = <_SwipeBackGuardState>{};

  ReadrPage<T> get _page => settings as ReadrPage<T>;
  ReadrMotion get _m => _page.tokens.motion;
  PageMotion get _kind => _m.reduced ? PageMotion.fade : _page.motion;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get maintainState => true;

  @override
  Duration get transitionDuration => switch (_kind) {
    PageMotion.fade => _m.medium,
    _ => _m.slow,
  };

  @override
  Duration get reverseTransitionDuration =>
      _kind == PageMotion.zoom ? _m.quickExitOf(transitionDuration) : _m.exitOf(transitionDuration);

  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation) =>
      _page.child;

  // ------------------------------------------------------------ back swipe

  /// Whether a swipe to the right may take this page back now.
  bool get _canSwipeBack =>
      _kind != PageMotion.fade &&
      isCurrent &&
      popGestureEnabled &&
      !(navigator?.userGestureInProgress ?? true) &&
      _guards.every((g) => g.widget.allow());

  void _swipeStart() {
    _swiping = true;
    _swipeNavigator = navigator!..didStartUserGesture();
  }

  /// [delta] is the drag as a share of the screen width.
  void _swipeUpdate(double delta) {
    final c = controller;
    if (c != null) c.value -= delta;
  }

  /// Pops on a fling to the right or past half way, otherwise the page
  /// springs back. [velocity] is in screen widths per second.
  void _swipeEnd(double velocity) {
    final c = controller;
    final nav = _swipeNavigator;
    if (c == null || nav == null) return _swipeDone();
    final pop = velocity.abs() >= 1 ? velocity > 0 : c.value < 0.5;
    // The finger's speed carries on and eases out; the time scales with
    // what is left of the way.
    const curve = Curves.fastLinearToSlowEaseIn;
    if (pop) {
      nav.pop();
      if (c.isAnimating) {
        unawaited(c.animateBack(0, duration: _m.medium * c.value.clamp(0.2, 1.0), curve: curve));
      }
    } else {
      unawaited(c.animateTo(1, duration: _m.medium * (1 - c.value).clamp(0.2, 1.0), curve: curve));
    }
    if (!c.isAnimating) return _swipeDone();
    late final AnimationStatusListener settled;
    settled = (_) {
      c.removeStatusListener(settled);
      _swipeDone();
    };
    c.addStatusListener(settled);
  }

  void _swipeDone() {
    _swiping = false;
    _swipeNavigator?.didStopUserGesture();
    _swipeNavigator = null;
  }

  CurvedAnimation _curve(CurvedAnimation? cached, Animation<double> parent) {
    if (cached != null && cached.parent == parent && cached.curve == _m.enter) return cached;
    cached?.dispose();
    return CurvedAnimation(parent: parent, curve: _m.enter, reverseCurve: _m.exit);
  }

  @override
  void dispose() {
    _curved?.dispose();
    _belowCurved?.dispose();
    super.dispose();
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final cached = _curved = _curve(_curved, animation);
    final Animation<double> curved = _swiping ? animation : cached;
    final Widget moving = switch (_kind) {
      PageMotion.fade => FadeTransition(opacity: curved, child: child),
      PageMotion.push => SlideTransition(
        position: Tween(begin: const Offset(1, 0), end: Offset.zero).animate(curved),
        child: _EdgeShadow(animation: animation, shadows: _page.tokens.depth.shadows(3), child: child),
      ),
      PageMotion.zoom => _ZoomIn(animation: curved, origin: _origin, child: child),
    };
    if (_kind == PageMotion.fade) return moving;
    return _BackSwipe(route: this, child: moving);
  }

  // An instance tear-off: never equal to another route's, so the page below
  // always takes this route's lead (see ModalRoute.didChangeNext).
  @override
  DelegatedTransitionBuilder? get delegatedTransition => _below;

  Widget? _below(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    bool allowSnapshotting,
    Widget? child,
  ) {
    if (child == null || _kind == PageMotion.fade) return child;
    final cached = _belowCurved = _curve(_belowCurved, secondaryAnimation);
    final Animation<double> curved = _swiping ? secondaryAnimation : cached;
    final scrim = _page.tokens.colors.scrim;
    final dim = AnimatedBuilder(
      animation: curved,
      builder: (context, child) => Stack(
        fit: StackFit.passthrough,
        children: [
          child!,
          if (curved.value > 0)
            Positioned.fill(
              child: IgnorePointer(
                child: ColoredBox(color: scrim.withValues(alpha: scrim.a * 0.6 * curved.value)),
              ),
            ),
        ],
      ),
      child: child,
    );
    if (_kind == PageMotion.zoom) return dim;
    // The page below drifts a third of the way out while the new one
    // covers it, like a stack of cards.
    return SlideTransition(
      position: Tween(begin: Offset.zero, end: const Offset(-0.3, 0)).animate(curved),
      child: dim,
    );
  }
}

/// Shadow on the edge of a sliding page, only while it slides: a resting
/// page has nothing below it to cast onto.
class _EdgeShadow extends StatelessWidget {
  const _EdgeShadow({required this.animation, required this.shadows, required this.child});

  final Animation<double> animation;
  final List<BoxShadow> shadows;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) => DecoratedBox(
        decoration: BoxDecoration(boxShadow: animation.isAnimating ? shadows : null),
        child: child,
      ),
    );
  }
}

/// The incoming page grows from the tapped card to the full screen: its
/// content is scaled to cover the card and clipped to the card's corners,
/// and fades in over the first part of the way.
class _ZoomIn extends StatelessWidget {
  const _ZoomIn({required this.animation, required this.origin, required this.child});

  final Animation<double> animation;
  final (Rect, double)? origin;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      child: child,
      // The tree keeps one shape at every value, so the page inside is never
      // rebuilt when the animation ends.
      builder: (context, child) {
        final v = animation.value;
        final size = MediaQuery.sizeOf(context);
        final full = Offset.zero & size;
        final o = origin;
        // Without a card (deep link, search result) the page grows from
        // slightly smaller than the screen.
        final from = o?.$1 ?? Rect.fromCenter(center: full.center, width: size.width * 0.9, height: size.height * 0.9);
        final rect = Rect.lerp(from, full, v)!;
        final radius = lerpDouble(o?.$2 ?? 0, 0, v)!;
        final scale = math.max(rect.width / size.width, rect.height / size.height);
        final fade = (v / 0.35).clamp(0.0, 1.0);
        return Stack(
          children: [
            Positioned.fromRect(
              rect: rect,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(radius),
                clipBehavior: v >= 1 ? Clip.none : Clip.antiAlias,
                child: Opacity(
                  opacity: fade,
                  child: OverflowBox(
                    alignment: Alignment.topCenter,
                    minWidth: size.width,
                    maxWidth: size.width,
                    minHeight: size.height,
                    maxHeight: size.height,
                    child: Transform.scale(scale: scale, alignment: Alignment.topCenter, child: child),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Swiping right anywhere on a page that slid or zoomed in takes it back,
/// the page following the finger. Only touch and pens swipe; horizontal
/// gestures inside the page (a pager, a zoomed PDF) win over it.
class _BackSwipe extends StatelessWidget {
  const _BackSwipe({required this.route, required this.child});

  final _ReadrRoute<dynamic> route;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final width = math.max(1.0, box.maxWidth);
        return RawGestureDetector(
          behavior: HitTestBehavior.translucent,
          gestures: {
            _RightSwipeRecognizer: GestureRecognizerFactoryWithHandlers<_RightSwipeRecognizer>(
              () => _RightSwipeRecognizer(allowed: () => route._canSwipeBack),
              (r) => r
                ..onStart = ((_) => route._swipeStart())
                ..onUpdate = ((d) => route._swipeUpdate((d.primaryDelta ?? 0) / width))
                ..onEnd = ((d) => route._swipeEnd(d.velocity.pixelsPerSecond.dx / width))
                ..onCancel = (() => route._swipeEnd(0)),
            ),
          },
          child: child,
        );
      },
    );
  }
}

/// A horizontal drag that only starts towards the right and clearly more
/// sideways than up or down, so scrolling a page never turns into a swipe.
class _RightSwipeRecognizer extends HorizontalDragGestureRecognizer {
  _RightSwipeRecognizer({required this.allowed})
    : super(
        supportedDevices: const {PointerDeviceKind.touch, PointerDeviceKind.stylus, PointerDeviceKind.invertedStylus},
      );

  final bool Function() allowed;
  double _dx = 0;
  double _dy = 0;

  @override
  bool isPointerAllowed(PointerEvent event) => super.isPointerAllowed(event) && allowed();

  @override
  void addAllowedPointer(PointerDownEvent event) {
    _dx = 0;
    _dy = 0;
    super.addAllowedPointer(event);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerMoveEvent) {
      _dx += event.delta.dx;
      _dy += event.delta.dy;
    }
    super.handleEvent(event);
  }

  @override
  bool hasSufficientGlobalDistanceToAccept(PointerDeviceKind pointerDeviceKind, double? deviceTouchSlop) =>
      _dx > computeHitSlop(pointerDeviceKind, gestureSettings) && _dx > 2 * _dy.abs();
}

/// Lets a page veto the back swipe while its own gestures need sideways
/// drags, e.g. a zoomed-in PDF that pans or a marker that draws. [allow] is
/// asked when a finger touches down.
class SwipeBackGuard extends StatefulWidget {
  const SwipeBackGuard({super.key, required this.allow, required this.child});

  final bool Function() allow;
  final Widget child;

  @override
  State<SwipeBackGuard> createState() => _SwipeBackGuardState();
}

class _SwipeBackGuardState extends State<SwipeBackGuard> {
  _ReadrRoute<dynamic>? _route;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route == _route) return;
    _route?._guards.remove(this);
    _route = route is _ReadrRoute ? route : null;
    _route?._guards.add(this);
  }

  @override
  void dispose() {
    _route?._guards.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

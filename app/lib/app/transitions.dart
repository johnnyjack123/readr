import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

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
    final curved = _curved = _curve(_curved, animation);
    switch (_kind) {
      case PageMotion.fade:
        return FadeTransition(opacity: curved, child: child);
      case PageMotion.push:
        return SlideTransition(
          position: Tween(begin: const Offset(1, 0), end: Offset.zero).animate(curved),
          child: _EdgeShadow(animation: animation, shadows: _page.tokens.depth.shadows(3), child: child),
        );
      case PageMotion.zoom:
        return _ZoomIn(animation: curved, origin: _origin, child: child);
    }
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
    final curved = _belowCurved = _curve(_belowCurved, secondaryAnimation);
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

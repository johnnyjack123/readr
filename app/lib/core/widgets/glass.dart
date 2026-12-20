import 'dart:ui';

import 'package:flutter/material.dart';

import '../design/tokens.dart';
import 'liquid_glass.dart';

/// Floating chrome surface (navigation, reader bars).
///
/// Themes with a [GlassMaterial] get refracting liquid glass when a
/// [GlassStage] provides a backdrop; otherwise the surface is the theme's
/// chrome colour over a backdrop blur.
class Glass extends StatelessWidget {
  const Glass({super.key, required this.child, this.radius, this.padding, this.level = 2, this.color});

  final Widget child;
  final BorderRadius? radius;
  final EdgeInsetsGeometry? padding;
  final int level;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final r = radius ?? t.shape.chipRadius;
    final content = Padding(padding: padding ?? EdgeInsets.zero, child: child);
    final liquid = t.depth.liquid;
    if (liquid != null && GlassStage.maybeOf(context) != null) {
      return DecoratedBox(
        decoration: BoxDecoration(borderRadius: r, boxShadow: t.depth.shadows(level)),
        child: LiquidGlass(material: liquid, radius: r.topLeft.x, child: content),
      );
    }
    final fill = color ?? t.colors.chrome;
    final sigma = t.depth.glassBlur;
    if (sigma <= 0) {
      return DecoratedBox(
        decoration: t.depth.decoration(color: fill, radius: r, level: level),
        child: content,
      );
    }
    // Shadow outside the clip, blur inside it.
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: r, boxShadow: t.depth.shadows(level)),
      child: ClipRRect(
        borderRadius: r,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
          child: DecoratedBox(
            decoration: t.depth
                .decoration(color: fill, radius: r, level: 0)
                .copyWith(border: t.depth.separation == Separation.shadow ? null : Border.all(color: t.depth.hairline)),
            child: content,
          ),
        ),
      ),
    );
  }
}

/// A static chrome surface for places where nothing scrolls behind it (the
/// desktop side bar): same look as [Glass] without the cost of a backdrop
/// blur, which would only blur the plain canvas.
class ChromePanel extends StatelessWidget {
  const ChromePanel({super.key, required this.child, required this.radius, this.padding, this.level = 1});

  final Widget child;
  final BorderRadius radius;
  final EdgeInsetsGeometry? padding;
  final int level;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final liquid = t.depth.liquid;
    if (liquid != null && GlassStage.maybeOf(context) != null) {
      return Glass(radius: radius, padding: padding, level: level, child: child);
    }
    return DecoratedBox(
      decoration: t.depth
          .decoration(color: t.colors.chrome.withValues(alpha: 1), radius: radius, level: level)
          .copyWith(border: t.depth.separation == Separation.shadow ? null : Border.all(color: t.depth.hairline)),
      child: Padding(padding: padding ?? EdgeInsets.zero, child: child),
    );
  }
}

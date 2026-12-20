import 'dart:ui';

import 'package:flutter/material.dart';

import '../design/tokens.dart';

/// Floating chrome surface (navigation, reader bars) with backdrop blur.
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
    final body = DecoratedBox(
      decoration: t.depth.decoration(color: color ?? t.colors.chrome, radius: r, level: level),
      child: Padding(padding: padding ?? EdgeInsets.zero, child: child),
    );
    final sigma = t.depth.glassBlur;
    if (sigma <= 0) return body;
    // Shadow outside the clip, blur inside it.
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: r, boxShadow: t.depth.shadows(level)),
      child: ClipRRect(
        borderRadius: r,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
          child: DecoratedBox(
            decoration: t.depth
                .decoration(color: color ?? t.colors.chrome, radius: r, level: 0)
                .copyWith(border: t.depth.separation == Separation.shadow ? null : Border.all(color: t.depth.hairline)),
            child: Padding(padding: padding ?? EdgeInsets.zero, child: child),
          ),
        ),
      ),
    );
  }
}

import 'package:material_ui/material_ui.dart';

import '../design/tokens.dart';
import 'pressable.dart';

/// Icon-only button with a 44 pt hit target and a mandatory label.
class IconBtn extends StatelessWidget {
  const IconBtn({
    super.key,
    required this.icon,
    required this.label,
    this.onTap,
    this.color,
    this.background,
    this.size = 24,
    this.active = false,
    this.activeColor,
    this.activeBackground,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final Color? color;
  final Color? background;
  final double size;

  /// Toggle state (e.g. bookmark set); animates colour and icon scale.
  final bool active;
  final Color? activeColor;
  final Color? activeBackground;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final m = context.motion;
    final fg = active ? (activeColor ?? t.colors.accent) : (color ?? t.colors.onCanvas);
    final bg = active ? (activeBackground ?? background) : background;
    final disabled = onTap == null;
    return Tooltip(
      message: label,
      child: Pressable(
        onTap: onTap,
        semanticLabel: label,
        radius: BorderRadius.circular(t.space.hitTarget),
        pressedScale: 1.15,
        bulge: true,
        child: AnimatedContainer(
          duration: m.medium,
          curve: m.standard,
          width: t.space.hitTarget,
          height: t.space.hitTarget,
          decoration: BoxDecoration(color: bg ?? Colors.transparent, shape: BoxShape.circle),
          alignment: Alignment.center,
          child: AnimatedSwitcher(
            duration: m.medium,
            switchInCurve: m.emphasized,
            switchOutCurve: m.exit,
            transitionBuilder: (child, a) => ScaleTransition(
              scale: a,
              child: FadeTransition(opacity: a, child: child),
            ),
            child: Icon(
              icon,
              key: ValueKey(icon.codePoint ^ (active ? 1 : 0)),
              size: size,
              color: disabled ? fg.withValues(alpha: 0.38) : fg,
            ),
          ),
        ),
      ),
    );
  }
}

import 'package:material_ui/material_ui.dart';

import '../design/tokens.dart';
import 'pressable.dart';

/// Grouped settings container. Uses surface tokens so every theme restyles
/// the settings screens completely.
class SettingsGroup extends StatelessWidget {
  const SettingsGroup({super.key, this.title, required this.children, this.footer});

  final String? title;
  final List<Widget> children;
  final String? footer;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = t.colors;
    return Padding(
      padding: EdgeInsets.only(bottom: t.space.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null)
            Padding(
              padding: EdgeInsets.fromLTRB(t.space.lg, 0, t.space.lg, t.space.sm),
              child: Text(title!.toUpperCase(), style: t.text.overline.copyWith(color: c.onCanvasMuted)),
            ),
          DecoratedBox(
            decoration: t.depth.decoration(color: c.surface, radius: t.shape.cardRadius, level: 1),
            child: ClipRRect(
              borderRadius: t.shape.cardRadius,
              child: Column(
                children: [
                  for (var i = 0; i < children.length; i++) ...[
                    if (i > 0) Divider(height: 1, indent: t.space.lg, endIndent: t.space.lg, color: c.divider),
                    children[i],
                  ],
                ],
              ),
            ),
          ),
          if (footer != null)
            Padding(
              padding: EdgeInsets.fromLTRB(t.space.lg, t.space.sm, t.space.lg, 0),
              child: Text(footer!, style: t.text.caption.copyWith(color: c.onCanvasMuted)),
            ),
        ],
      ),
    );
  }
}

class SettingsTile extends StatelessWidget {
  const SettingsTile({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.leading,
    this.trailing,
    this.onTap,
    this.danger = false,
    this.wideTrailing = false,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;

  /// Shown in place of [icon], e.g. a small preview picture.
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool danger;

  /// The trailing control (e.g. choice pills) moves below the title on
  /// narrow tiles, so neither has to break inside a word.
  final bool wideTrailing;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = t.colors;
    final fg = danger ? c.danger : c.onSurface;
    const iconSize = 22.0;
    Widget row({required bool withTrailing}) => Row(
      children: [
        if (leading != null) ...[
          leading!,
          SizedBox(width: t.space.md),
        ] else if (icon != null) ...[
          Icon(icon, size: iconSize, color: danger ? c.danger : c.onSurfaceMuted),
          SizedBox(width: t.space.md),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(title, style: t.text.label.copyWith(color: fg)),
              if (subtitle != null) ...[
                SizedBox(height: t.space.xxs),
                Text(subtitle!, style: t.text.caption.copyWith(color: c.onSurfaceMuted)),
              ],
            ],
          ),
        ),
        if (withTrailing && trailing != null) ...[SizedBox(width: t.space.md), trailing!],
      ],
    );
    final content = ConstrainedBox(
      constraints: BoxConstraints(minHeight: t.space.hitTarget + t.space.md),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: t.space.lg, vertical: t.space.sm),
        child: !wideTrailing || trailing == null
            ? row(withTrailing: true)
            : LayoutBuilder(
                builder: (context, box) {
                  if (box.maxWidth >= t.space.hitTarget * 10) {
                    return row(withTrailing: true);
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      row(withTrailing: false),
                      SizedBox(height: t.space.sm),
                      Padding(
                        padding: EdgeInsetsDirectional.only(start: icon == null ? 0 : iconSize + t.space.md),
                        child: trailing!,
                      ),
                    ],
                  );
                },
              ),
      ),
    );
    if (onTap == null) return content;
    return Pressable(onTap: onTap, pressedScale: 0.99, radius: BorderRadius.zero, child: content);
  }
}

class SwitchTile extends StatelessWidget {
  const SwitchTile({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final bool value;

  /// Null disables the switch (shown greyed out, ignores taps).
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => SettingsTile(
    title: title,
    subtitle: subtitle,
    icon: icon,
    onTap: onChanged == null ? null : () => onChanged!(!value),
    trailing: Switch(value: value, onChanged: onChanged),
  );
}

class SliderTile extends StatelessWidget {
  const SliderTile({
    super.key,
    required this.title,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.divisions,
    this.format,
    this.icon,
  });

  final String title;
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final ValueChanged<double> onChanged;
  final String Function(double)? format;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = t.colors;
    return Padding(
      padding: EdgeInsets.fromLTRB(t.space.lg, t.space.md, t.space.sm, t.space.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (icon != null) ...[Icon(icon, size: 22, color: c.onSurfaceMuted), SizedBox(width: t.space.md)],
              Expanded(
                child: Text(title, style: t.text.label.copyWith(color: c.onSurface)),
              ),
              Padding(
                padding: EdgeInsets.only(right: t.space.sm),
                child: Text(
                  format?.call(value) ?? value.toStringAsFixed(1),
                  style: t.text.caption.copyWith(color: c.onSurfaceMuted),
                ),
              ),
            ],
          ),
          Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            label: format?.call(value),
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

/// Segmented single choice rendered as pills.
class ChoicePills<T> extends StatelessWidget {
  const ChoicePills({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    required this.label,
  });

  final List<T> options;
  final T value;
  final ValueChanged<T> onChanged;
  final String Function(T) label;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = t.colors;
    final m = context.motion;
    return Wrap(
      spacing: t.space.sm,
      runSpacing: t.space.sm,
      children: [
        for (final o in options)
          Pressable(
            onTap: () => onChanged(o),
            radius: t.shape.chipRadius,
            semanticLabel: label(o),
            child: AnimatedContainer(
              duration: m.medium,
              curve: m.standard,
              constraints: BoxConstraints(minHeight: t.space.hitTarget - 4),
              padding: EdgeInsets.symmetric(horizontal: t.space.lg, vertical: t.space.sm),
              decoration: BoxDecoration(color: o == value ? c.accent : c.sunken, borderRadius: t.shape.chipRadius),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedSize(
                    duration: m.medium,
                    curve: m.emphasized,
                    child: o == value
                        ? Padding(
                            padding: EdgeInsets.only(right: t.space.xs),
                            child: Icon(Icons.check_rounded, size: 16, color: c.onAccent),
                          )
                        : const SizedBox.shrink(),
                  ),
                  Text(label(o), style: t.text.label.copyWith(color: o == value ? c.onAccent : c.onSurface)),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

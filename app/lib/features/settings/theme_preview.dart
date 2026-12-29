import 'package:material_ui/material_ui.dart';

import '../../core/design/theme_spec.dart';
import '../../core/design/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';

/// Miniature of the feed rendered with [spec]'s own tokens, so the picker
/// shows each theme as it really looks rather than as a colour swatch.
class ThemePreview extends StatelessWidget {
  const ThemePreview({super.key, required this.spec, required this.selected, required this.onTap});

  final ReadrThemeSpec spec;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // Selection ring uses the *current* theme so it reads on the page.
    final outer = context.tokens;
    final m = context.motion;
    final t = spec.tokens;
    final c = t.colors;
    final l = context.l10n;
    final mini = Container(
      decoration: BoxDecoration(gradient: t.canvasGradient, borderRadius: outer.shape.cardRadius),
      padding: const EdgeInsets.fromLTRB(10, 12, 10, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(color: c.chipSelected, borderRadius: BorderRadius.circular(99)),
                child: Text(l.commonAll, style: t.text.label.copyWith(fontSize: 10, color: c.onChipSelected)),
              ),
              const SizedBox(width: 6),
              Text(l.commonArticles, style: t.text.label.copyWith(fontSize: 10, color: c.onCanvasMuted)),
            ],
          ),
          const SizedBox(height: 10),
          Expanded(
            child: Container(
              decoration: t.depth.decoration(
                color: c.card,
                radius: BorderRadius.circular(t.shape.card * 0.5),
                level: 1,
              ),
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text(
                    l.settingsThemePreviewTitle,
                    maxLines: 2,
                    style: t.text.display.copyWith(fontSize: 19, height: 1.05, color: c.onCard),
                  ),
                  const SizedBox(height: 6),
                  Container(height: 3, width: 46, color: c.onCardMuted),
                  const SizedBox(height: 4),
                  Container(height: 3, width: 30, color: c.onCardMuted),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(
                      value: 0.4,
                      minHeight: 3,
                      color: c.accent,
                      backgroundColor: c.onCard.withValues(alpha: 0.18),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],
      ),
    );
    return Pressable(
      onTap: onTap,
      haptic: true,
      radius: outer.shape.cardRadius,
      semanticLabel: selected ? l.settingsThemeOptionSelected(spec.name) : l.settingsThemeOption(spec.name),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedContainer(
            duration: m.medium,
            curve: m.standard,
            width: 132,
            height: 176,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              borderRadius: outer.shape.cardRadius + BorderRadius.circular(3),
              border: Border.all(color: selected ? outer.colors.focus : Colors.transparent, width: 2.5),
            ),
            child: mini,
          ),
          SizedBox(height: outer.space.sm),
          Text(spec.name, style: outer.text.label.copyWith(color: outer.colors.onSurface)),
          SizedBox(
            width: 132,
            child: Text(
              spec.tagline,
              maxLines: 2,
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
              style: outer.text.caption.copyWith(color: outer.colors.onSurfaceMuted),
            ),
          ),
        ],
      ),
    );
  }
}

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/design/theme_spec.dart';
import '../../core/design/themes/registry.dart';
import '../../core/design/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';

/// Storybook: every primitive in every state, rendered under any theme.
/// This is where a new component or theme gets checked before shipping.
/// A developer tool, so its sample content is English only.
class GalleryScreen extends StatefulWidget {
  const GalleryScreen({super.key});

  @override
  State<GalleryScreen> createState() => _GalleryScreenState();
}

class _GalleryScreenState extends State<GalleryScreen> {
  int _theme = 0;

  @override
  Widget build(BuildContext context) {
    final spec = readrThemes[_theme];
    return AnimatedTheme(
      data: buildThemeData(spec),
      child: Builder(
        builder: (context) {
          final t = context.tokens;
          final c = t.colors;
          return Scaffold(
            backgroundColor: c.canvasBottom,
            body: CanvasBackground(
              child: SafeArea(
                child: Column(
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(t.space.sm, t.space.sm, t.space.gutter, 0),
                      child: Row(
                        children: [
                          IconBtn(
                            icon: LucideIcons.chevronLeft,
                            label: context.l10n.commonBack,
                            onTap: () => context.canPop() ? context.pop() : context.go('/settings'),
                          ),
                          Expanded(
                            child: PillTabs(
                              labels: [for (final s in readrThemes) s.name],
                              selected: _theme,
                              onSelect: (i) => setState(() => _theme = i),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Divider(color: c.divider, height: t.space.lg),
                    Expanded(child: _GalleryBody(spec: spec)),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _GalleryBody extends StatefulWidget {
  const _GalleryBody({required this.spec});

  final ReadrThemeSpec spec;

  @override
  State<_GalleryBody> createState() => _GalleryBodyState();
}

class _GalleryBodyState extends State<_GalleryBody> {
  bool _switch = true;
  double _slider = 0.4;
  int _pill = 1;
  String _choice = 'b';

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = t.colors;
    Widget section(String title, List<Widget> children) => Padding(
      padding: EdgeInsets.only(bottom: t.space.xxl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title.toUpperCase(), style: t.text.overline.copyWith(color: c.onCanvasMuted)),
          SizedBox(height: t.space.md),
          ...children,
        ],
      ),
    );
    Widget swatch(String name, Color bg, Color fg) => Container(
      width: 112,
      height: 64,
      padding: EdgeInsets.all(t.space.sm),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: t.shape.controlRadius,
        border: Border.all(color: c.outline),
      ),
      child: Text(name, style: t.text.caption.copyWith(color: fg)),
    );

    return ListView(
      padding: EdgeInsets.fromLTRB(t.space.gutter, t.space.md, t.space.gutter, t.space.xxxl),
      children: [
        Text(widget.spec.name, style: t.text.hero.copyWith(color: c.onCanvas)),
        Text(widget.spec.tagline, style: t.text.body.copyWith(color: c.onCanvasMuted)),
        SizedBox(height: t.space.xl),
        section('Color pairs', [
          Wrap(
            spacing: t.space.sm,
            runSpacing: t.space.sm,
            children: [
              swatch('canvas / onCanvas', c.canvasTop, c.onCanvas),
              swatch('surface / onSurface', c.surface, c.onSurface),
              swatch('raised', c.surfaceRaised, c.onSurface),
              swatch('sunken', c.sunken, c.onSurfaceMuted),
              swatch('card / onCard', c.card, c.onCard),
              swatch('accent / onAccent', c.accent, c.onAccent),
              swatch('chip', c.chip, c.onChip),
              swatch('chipSelected', c.chipSelected, c.onChipSelected),
              swatch('danger', c.danger, c.onDanger),
              swatch('success', c.success, c.onSuccess),
              swatch('paper / ink', c.paper, c.ink),
            ],
          ),
        ]),
        section('Typography', [
          Text('Hero Display', style: t.text.hero.copyWith(color: c.onCanvas)),
          Text('Display', style: t.text.display.copyWith(color: c.onCanvas)),
          Text('Headline – section heading', style: t.text.headline.copyWith(color: c.onCanvas)),
          Text('Title – title line', style: t.text.title.copyWith(color: c.onCanvas)),
          Text(
            'Body – running text for descriptions that may well wrap across several lines.',
            style: t.text.body.copyWith(color: c.onCanvas),
          ),
          Text('Label · Caption muted', style: t.text.label.copyWith(color: c.onCanvas)),
          Text('Caption – metadata', style: t.text.caption.copyWith(color: c.onCanvasMuted)),
          Text('OVERLINE', style: t.text.overline.copyWith(color: c.onCanvasMuted)),
          Text('1.234', style: t.text.numeric.copyWith(color: c.onCanvas)),
        ]),
        section('Buttons', [
          Wrap(
            spacing: t.space.sm,
            runSpacing: t.space.sm,
            children: [
              FilledButton(onPressed: () {}, child: const Text('Primary')),
              const FilledButton(onPressed: null, child: Text('Disabled')),
              OutlinedButton(onPressed: () {}, child: const Text('Secondary')),
              TextButton(onPressed: () {}, child: const Text('Text')),
              FilledButton.icon(onPressed: () {}, icon: const Icon(LucideIcons.plus), label: const Text('With icon')),
            ],
          ),
          SizedBox(height: t.space.md),
          Row(
            children: [
              IconBtn(icon: LucideIcons.bookmark, label: 'Standard', onTap: () {}),
              IconBtn(icon: LucideIcons.bookmarkCheck, label: 'Active', active: true, onTap: () {}),
              const IconBtn(icon: LucideIcons.bookmark, label: 'Disabled'),
              IconBtn(icon: LucideIcons.search, label: 'With background', background: c.chip, onTap: () {}),
            ],
          ),
        ]),
        section('Tabs & choice', [
          PillTabs(
            labels: const ['Continue reading', 'All', 'Sci-fi', 'Articles'],
            selected: _pill,
            onSelect: (i) => setState(() => _pill = i),
          ),
          SizedBox(height: t.space.md),
          ChoicePills<String>(
            options: const ['a', 'b', 'c'],
            value: _choice,
            label: (v) => {'a': 'Pages', 'b': 'Scroll', 'c': 'A very long option'}[v]!,
            onChanged: (v) => setState(() => _choice = v),
          ),
        ]),
        section('Settings', [
          SettingsGroup(
            title: 'Group',
            footer: 'Group footnote with explanatory text.',
            children: [
              SettingsTile(icon: LucideIcons.folder, title: 'Item', subtitle: 'With subtitle', onTap: () {}),
              SwitchTile(
                icon: LucideIcons.sunMoon,
                title: 'Switch',
                value: _switch,
                onChanged: (v) => setState(() => _switch = v),
              ),
              SliderTile(
                icon: LucideIcons.timer,
                title: 'Slider',
                value: _slider,
                min: 0,
                max: 1,
                format: (v) => '${(v * 100).round()}%',
                onChanged: (v) => setState(() => _slider = v),
              ),
              SettingsTile(icon: LucideIcons.trash2, title: 'Destructive', danger: true, onTap: () {}),
            ],
          ),
        ]),
        section('Progress & loading', [
          Row(
            children: [
              ProgressRing(
                value: _slider,
                size: 72,
                stroke: 8,
                child: Text('${(_slider * 100).round()}', style: t.text.label.copyWith(color: c.onCanvas)),
              ),
              SizedBox(width: t.space.xl),
              Expanded(
                child: Column(
                  children: [
                    ProgressLine(value: _slider),
                    SizedBox(height: t.space.md),
                    const Skeleton(height: 14),
                    SizedBox(height: t.space.sm),
                    const Skeleton(height: 14, width: 160),
                  ],
                ),
              ),
            ],
          ),
        ]),
        section('Glass & cards', [
          Glass(
            padding: EdgeInsets.all(t.space.lg),
            child: Text('Glass chrome (navigation, reader bars)', style: t.text.label.copyWith(color: c.onChrome)),
          ),
          SizedBox(height: t.space.md),
          for (final level in [0, 1, 2, 3])
            Padding(
              padding: EdgeInsets.only(bottom: t.space.sm),
              child: DecoratedBox(
                decoration: t.depth.decoration(color: c.surface, radius: t.shape.cardRadius, level: level),
                child: Padding(
                  padding: EdgeInsets.all(t.space.lg),
                  child: Text(
                    'Level $level (${t.depth.separation.name})',
                    style: t.text.label.copyWith(color: c.onSurface),
                  ),
                ),
              ),
            ),
          DecoratedBox(
            decoration: t.depth.decoration(color: c.card, radius: t.shape.cardRadius, level: 2),
            child: Padding(
              padding: EdgeInsets.all(t.space.xl),
              child: Text('Feed card', style: t.text.display.copyWith(color: c.onCard)),
            ),
          ),
        ]),
        section('Empty state', [
          SizedBox(
            height: 260,
            child: EmptyState(
              icon: LucideIcons.libraryBig,
              title: 'No titles yet',
              message: 'This is what an empty state looks like.',
              action: FilledButton(onPressed: () {}, child: const Text('Action')),
            ),
          ),
        ]),
        section('Feedback', [
          Wrap(
            spacing: t.space.sm,
            children: [
              OutlinedButton(
                onPressed: () => toast(context, 'Short message', action: 'Undo'),
                child: const Text('Toast'),
              ),
              OutlinedButton(
                onPressed: () => showReadrSheet<void>(
                  context,
                  (_) => Padding(
                    padding: EdgeInsets.all(t.space.xl),
                    child: Text('A sheet', style: t.text.headline.copyWith(color: c.onSurface)),
                  ),
                  scrollable: false,
                ),
                child: const Text('Sheet'),
              ),
            ],
          ),
        ]),
      ],
    );
  }
}

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/design/theme_spec.dart';
import '../../core/design/themes/registry.dart';
import '../../core/design/tokens.dart';
import '../../core/widgets/widgets.dart';

/// Storybook: every primitive in every state, rendered under any theme.
/// This is where a new component or theme gets checked before shipping.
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
                            label: 'Zurück',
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
        section('Farbpaare', [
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
        section('Typografie', [
          Text('Hero Display', style: t.text.hero.copyWith(color: c.onCanvas)),
          Text('Display', style: t.text.display.copyWith(color: c.onCanvas)),
          Text('Headline – Überschrift', style: t.text.headline.copyWith(color: c.onCanvas)),
          Text('Title – Titelzeile', style: t.text.title.copyWith(color: c.onCanvas)),
          Text(
            'Body – Fließtext für Beschreibungen, der auch mal über mehrere Zeilen laufen darf.',
            style: t.text.body.copyWith(color: c.onCanvas),
          ),
          Text('Label · Caption muted', style: t.text.label.copyWith(color: c.onCanvas)),
          Text('Caption – Metainformation', style: t.text.caption.copyWith(color: c.onCanvasMuted)),
          Text('OVERLINE', style: t.text.overline.copyWith(color: c.onCanvasMuted)),
          Text('1.234', style: t.text.numeric.copyWith(color: c.onCanvas)),
        ]),
        section('Buttons', [
          Wrap(
            spacing: t.space.sm,
            runSpacing: t.space.sm,
            children: [
              FilledButton(onPressed: () {}, child: const Text('Primär')),
              const FilledButton(onPressed: null, child: Text('Deaktiviert')),
              OutlinedButton(onPressed: () {}, child: const Text('Sekundär')),
              TextButton(onPressed: () {}, child: const Text('Text')),
              FilledButton.icon(onPressed: () {}, icon: const Icon(LucideIcons.plus), label: const Text('Mit Icon')),
            ],
          ),
          SizedBox(height: t.space.md),
          Row(
            children: [
              IconBtn(icon: LucideIcons.bookmark, label: 'Standard', onTap: () {}),
              IconBtn(icon: LucideIcons.bookmarkCheck, label: 'Aktiv', active: true, onTap: () {}),
              const IconBtn(icon: LucideIcons.bookmark, label: 'Deaktiviert'),
              IconBtn(icon: LucideIcons.search, label: 'Mit Fläche', background: c.chip, onTap: () {}),
            ],
          ),
        ]),
        section('Reiter & Auswahl', [
          PillTabs(
            labels: const ['Weiterlesen', 'Alle', 'Sci-Fi', 'Artikel'],
            selected: _pill,
            onSelect: (i) => setState(() => _pill = i),
          ),
          SizedBox(height: t.space.md),
          ChoicePills<String>(
            options: const ['a', 'b', 'c'],
            value: _choice,
            label: (v) => {'a': 'Blättern', 'b': 'Scrollen', 'c': 'Sehr langer Eintrag'}[v]!,
            onChanged: (v) => setState(() => _choice = v),
          ),
        ]),
        section('Einstellungen', [
          SettingsGroup(
            title: 'Gruppe',
            footer: 'Fußnote einer Gruppe mit erklärendem Text.',
            children: [
              SettingsTile(icon: LucideIcons.folder, title: 'Eintrag', subtitle: 'Mit Untertitel', onTap: () {}),
              SwitchTile(
                icon: LucideIcons.sunMoon,
                title: 'Schalter',
                value: _switch,
                onChanged: (v) => setState(() => _switch = v),
              ),
              SliderTile(
                icon: LucideIcons.timer,
                title: 'Regler',
                value: _slider,
                min: 0,
                max: 1,
                format: (v) => '${(v * 100).round()} %',
                onChanged: (v) => setState(() => _slider = v),
              ),
              SettingsTile(icon: LucideIcons.trash2, title: 'Gefährlich', danger: true, onTap: () {}),
            ],
          ),
        ]),
        section('Fortschritt & Laden', [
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
        section('Glas & Karten', [
          Glass(
            padding: EdgeInsets.all(t.space.lg),
            child: Text('Glas-Chrome (Navigation, Reader-Leisten)', style: t.text.label.copyWith(color: c.onChrome)),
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
                    'Ebene $level (${t.depth.separation.name})',
                    style: t.text.label.copyWith(color: c.onSurface),
                  ),
                ),
              ),
            ),
          DecoratedBox(
            decoration: t.depth.decoration(color: c.card, radius: t.shape.cardRadius, level: 2),
            child: Padding(
              padding: EdgeInsets.all(t.space.xl),
              child: Text('Feed-Karte', style: t.text.display.copyWith(color: c.onCard)),
            ),
          ),
        ]),
        section('Leerer Zustand', [
          SizedBox(
            height: 260,
            child: EmptyState(
              icon: LucideIcons.libraryBig,
              title: 'Noch keine Titel',
              message: 'So sieht ein leerer Zustand aus.',
              action: FilledButton(onPressed: () {}, child: const Text('Aktion')),
            ),
          ),
        ]),
        section('Rückmeldung', [
          Wrap(
            spacing: t.space.sm,
            children: [
              OutlinedButton(
                onPressed: () => toast(context, 'Kurze Meldung', action: 'Rückgängig'),
                child: const Text('Toast'),
              ),
              OutlinedButton(
                onPressed: () => showReadrSheet(
                  context,
                  (_) => Padding(
                    padding: EdgeInsets.all(t.space.xl),
                    child: Text('Ein Sheet', style: t.text.headline.copyWith(color: c.onSurface)),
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

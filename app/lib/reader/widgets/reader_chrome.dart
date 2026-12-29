import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/providers.dart';
import '../../app/settings.dart';
import '../../core/design/theme_spec.dart';
import '../../core/design/tokens.dart';
import '../../core/util/format.dart';
import '../../core/widgets/widgets.dart';
import '../../data/models/models.dart';
import '../../l10n/l10n.dart';
import '../document/doc_model.dart';
import '../engine/reader_style.dart';

/// Top and bottom bars over the page.
///
/// The top bar carries the way back, what is open (title and position) and
/// the tools. On desktop it is [pinned]: always shown, with the reader
/// keeping [reserve] free above the page, and a click only toggles the
/// bottom bar. On touch devices both bars slide away together.
class ReaderChrome extends StatelessWidget {
  const ReaderChrome({
    super.key,
    required this.visible,
    required this.title,
    this.subtitle,
    required this.onBack,
    required this.actions,
    required this.bottom,
    this.pinned = false,
  });

  final bool visible;
  final String title;

  /// Position in the document, e.g. "Page 12 of 240".
  final String? subtitle;
  final VoidCallback onBack;
  final List<Widget> actions;
  final Widget bottom;
  final bool pinned;

  /// Pointer-first layouts keep the top bar: there is no tap-to-reveal
  /// convention with a mouse, and the window has room for it.
  static bool pinnedFor(BuildContext context) {
    final desktop = switch (Theme.of(context).platform) {
      TargetPlatform.windows || TargetPlatform.macOS || TargetPlatform.linux => true,
      _ => false,
    };
    return desktop && MediaQuery.sizeOf(context).width >= 600;
  }

  /// Space a pinned top bar takes from the top of the reader.
  static double reserve(BuildContext context) {
    final t = context.tokens;
    return MediaQuery.paddingOf(context).top + t.space.sm + _barHeight(t) + t.space.sm;
  }

  /// Space the bottom bar takes from the bottom of the reader while it shows,
  /// so panels that float above the page keep clear of it.
  static double reserveBottom(BuildContext context, {required bool visible}) {
    final t = context.tokens;
    final base = MediaQuery.paddingOf(context).bottom + t.space.md;
    return visible ? base + _barHeight(t) + t.space.sm : base;
  }

  static double _barHeight(ReadrTokens t) => t.space.hitTarget + 2 * t.space.xs;

  /// [actions] for [fit] slots. When they do not all fit, the first ones
  /// move into a "more" menu, except a tool that is switched on, which stays
  /// in view so it can be switched off where it shows.
  List<Widget> _fitActions(BuildContext context, int fit) {
    if (actions.length <= fit) return actions;
    var toHide = actions.length - math.max(0, fit - 1);
    final hidden = <IconBtn>{};
    for (final a in actions) {
      if (toHide == 0) break;
      if (a is IconBtn && !a.active) {
        hidden.add(a);
        toHide--;
      }
    }
    if (hidden.isEmpty) return actions;
    final t = context.tokens;
    final c = t.colors;
    final more = MenuAnchor(
      alignmentOffset: Offset(0, t.space.xs),
      menuChildren: [
        for (final a in hidden)
          MenuItemButton(leadingIcon: Icon(a.icon, size: 18), onPressed: a.onTap, child: Text(a.label)),
      ],
      builder: (context, menu, _) => IconBtn(
        icon: LucideIcons.ellipsis,
        label: context.l10n.readerMoreActions,
        color: c.onChrome,
        onTap: () => menu.isOpen ? menu.close() : menu.open(),
      ),
    );
    return [more, ...actions.where((a) => !hidden.contains(a))];
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = t.colors;
    final m = context.motion;
    final pad = MediaQuery.paddingOf(context);
    final top = pinned || visible;
    Duration d(bool shown) => shown ? m.medium : m.exitOf(m.medium);
    Curve curve(bool shown) => shown ? m.enter : m.exit;
    return Stack(
      children: [
        AnimatedPositioned(
          duration: d(top),
          curve: curve(top),
          left: t.space.md,
          right: t.space.md,
          top: top ? pad.top + t.space.sm : -120,
          child: AnimatedOpacity(
            duration: d(top),
            opacity: top ? 1 : 0,
            child: Glass(
              radius: t.shape.chipRadius,
              padding: EdgeInsets.all(t.space.xs),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: t.space.hitTarget),
                child: Row(
                  children: [
                    IconBtn(
                      icon: LucideIcons.chevronLeft,
                      label: context.l10n.commonBack,
                      color: c.onChrome,
                      onTap: onBack,
                    ),
                    SizedBox(width: t.space.xs),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, box) {
                          // The title keeps room for a few words; tools that
                          // do not fit beside it move into a menu.
                          final fit = ((box.maxWidth - 6 * t.space.lg) / t.space.hitTarget).floor();
                          return Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: t.text.label.copyWith(color: c.onChrome, fontWeight: FontWeight.w600),
                                    ),
                                    if (subtitle != null)
                                      Text(
                                        subtitle!,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: t.text.caption.copyWith(color: c.onChromeMuted),
                                      ),
                                  ],
                                ),
                              ),
                              ..._fitActions(context, fit),
                            ],
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        AnimatedPositioned(
          duration: d(visible),
          curve: curve(visible),
          left: t.space.md,
          right: t.space.md,
          bottom: visible ? pad.bottom + t.space.md : -160,
          child: AnimatedOpacity(
            duration: d(visible),
            opacity: visible ? 1 : 0,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                // Same height and shape as the top bar.
                child: Glass(
                  radius: t.shape.chipRadius,
                  padding: EdgeInsets.fromLTRB(t.space.xs, t.space.xs, t.space.lg, t.space.xs),
                  child: SizedBox(height: t.space.hitTarget, child: bottom),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Progress scrubber with the position next to it, in one row; commits on
/// release.
class ReaderScrubber extends StatefulWidget {
  const ReaderScrubber({super.key, required this.percent, required this.label, required this.onSeek, this.preview});

  final double percent;
  final String label;
  final ValueChanged<double> onSeek;

  /// Label shown while dragging (e.g. "Page 120").
  final String Function(double)? preview;

  @override
  State<ReaderScrubber> createState() => _ReaderScrubberState();
}

class _ReaderScrubberState extends State<ReaderScrubber> {
  double? _drag;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = t.colors;
    final v = _drag ?? widget.percent;
    final shown = _drag != null && widget.preview != null ? widget.preview!(_drag!) : widget.label;
    final style = t.text.caption.copyWith(
      color: c.onChromeMuted,
      // Digits keep their width, so the label does not twitch while they change.
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Row(
      children: [
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              activeTrackColor: c.onChrome,
              inactiveTrackColor: c.onChrome.withValues(alpha: 0.2),
              thumbColor: c.onChrome,
              overlayColor: c.onChrome.withValues(alpha: 0.12),
              trackHeight: 4,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
              // The overlay doubles as the slider's touch target.
              overlayShape: RoundSliderOverlayShape(overlayRadius: t.space.hitTarget / 2),
            ),
            child: Slider(
              value: v.clamp(0, 1),
              onChanged: (x) => setState(() => _drag = x),
              onChangeEnd: (x) {
                setState(() => _drag = null);
                widget.onSeek(x);
              },
            ),
          ),
        ),
        // The resting label keeps its slot while the preview shows, so the
        // slider does not change length under the finger.
        Stack(
          alignment: AlignmentDirectional.centerEnd,
          children: [
            Opacity(
              opacity: shown == widget.label ? 1 : 0,
              child: Text(widget.label, maxLines: 1, style: style),
            ),
            if (shown != widget.label) Text(shown, maxLines: 1, style: style),
          ],
        ),
      ],
    );
  }
}

/// Table of contents + bookmarks.
class TocSheet extends ConsumerStatefulWidget {
  const TocSheet({
    super.key,
    required this.bookId,
    required this.toc,
    required this.currentSection,
    required this.onToc,
    required this.onBookmark,
    this.preview,
  });

  final String bookId;
  final List<TocEntry> toc;
  final int currentSection;
  final ValueChanged<TocEntry> onToc;
  final ValueChanged<Bookmark> onBookmark;

  /// Small picture of the page a bookmark points to.
  final Widget Function(Bookmark)? preview;

  @override
  ConsumerState<TocSheet> createState() => _TocSheetState();
}

class _TocSheetState extends ConsumerState<TocSheet> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = t.colors;
    final bookmarks = ref.watch(bookmarksProvider(widget.bookId)).value ?? const [];
    final current = widget.toc.lastIndexWhere((e) => e.section <= widget.currentSection);
    final l = context.l10n;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      maxChildSize: 0.95,
      builder: (context, scroll) => Column(
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: t.space.lg),
            child: ChoicePills<int>(
              options: const [0, 1],
              value: _tab,
              label: (i) => i == 0 ? l.readerTocContents : l.readerTocBookmarks(bookmarks.length),
              onChanged: (i) => setState(() => _tab = i),
            ),
          ),
          SizedBox(height: t.space.md),
          Expanded(
            child: _tab == 0
                ? (widget.toc.isEmpty
                      ? EmptyState(
                          icon: LucideIcons.listTree,
                          title: l.readerTocEmptyTitle,
                          message: l.readerTocEmptyMessage,
                          onCanvas: false,
                        )
                      : ListView.builder(
                          controller: scroll,
                          itemCount: widget.toc.length,
                          itemBuilder: (context, i) {
                            final e = widget.toc[i];
                            final active = i == current;
                            return SettingsTile(
                              title: e.title,
                              onTap: () => widget.onToc(e),
                              trailing: active ? Icon(LucideIcons.bookOpen, size: 18, color: c.accent) : null,
                            ).withIndent(e.depth * t.space.lg);
                          },
                        ))
                : (bookmarks.isEmpty
                      ? EmptyState(
                          icon: LucideIcons.bookmark,
                          title: l.readerBookmarksEmptyTitle,
                          message: l.readerBookmarksEmptyMessage,
                          onCanvas: false,
                        )
                      : ListView.builder(
                          controller: scroll,
                          itemCount: bookmarks.length,
                          itemBuilder: (context, i) {
                            final b = bookmarks[i];
                            return Dismissible(
                              key: ValueKey(b.id),
                              direction: DismissDirection.endToStart,
                              background: Container(
                                color: c.danger,
                                alignment: Alignment.centerRight,
                                padding: EdgeInsets.only(right: t.space.xl),
                                child: Icon(LucideIcons.trash2, color: c.onDanger),
                              ),
                              onDismissed: (_) => ref.read(readingRepoProvider).removeBookmark(b.id),
                              child: SettingsTile(
                                icon: LucideIcons.bookmark,
                                leading: widget.preview == null ? null : BookmarkThumb(child: widget.preview!(b)),
                                title: bookmarkTitle(l, b),
                                subtitle: '${Fmt.percent(b.percent)} · ${Fmt.relative(b.createdAt)}',
                                onTap: () => widget.onBookmark(b),
                              ),
                            );
                          },
                        )),
          ),
        ],
      ),
    );
  }
}

/// "Chapter 3 · p. 41", "Page 12" or a percentage. New bookmarks store only
/// the chapter as label; older ones carry a German page suffix ("· S. 41")
/// or are just "Seite 12", which is dropped in favour of [Bookmark.page].
String bookmarkTitle(AppLocalizations l, Bookmark b) {
  final legacy = RegExp(r'^Seite \d+$|\s·\s+S\.\s+(\d+|\?)$');
  final label = b.label?.replaceFirst(legacy, '');
  final page = b.page;
  if (label != null && label.isNotEmpty) return page == null ? label : l.readerBookmarkAt(label, page);
  return page != null ? l.commonPage(page) : Fmt.percent(b.percent);
}

extension on Widget {
  Widget withIndent(double left) => left == 0
      ? this
      : Padding(
          padding: EdgeInsets.only(left: left),
          child: this,
        );
}

const _readerFonts = [
  ('Literata', 'Literata'),
  ('Lora', 'Lora'),
  (Fonts.inter, 'Inter'),
  (Fonts.atkinson, 'Atkinson'),
  ('theme', null),
];

/// "Aa" sheet: typography, layout mode, paper and page-turn style.
class ReaderSettingsSheet extends ConsumerWidget {
  const ReaderSettingsSheet({super.key, this.reflowable = true});

  final bool reflowable;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final c = t.colors;
    final s = ref.watch(settingsProvider);
    void set(AppSettings Function(AppSettings) f) => ref.read(settingsProvider.notifier).update(f);
    final l = context.l10n;
    return ListView(
      shrinkWrap: true,
      padding: EdgeInsets.fromLTRB(t.space.lg, 0, t.space.lg, t.space.xxl),
      children: [
        Text(l.readerPaper.toUpperCase(), style: t.text.overline.copyWith(color: c.onSurfaceMuted)),
        SizedBox(height: t.space.sm),
        Row(
          children: [
            for (final mode in PaperMode.values)
              Padding(
                padding: EdgeInsets.only(right: t.space.md),
                child: _PaperSwatch(
                  mode: mode,
                  selected: s.paper == mode,
                  onTap: () => set((x) => x.copyWith(paper: mode)),
                ),
              ),
          ],
        ),
        if (reflowable) ...[
          SizedBox(height: t.space.xl),
          Text(l.readerFont.toUpperCase(), style: t.text.overline.copyWith(color: c.onSurfaceMuted)),
          SizedBox(height: t.space.sm),
          ChoicePills<String>(
            options: [for (final f in _readerFonts) f.$1],
            value: s.readerFont,
            label: (v) => _readerFonts.firstWhere((f) => f.$1 == v).$2 ?? l.readerFontTheme,
            onChanged: (v) => set((x) => x.copyWith(readerFont: v)),
          ),
          SizedBox(height: t.space.lg),
          SettingsGroup(
            children: [
              SliderTile(
                icon: LucideIcons.aLargeSmall,
                title: l.readerFontSize,
                value: s.fontSize,
                min: 13,
                max: 32,
                divisions: 19,
                format: (v) => '${v.round()} pt',
                onChanged: (v) => set((x) => x.copyWith(fontSize: v)),
              ),
              SliderTile(
                icon: LucideIcons.rows3,
                title: l.readerLineHeight,
                value: s.lineHeight,
                min: 1.2,
                max: 2.0,
                divisions: 16,
                format: (v) => Fmt.decimal(v, 2),
                onChanged: (v) => set((x) => x.copyWith(lineHeight: v)),
              ),
              SliderTile(
                icon: LucideIcons.panelLeftDashed,
                title: l.readerMargins,
                value: s.margin,
                min: 0.5,
                max: 2,
                divisions: 6,
                format: Fmt.percent,
                onChanged: (v) => set((x) => x.copyWith(margin: v)),
              ),
              SwitchTile(
                icon: LucideIcons.textAlignJustify,
                title: l.readerJustify,
                value: s.justify,
                onChanged: (v) => set((x) => x.copyWith(justify: v)),
              ),
            ],
          ),
          Text(l.settingsReaderMode.toUpperCase(), style: t.text.overline.copyWith(color: c.onSurfaceMuted)),
          SizedBox(height: t.space.sm),
          ChoicePills<ReaderMode>(
            options: ReaderMode.values,
            value: s.readerMode,
            label: (m) => m == ReaderMode.paged ? l.settingsReaderModePaged : l.settingsReaderModeScroll,
            onChanged: (m) => set((x) => x.copyWith(readerMode: m)),
          ),
          if (s.readerMode == ReaderMode.paged) ...[
            SizedBox(height: t.space.lg),
            Text(l.readerPageTurn.toUpperCase(), style: t.text.overline.copyWith(color: c.onSurfaceMuted)),
            SizedBox(height: t.space.sm),
            ChoicePills<PageTurn>(
              options: PageTurn.values,
              value: s.pageTurn,
              label: (p) => switch (p) {
                PageTurn.slide => l.readerPageTurnSlide,
                PageTurn.depth => l.readerPageTurnDepth,
                PageTurn.fade => l.readerPageTurnFade,
              },
              onChanged: (p) => set((x) => x.copyWith(pageTurn: p)),
            ),
          ],
        ],
      ],
    );
  }
}

class _PaperSwatch extends StatelessWidget {
  const _PaperSwatch({required this.mode, required this.selected, required this.onTap});

  final PaperMode mode;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final (paper, ink, _) = ReaderPalettes.of(mode, t.colors);
    final m = context.motion;
    return Pressable(
      onTap: onTap,
      radius: BorderRadius.circular(40),
      pressedScale: 1.08,
      semanticLabel: switch (mode) {
        PaperMode.theme => context.l10n.readerPaperTheme,
        PaperMode.white => context.l10n.readerPaperWhite,
        PaperMode.sepia => context.l10n.readerPaperSepia,
        PaperMode.gray => context.l10n.readerPaperGray,
        PaperMode.night => context.l10n.readerPaperNight,
      },
      child: AnimatedContainer(
        duration: m.medium,
        curve: m.emphasized,
        width: t.space.hitTarget + 4,
        height: t.space.hitTarget + 4,
        decoration: BoxDecoration(
          color: paper,
          shape: BoxShape.circle,
          border: Border.all(color: selected ? t.colors.accent : t.colors.outline, width: selected ? 3 : 1),
        ),
        alignment: Alignment.center,
        child: Text('Aa', style: t.text.label.copyWith(color: ink)),
      ),
    );
  }
}

/// Find in the open book: the query, where the shown match is among all of
/// them, and steps between matches. Enter goes to the next match,
/// Shift+Enter to the previous one, Escape closes; the field keeps focus.
class ReaderSearchBar extends StatelessWidget {
  const ReaderSearchBar({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.onChanged,
    required this.onNext,
    required this.onPrevious,
    required this.onClose,
    this.current,
    this.total = 0,
    this.searching = false,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;
  final VoidCallback onNext;
  final VoidCallback onPrevious;
  final VoidCallback onClose;

  /// Index of the shown match, if one is shown.
  final int? current;
  final int total;

  /// Still going through the book; [total] can grow.
  final bool searching;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = t.colors;
    final l = context.l10n;
    final query = controller.text.trim();
    final status = total > 0
        ? l.readerSearchCount((current ?? -1) + 1, total)
        : (query.isNotEmpty && !searching ? l.readerSearchNone : null);
    return Glass(
      radius: t.shape.chipRadius,
      padding: EdgeInsets.all(t.space.xs),
      child: Row(
        children: [
          SizedBox(width: t.space.sm),
          Icon(LucideIcons.search, size: 20, color: c.onChromeMuted),
          SizedBox(width: t.space.sm),
          Expanded(
            // The reader turns pages with Space and the arrow keys; here
            // they belong to the text field again.
            child: DefaultTextEditingShortcuts(
              child: Focus(
                canRequestFocus: false,
                skipTraversal: true,
                onKeyEvent: (node, e) {
                  if (e is KeyUpEvent) return KeyEventResult.ignored;
                  final key = e.logicalKey;
                  if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter) {
                    HardwareKeyboard.instance.isShiftPressed ? onPrevious() : onNext();
                    return KeyEventResult.handled;
                  }
                  if (key == LogicalKeyboardKey.escape) {
                    onClose();
                    return KeyEventResult.handled;
                  }
                  return KeyEventResult.ignored;
                },
                child: TextField(
                  controller: controller,
                  focusNode: focusNode,
                  autofocus: true,
                  onChanged: onChanged,
                  // Keeps the keyboard open on phones, where this is the
                  // search key.
                  onEditingComplete: onNext,
                  textInputAction: TextInputAction.search,
                  cursorColor: c.accent,
                  style: t.text.label.copyWith(color: c.onChrome),
                  // The glass bar is the field; the theme's filled, outlined
                  // look (and its focus outline) would draw a box inside it.
                  decoration: InputDecoration(
                    isCollapsed: true,
                    filled: false,
                    border: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    hintText: l.readerSearch,
                    hintStyle: t.text.label.copyWith(color: c.onChromeMuted),
                  ),
                ),
              ),
            ),
          ),
          if (searching)
            Padding(
              padding: EdgeInsets.symmetric(horizontal: t.space.xs),
              child: SizedBox.square(
                dimension: 14,
                child: CircularProgressIndicator(strokeWidth: 2, color: c.onChromeMuted),
              ),
            ),
          if (status != null)
            Padding(
              padding: EdgeInsets.symmetric(horizontal: t.space.xs),
              child: Text(status, style: t.text.caption.copyWith(color: c.onChromeMuted)),
            ),
          IconBtn(
            icon: LucideIcons.chevronUp,
            label: l.readerSearchPrevious,
            color: c.onChrome,
            onTap: total > 0 ? onPrevious : null,
          ),
          IconBtn(
            icon: LucideIcons.chevronDown,
            label: l.readerSearchNext,
            color: c.onChrome,
            onTap: total > 0 ? onNext : null,
          ),
          IconBtn(icon: LucideIcons.x, label: l.readerSearchClose, color: c.onChrome, onTap: onClose),
        ],
      ),
    );
  }
}

/// Frame for a bookmark's page preview: page-shaped, with a hairline edge
/// so white pages stand off a white sheet.
class BookmarkThumb extends StatelessWidget {
  const BookmarkThumb({super.key, required this.child});

  final Widget child;

  static const width = 48.0;
  static const height = 64.0;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final radius = BorderRadius.circular(t.space.xxs);
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: radius,
        border: Border.all(color: t.colors.divider),
      ),
      child: ClipRRect(borderRadius: radius, child: child),
    );
  }
}

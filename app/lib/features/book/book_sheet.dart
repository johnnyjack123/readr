import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/providers.dart';
import '../../core/design/tokens.dart';
import '../../core/util/format.dart';
import '../../core/widgets/widgets.dart';
import '../../import/online_covers.dart';
import '../../l10n/l10n.dart';
import '../common/cover.dart';

Future<void> showBookSheet(BuildContext context, String bookId) =>
    showReadrSheet(context, (_) => BookSheet(bookId: bookId));

/// Details, collections and actions for one book.
class BookSheet extends ConsumerWidget {
  const BookSheet({super.key, required this.bookId});

  final String bookId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final c = t.colors;
    final item = ref.watch(libraryItemProvider(bookId));
    if (item == null) return const SizedBox(height: 200);
    final book = item.book;
    final collections = ref.watch(collectionsProvider).value ?? const [];
    final repo = ref.read(libraryRepoProvider);
    final ahead = item.aheadElsewhere;
    final l = context.l10n;

    Widget stat(String value, String label) => Expanded(
      child: Column(
        children: [
          Text(value, style: t.text.title.copyWith(color: c.onSurface), maxLines: 1),
          SizedBox(height: t.space.xxs),
          Text(label, style: t.text.caption.copyWith(color: c.onSurfaceMuted), maxLines: 1),
        ],
      ),
    );

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.72,
      maxChildSize: 0.95,
      minChildSize: 0.4,
      builder: (context, scroll) => ListView(
        controller: scroll,
        padding: EdgeInsets.fromLTRB(t.space.xl, 0, t.space.xl, t.space.xxl),
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Cover(book: book, width: 112, height: 164),
              SizedBox(width: t.space.lg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(book.format.label.toUpperCase(), style: t.text.overline.copyWith(color: c.onSurfaceMuted)),
                    SizedBox(height: t.space.xs),
                    Text(
                      book.title,
                      style: t.text.headline.copyWith(color: c.onSurface),
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (book.author != null) ...[
                      SizedBox(height: t.space.xs),
                      Text(book.author!, style: t.text.body.copyWith(color: c.onSurfaceMuted)),
                    ],
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: t.space.xl),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    unawaited(context.push('/read/${book.id}'));
                  },
                  icon: const Icon(LucideIcons.bookOpen),
                  label: Text(item.isStarted ? l.bookContinue : l.bookRead),
                ),
              ),
              SizedBox(width: t.space.sm),
              IconBtn(
                icon: book.favorite ? LucideIcons.bookmarkCheck : LucideIcons.bookmark,
                label: book.favorite ? l.bookUnsave : l.bookSave,
                color: c.onSurface,
                background: c.sunken,
                active: book.favorite,
                onTap: () => repo.toggleFavorite(book),
              ),
            ],
          ),
          if (ahead != null) ...[
            SizedBox(height: t.space.md),
            Text(
              l.bookAheadElsewhere(ahead.deviceName, Fmt.percent(ahead.percent), Fmt.relative(ahead.updatedAt)),
              style: t.text.caption.copyWith(color: c.onSurfaceMuted),
            ),
          ],
          SizedBox(height: t.space.xl),
          Row(
            children: [
              stat(Fmt.percent(item.percent), l.bookStatProgress),
              stat(
                book.pageCount == null ? '–' : Fmt.number(book.pageCount!),
                book.format.isFixedLayout ? l.bookStatPages : l.bookStatPagesApprox,
              ),
              stat(item.readingSeconds > 0 ? Fmt.duration(item.readingSeconds) : '–', l.bookStatReadingTime),
            ],
          ),
          SizedBox(height: t.space.lg),
          ProgressLine(value: item.percent),
          if (book.description != null) ...[
            SizedBox(height: t.space.xl),
            Text(
              book.description!,
              style: t.text.body.copyWith(color: c.onSurface),
              maxLines: 8,
              overflow: TextOverflow.ellipsis,
            ),
          ],
          SizedBox(height: t.space.xl),
          Text(l.collectionsTitle.toUpperCase(), style: t.text.overline.copyWith(color: c.onSurfaceMuted)),
          SizedBox(height: t.space.sm),
          Wrap(
            spacing: t.space.sm,
            runSpacing: t.space.sm,
            children: [
              for (final col in collections)
                _Chip(
                  label: col.label,
                  selected: book.collectionIds.contains(col.id),
                  onTap: () => repo.setInCollection(book.id, col.id, !book.collectionIds.contains(col.id)),
                ),
              _Chip(
                label: l.collectionsNew,
                icon: LucideIcons.plus,
                selected: false,
                onTap: () async {
                  final name = await promptText(context, title: l.collectionsNew, hint: l.collectionsNewHint);
                  if (name == null || name.trim().isEmpty) return;
                  final id = repo.createCollection(name);
                  repo.setInCollection(book.id, id, true);
                },
              ),
            ],
          ),
          SizedBox(height: t.space.xl),
          SettingsGroup(
            children: [
              SettingsTile(
                icon: item.isFinished ? LucideIcons.rotateCcw : LucideIcons.circleCheck,
                title: item.isFinished ? l.bookMarkUnread : l.bookMarkFinished,
                onTap: () => ref.read(libraryRepoProvider).setFinished(book.id, !item.isFinished),
              ),
              if (CoverFiller.eligible(book))
                SettingsTile(
                  icon: LucideIcons.imageDown,
                  title: l.bookFindCover,
                  subtitle: l.bookFindCoverHint,
                  onTap: () async {
                    final found = await ref.read(coverFillerProvider).find(book);
                    if (context.mounted) toast(context, found ? l.bookCoverFound : l.bookCoverNotFound);
                  },
                ),
              SettingsTile(
                icon: LucideIcons.info,
                title: l.bookFile,
                subtitle:
                    '${book.fileName} · ${Fmt.bytes(book.fileSize)}'
                    '${book.publisher != null ? ' · ${book.publisher}' : ''}',
              ),
              SettingsTile(
                icon: LucideIcons.trash2,
                title: l.bookRemove,
                danger: true,
                onTap: () async {
                  final ok = await confirm(
                    context,
                    title: l.bookRemoveTitle,
                    message: l.bookRemoveMessage(book.title),
                    action: l.bookRemoveAction,
                  );
                  if (ok && context.mounted) {
                    repo.delete(book.id);
                    Navigator.pop(context);
                  }
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.selected, required this.onTap, this.icon});

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = t.colors;
    final m = context.motion;
    return Pressable(
      onTap: onTap,
      radius: t.shape.chipRadius,
      semanticLabel: label,
      child: AnimatedContainer(
        duration: m.medium,
        curve: m.standard,
        constraints: BoxConstraints(minHeight: t.space.hitTarget - 4),
        padding: EdgeInsets.symmetric(horizontal: t.space.lg, vertical: t.space.sm),
        decoration: BoxDecoration(color: selected ? c.accent : c.sunken, borderRadius: t.shape.chipRadius),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null || selected) ...[
              Icon(selected ? LucideIcons.check : icon, size: 16, color: selected ? c.onAccent : c.onSurface),
              SizedBox(width: t.space.xs),
            ],
            Text(label, style: t.text.label.copyWith(color: selected ? c.onAccent : c.onSurface)),
          ],
        ),
      ),
    );
  }
}

/// Themed single-line text prompt.
Future<String?> promptText(BuildContext context, {required String title, String? hint, String? initial}) {
  final controller = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        decoration: InputDecoration(hintText: hint),
        onSubmitted: (v) => Navigator.pop(context, v),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(context.l10n.commonCancel)),
        FilledButton(onPressed: () => Navigator.pop(context, controller.text), child: Text(context.l10n.commonOk)),
      ],
    ),
  );
}

/// Themed confirmation dialog. [danger] paints the action as destructive (delete, sign
/// out); without it the action has the theme's accent.
Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
  bool danger = true,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: Text(context.l10n.commonCancel)),
        FilledButton(
          style: danger
              ? FilledButton.styleFrom(
                  backgroundColor: context.tokens.colors.danger,
                  foregroundColor: context.tokens.colors.onDanger,
                )
              : null,
          onPressed: () => Navigator.pop(context, true),
          child: Text(action),
        ),
      ],
    ),
  );
  return ok ?? false;
}

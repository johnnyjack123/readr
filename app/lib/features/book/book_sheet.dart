import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/providers.dart';
import '../../core/design/tokens.dart';
import '../../core/util/format.dart';
import '../../core/widgets/widgets.dart';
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
                    context.push('/read/${book.id}');
                  },
                  icon: const Icon(LucideIcons.bookOpen),
                  label: Text(item.isStarted ? 'Weiterlesen' : 'Lesen'),
                ),
              ),
              SizedBox(width: t.space.sm),
              IconBtn(
                icon: book.favorite ? LucideIcons.bookmarkCheck : LucideIcons.bookmark,
                label: book.favorite ? 'Nicht mehr merken' : 'Merken',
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
              'Auf „${ahead.deviceName}“ bist du bei ${Fmt.percent(ahead.percent)} '
              '(${Fmt.relative(ahead.updatedAt)}).',
              style: t.text.caption.copyWith(color: c.onSurfaceMuted),
            ),
          ],
          SizedBox(height: t.space.xl),
          Row(
            children: [
              stat(Fmt.percent(item.percent), 'Fortschritt'),
              stat(
                book.pageCount == null ? '–' : '${book.pageCount}',
                book.format.isFixedLayout ? 'Seiten' : 'Seiten (ca.)',
              ),
              stat(item.readingSeconds > 0 ? Fmt.duration(item.readingSeconds) : '–', 'Lesezeit'),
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
          Text('SAMMLUNGEN', style: t.text.overline.copyWith(color: c.onSurfaceMuted)),
          SizedBox(height: t.space.sm),
          Wrap(
            spacing: t.space.sm,
            runSpacing: t.space.sm,
            children: [
              for (final col in collections)
                _Chip(
                  label: col.emoji == null ? col.name : '${col.emoji} ${col.name}',
                  selected: book.collectionIds.contains(col.id),
                  onTap: () => repo.setInCollection(book.id, col.id, !book.collectionIds.contains(col.id)),
                ),
              _Chip(
                label: 'Neue Sammlung',
                icon: LucideIcons.plus,
                selected: false,
                onTap: () async {
                  final name = await promptText(context, title: 'Neue Sammlung', hint: 'z. B. Fantasy');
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
                title: item.isFinished ? 'Als ungelesen markieren' : 'Als gelesen markieren',
                onTap: () => ref.read(libraryRepoProvider).setFinished(book.id, !item.isFinished),
              ),
              SettingsTile(
                icon: LucideIcons.info,
                title: 'Datei',
                subtitle:
                    '${book.fileName} · ${Fmt.bytes(book.fileSize)}'
                    '${book.publisher != null ? ' · ${book.publisher}' : ''}',
              ),
              SettingsTile(
                icon: LucideIcons.trash2,
                title: 'Aus Bibliothek entfernen',
                danger: true,
                onTap: () async {
                  final ok = await confirm(
                    context,
                    title: 'Entfernen?',
                    message: '„${book.title}“ wird auf allen Geräten aus der Bibliothek entfernt.',
                    action: 'Entfernen',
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
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Abbrechen')),
        FilledButton(onPressed: () => Navigator.pop(context, controller.text), child: const Text('OK')),
      ],
    ),
  );
}

/// Themed confirmation dialog.
Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Abbrechen')),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: context.tokens.colors.danger,
            foregroundColor: context.tokens.colors.onDanger,
          ),
          onPressed: () => Navigator.pop(context, true),
          child: Text(action),
        ),
      ],
    ),
  );
  return ok ?? false;
}

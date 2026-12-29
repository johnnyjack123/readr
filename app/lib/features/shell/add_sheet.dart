import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/sync.dart';
import '../../core/design/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../data/sync/api.dart';
import '../../l10n/l10n.dart';
import '../book/book_sheet.dart';
import '../common/status_text.dart';
import '../profile/profile_screen.dart';
import 'app_shell.dart';

enum _AddChoice { files, link }

/// What the Add button offers: files from this device, or a web page by its
/// address (the server fetches it, so no browser extension is needed).
Future<void> showAddSheet(BuildContext context, WidgetRef ref) async {
  final choice = await showReadrSheet<_AddChoice>(context, (_) => const _AddSheet());
  if (!context.mounted) return;
  switch (choice) {
    case _AddChoice.files:
      await runImport(context, ref);
    case _AddChoice.link:
      await addLink(context, ref);
    case null:
      break;
  }
}

/// Asks for a web page address and saves it as an article.
Future<void> addLink(BuildContext context, WidgetRef ref) async {
  final l = context.l10n;
  final text = await promptText(context, title: l.addLinkTitle, hint: 'https://…');
  if (text == null || text.trim().isEmpty || !context.mounted) return;
  final url = extractUrl(text) ?? text.trim();
  await saveLink(context, ref, url);
}

/// Saves [url] as an article on the server and reports the outcome. Signed
/// out, it offers to sign in instead: the server is what fetches the page.
Future<void> saveLink(BuildContext context, WidgetRef ref, String url) async {
  final l = context.l10n;
  if (!ref.read(syncProvider).signedIn) {
    toast(
      context,
      l.addLinkNeedsServer,
      action: l.profileConnect,
      onAction: () => showReadrSheet<void>(context, (_) => const SignInSheet()),
    );
    return;
  }
  toast(context, l.addLinkSaving);
  try {
    final r = await ref.read(syncProvider.notifier).saveArticle(url);
    if (!context.mounted) return;
    toast(context, r?['duplicate'] == true ? l.articleDuplicate : l.articleSaved);
  } on ApiException catch (e) {
    if (context.mounted) toast(context, articleErrorText(l, e));
  }
}

/// The first web address in [text]: shared text is often "Title – https://…".
String? extractUrl(String? text) {
  if (text == null) return null;
  final m = RegExp(r'https?://[^\s<>"]+', caseSensitive: false).firstMatch(text);
  if (m == null) return null;
  // Sentence punctuation right after a link is not part of it.
  return m.group(0)!.replaceFirst(RegExp(r'[.,;:!?)\]]+$'), '');
}

class _AddSheet extends StatelessWidget {
  const _AddSheet();

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = t.colors;
    final l = context.l10n;
    return Padding(
      padding: EdgeInsets.fromLTRB(t.space.xl, 0, t.space.xl, t.space.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l.commonAdd, style: t.text.headline.copyWith(color: c.onSurface)),
          SizedBox(height: t.space.lg),
          SettingsGroup(
            children: [
              SettingsTile(
                icon: LucideIcons.fileUp,
                title: l.addFiles,
                subtitle: l.addFilesHint,
                trailing: Icon(LucideIcons.chevronRight, color: c.onSurfaceMuted),
                onTap: () => Navigator.pop(context, _AddChoice.files),
              ),
              SettingsTile(
                icon: LucideIcons.link,
                title: l.addLink,
                subtitle: l.addLinkHint,
                trailing: Icon(LucideIcons.chevronRight, color: c.onSurfaceMuted),
                onTap: () => Navigator.pop(context, _AddChoice.link),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/providers.dart';
import '../../app/sync.dart';
import '../../core/design/tokens.dart';
import '../../core/util/format.dart';
import '../../core/widgets/widgets.dart';
import '../../data/sync/api.dart';
import '../book/book_sheet.dart';
import 'account_sheets.dart';
import '../shell/app_shell.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final c = t.colors;
    final sync = ref.watch(syncProvider);
    final services = ref.watch(servicesProvider);
    final items = ref.watch(libraryProvider).value ?? const [];
    final settings = ref.watch(settingsProvider);
    ref.watch(localHashesProvider);
    final local = items.where((i) => i.isLocal).length;

    final (IconData icon, String status) = switch (sync.phase) {
      SyncPhase.signedOut => (
        sync.message == null ? LucideIcons.cloudOff : LucideIcons.triangleAlert,
        sync.message ?? 'Nur auf diesem Gerät',
      ),
      SyncPhase.syncing => (LucideIcons.refreshCw, sync.transfer ?? 'Synchronisiere …'),
      SyncPhase.offline => (LucideIcons.wifiOff, 'Offline – Änderungen werden später übertragen'),
      SyncPhase.error => (LucideIcons.triangleAlert, sync.message ?? 'Fehler beim Synchronisieren'),
      SyncPhase.idle => (
        LucideIcons.cloudCheck,
        sync.lastSync == null ? 'Bereit' : 'Synchronisiert ${Fmt.relative(sync.lastSync!)}',
      ),
    };

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: EdgeInsets.fromLTRB(t.space.gutter, t.space.lg, t.space.gutter, navReserve(context)),
        children: [
          Row(
            children: [
              Expanded(
                child: Text('Profil', style: t.text.display.copyWith(color: c.onCanvas)),
              ),
              IconBtn(icon: LucideIcons.settings, label: 'Einstellungen', onTap: () => context.push('/settings')),
            ],
          ),
          SizedBox(height: t.space.xl),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SettingsGroup(
                    title: 'Synchronisation',
                    footer: sync.signedIn
                        ? 'Alles funktioniert auch offline. Änderungen werden übertragen, sobald der Server erreichbar ist.'
                        : 'Verbinde dich mit deinem readr-Server, um Bücher, Fortschritt und Markierungen auf allen Geräten zu haben.',
                    children: [
                      SettingsTile(
                        icon: icon,
                        title: sync.signedIn ? sync.account!.username : 'Nicht verbunden',
                        subtitle: sync.signedIn ? '${sync.account!.server}\n$status' : status,
                        trailing: sync.signedIn
                            ? IconBtn(
                                icon: LucideIcons.refreshCw,
                                label: 'Jetzt synchronisieren',
                                color: c.onSurfaceMuted,
                                onTap: sync.phase == SyncPhase.syncing
                                    ? null
                                    : () => ref.read(syncProvider.notifier).syncNow(),
                              )
                            : null,
                      ),
                      if (!sync.signedIn)
                        SettingsTile(
                          icon: LucideIcons.logIn,
                          title: 'Mit Server verbinden',
                          trailing: Icon(LucideIcons.chevronRight, color: c.onSurfaceMuted),
                          onTap: () => showReadrSheet(context, (_) => const SignInSheet()),
                        )
                      else ...[
                        SettingsTile(
                          icon: LucideIcons.monitorSmartphone,
                          title: 'Geräte',
                          subtitle: 'Angemeldete Geräte verwalten',
                          trailing: Icon(LucideIcons.chevronRight, color: c.onSurfaceMuted),
                          onTap: () => showReadrSheet(context, (_) => const DevicesSheet()),
                        ),
                        SettingsTile(
                          icon: LucideIcons.link,
                          title: 'Webseite speichern',
                          subtitle: 'Artikel per Link hinzufügen',
                          onTap: () => saveArticleDialog(context, ref),
                        ),
                        SettingsTile(
                          icon: LucideIcons.keyRound,
                          title: 'Passwort ändern',
                          trailing: Icon(LucideIcons.chevronRight, color: c.onSurfaceMuted),
                          onTap: () => showReadrSheet(context, (_) => const ChangePasswordSheet()),
                        ),
                        if (sync.account!.isAdmin)
                          SettingsTile(
                            icon: LucideIcons.usersRound,
                            title: 'Benutzer verwalten',
                            subtitle: 'Konten auf diesem Server',
                            trailing: Icon(LucideIcons.chevronRight, color: c.onSurfaceMuted),
                            onTap: () => showReadrSheet(context, (_) => const AdminUsersSheet()),
                          ),
                        SettingsTile(
                          icon: LucideIcons.logOut,
                          title: 'Abmelden',
                          danger: true,
                          onTap: () async {
                            final ok = await confirm(
                              context,
                              title: 'Abmelden?',
                              message:
                                  'Deine Bibliothek bleibt auf diesem Gerät. Änderungen werden nicht mehr übertragen.',
                              action: 'Abmelden',
                            );
                            if (ok) await ref.read(syncProvider.notifier).signOut();
                          },
                        ),
                      ],
                    ],
                  ),
                  SizedBox(height: t.space.xl),
                  SettingsGroup(
                    title: 'Speicher',
                    children: [
                      SettingsTile(
                        icon: LucideIcons.hardDrive,
                        title: Fmt.bytes(services.blobs.indexedBytes),
                        subtitle: '$local von ${items.length} Titeln auf diesem Gerät',
                      ),
                      if (sync.signedIn && !kIsWeb)
                        SwitchTile(
                          icon: LucideIcons.download,
                          title: 'Alle Titel offline verfügbar',
                          subtitle: 'Sonst nur gemerkte und geöffnete Titel',
                          value: settings.downloadAll,
                          onChanged: (v) =>
                              ref.read(settingsProvider.notifier).update((s) => s.copyWith(downloadAll: v)),
                        ),
                    ],
                  ),
                  SizedBox(height: t.space.xl),
                  SettingsGroup(
                    title: 'Dieses Gerät',
                    children: [
                      SettingsTile(
                        icon: LucideIcons.smartphone,
                        title: services.deviceName,
                        subtitle: 'Geräte-ID ${services.device}',
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> saveArticleDialog(BuildContext context, WidgetRef ref) async {
  final url = await promptText(context, title: 'Webseite speichern', hint: 'https://…');
  if (url == null || url.trim().isEmpty || !context.mounted) return;
  try {
    final r = await ref.read(syncProvider.notifier).saveArticle(url.trim());
    if (!context.mounted) return;
    toast(context, r?['duplicate'] == true ? 'Diesen Artikel hast du schon gespeichert.' : 'Artikel gespeichert');
  } on ApiException catch (e) {
    if (!context.mounted) return;
    toast(context, switch (e.code) {
      'blocked_address' =>
        'Diese Adresse liegt in einem internen Netz und ist auf dem Server gesperrt. Speichere die Seite über die Browser-Erweiterung.',
      'invalid_url' => 'Das ist keine gültige Webadresse.',
      'fetch_failed' => 'Die Seite konnte nicht geladen werden.',
      'extraction_failed' || 'unsupported_content' => 'Auf dieser Seite wurde kein lesbarer Artikel gefunden.',
      _ => e.message,
    });
  }
}

class SignInSheet extends ConsumerStatefulWidget {
  const SignInSheet({super.key});

  @override
  ConsumerState<SignInSheet> createState() => _SignInSheetState();
}

class _SignInSheetState extends ConsumerState<SignInSheet> {
  final _server = TextEditingController();
  final _user = TextEditingController();
  final _pass = TextEditingController();

  @override
  void initState() {
    super.initState();
    final last = ref.read(syncProvider.notifier).lastLogin;
    if (last != null) {
      _server.text = last.server;
      _user.text = last.username;
    } else if (kIsWeb && Uri.base.hasAuthority) {
      // The server image also hosts the web app, so its own origin is the
      // most likely server address.
      _server.text = Uri.base.origin;
    }
  }

  bool _register = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _server.dispose();
    _user.dispose();
    _pass.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(syncProvider.notifier).signIn(_server.text, _user.text.trim(), _pass.text, register: _register);
      if (mounted) Navigator.pop(context);
    } on ApiException catch (e) {
      setState(
        () => _error = switch (e.code) {
          'invalid_credentials' => 'Benutzername oder Passwort stimmt nicht.',
          'registration_closed' => 'Auf diesem Server sind keine neuen Konten erlaubt.',
          'username_taken' => 'Dieser Benutzername ist vergeben.',
          'rate_limited' => 'Zu viele Versuche. Bitte warte eine Minute.',
          'offline' || 'timeout' => 'Server nicht erreichbar. Stimmt die Adresse?',
          _ => e.message,
        },
      );
    } on FormatException {
      setState(() => _error = 'Die Serveradresse ist ungültig.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = t.colors;
    return Padding(
      padding: EdgeInsets.fromLTRB(t.space.xl, 0, t.space.xl, t.space.xl + MediaQuery.viewInsetsOf(context).bottom),
      child: AutofillGroup(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(_register ? 'Konto anlegen' : 'Anmelden', style: t.text.headline.copyWith(color: c.onSurface)),
            SizedBox(height: t.space.lg),
            TextField(
              controller: _server,
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: const InputDecoration(labelText: 'Server', hintText: 'z. B. 192.168.1.10:8787'),
            ),
            SizedBox(height: t.space.md),
            TextField(
              controller: _user,
              autocorrect: false,
              autofillHints: const [AutofillHints.username],
              decoration: const InputDecoration(labelText: 'Benutzername'),
            ),
            SizedBox(height: t.space.md),
            TextField(
              controller: _pass,
              obscureText: true,
              autofillHints: [_register ? AutofillHints.newPassword : AutofillHints.password],
              decoration: InputDecoration(labelText: 'Passwort', helperText: _register ? 'Mindestens 8 Zeichen' : null),
              onSubmitted: (_) => _submit(),
            ),
            AnimatedSize(
              duration: context.motion.medium,
              curve: context.motion.standard,
              child: _error == null
                  ? const SizedBox(width: double.infinity)
                  : Padding(
                      padding: EdgeInsets.only(top: t.space.md),
                      child: Row(
                        children: [
                          Icon(LucideIcons.circleAlert, size: 18, color: c.danger),
                          SizedBox(width: t.space.sm),
                          Expanded(
                            child: Text(_error!, style: t.text.caption.copyWith(color: c.danger)),
                          ),
                        ],
                      ),
                    ),
            ),
            SizedBox(height: t.space.xl),
            FilledButton(
              onPressed: _busy ? null : _submit,
              child: _busy
                  ? SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2.5, color: c.onAccent),
                    )
                  : Text(_register ? 'Konto anlegen' : 'Anmelden'),
            ),
            SizedBox(height: t.space.sm),
            TextButton(
              onPressed: _busy ? null : () => setState(() => _register = !_register),
              child: Text(_register ? 'Ich habe schon ein Konto' : 'Neues Konto anlegen'),
            ),
          ],
        ),
      ),
    );
  }
}

class DevicesSheet extends ConsumerStatefulWidget {
  const DevicesSheet({super.key});

  @override
  ConsumerState<DevicesSheet> createState() => _DevicesSheetState();
}

class _DevicesSheetState extends ConsumerState<DevicesSheet> {
  late Future<List<Map<String, Object?>>> _sessions = ref.read(syncProvider.notifier).sessions();

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = t.colors;
    return Padding(
      padding: EdgeInsets.fromLTRB(t.space.lg, 0, t.space.lg, t.space.xl),
      child: FutureBuilder(
        future: _sessions,
        builder: (context, snap) {
          final list = snap.data;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Geräte', style: t.text.headline.copyWith(color: c.onSurface)),
              SizedBox(height: t.space.lg),
              if (snap.hasError)
                Text('Geräteliste nicht verfügbar (offline?).', style: t.text.body.copyWith(color: c.onSurfaceMuted))
              else if (list == null)
                const Skeleton(height: 120)
              else
                SettingsGroup(
                  children: [
                    for (final s in list)
                      SettingsTile(
                        icon: LucideIcons.monitorSmartphone,
                        title: '${s['deviceName'] ?? 'Gerät'}${s['current'] == true ? ' (dieses Gerät)' : ''}',
                        subtitle: s['lastSeenAt'] is num
                            ? 'Zuletzt aktiv ${Fmt.relative((s['lastSeenAt']! as num).toInt())}'
                            : null,
                        trailing: s['current'] == true
                            ? null
                            : IconBtn(
                                icon: LucideIcons.x,
                                label: 'Gerät abmelden',
                                color: c.danger,
                                onTap: () async {
                                  await ref.read(syncProvider.notifier).revoke(s['id']! as String);
                                  setState(() => _sessions = ref.read(syncProvider.notifier).sessions());
                                },
                              ),
                      ),
                  ],
                ),
            ],
          );
        },
      ),
    );
  }
}

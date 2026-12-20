import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/sync.dart';
import '../../core/design/tokens.dart';
import '../../core/util/format.dart';
import '../../core/widgets/widgets.dart';
import '../../data/sync/api.dart';
import '../book/book_sheet.dart';

/// German text for account-related API errors.
String accountError(ApiException e) => switch (e.code) {
  'invalid_credentials' => 'Das aktuelle Passwort stimmt nicht.',
  'invalid_request' => 'Benutzername: 3–32 Zeichen (Buchstaben, Ziffern, . _ -). Passwort: mindestens 8 Zeichen.',
  'username_taken' => 'Dieser Benutzername ist vergeben.',
  'last_admin' => 'Es muss mindestens ein Administrator übrig bleiben.',
  'cannot_delete_self' => 'Du kannst dein eigenes Konto hier nicht löschen.',
  'forbidden' => 'Dafür brauchst du Administratorrechte.',
  'not_found' => 'Diesen Benutzer gibt es nicht mehr.',
  'rate_limited' => 'Zu viele Versuche. Bitte warte eine Minute.',
  'offline' || 'timeout' => 'Server nicht erreichbar.',
  _ => e.message,
};

/// Inline error line used by the forms below.
class _ErrorLine extends StatelessWidget {
  const _ErrorLine(this.text);

  final String? text;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = t.colors;
    return AnimatedSize(
      duration: context.motion.medium,
      curve: context.motion.standard,
      child: text == null
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: EdgeInsets.only(top: t.space.md),
              child: Row(
                children: [
                  Icon(LucideIcons.circleAlert, size: 18, color: c.danger),
                  SizedBox(width: t.space.sm),
                  Expanded(
                    child: Text(text!, style: t.text.caption.copyWith(color: c.danger)),
                  ),
                ],
              ),
            ),
    );
  }
}

class _SubmitButton extends StatelessWidget {
  const _SubmitButton({required this.label, required this.busy, required this.onPressed});

  final String label;
  final bool busy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final c = context.tokens.colors;
    return FilledButton(
      onPressed: busy ? null : onPressed,
      child: busy
          ? SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.5, color: c.onAccent))
          : Text(label),
    );
  }
}

// ------------------------------------------------------------ own password

class ChangePasswordSheet extends ConsumerStatefulWidget {
  const ChangePasswordSheet({super.key});

  @override
  ConsumerState<ChangePasswordSheet> createState() => _ChangePasswordSheetState();
}

class _ChangePasswordSheetState extends ConsumerState<ChangePasswordSheet> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _repeat = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _repeat.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_next.text.length < 8) {
      setState(() => _error = 'Das neue Passwort braucht mindestens 8 Zeichen.');
      return;
    }
    if (_next.text != _repeat.text) {
      setState(() => _error = 'Die beiden neuen Passwörter stimmen nicht überein.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(syncProvider.notifier).withApi((api) => api.changePassword(_current.text, _next.text));
      if (!mounted) return;
      Navigator.pop(context);
      toast(context, 'Passwort geändert – deine anderen Geräte wurden abgemeldet.');
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = accountError(e));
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
            Text('Passwort ändern', style: t.text.headline.copyWith(color: c.onSurface)),
            SizedBox(height: t.space.xs),
            Text(
              'Alle anderen Geräte werden danach abgemeldet.',
              style: t.text.caption.copyWith(color: c.onSurfaceMuted),
            ),
            SizedBox(height: t.space.lg),
            TextField(
              controller: _current,
              obscureText: true,
              autofillHints: const [AutofillHints.password],
              decoration: const InputDecoration(labelText: 'Aktuelles Passwort'),
            ),
            SizedBox(height: t.space.md),
            TextField(
              controller: _next,
              obscureText: true,
              autofillHints: const [AutofillHints.newPassword],
              decoration: const InputDecoration(labelText: 'Neues Passwort', helperText: 'Mindestens 8 Zeichen'),
            ),
            SizedBox(height: t.space.md),
            TextField(
              controller: _repeat,
              obscureText: true,
              autofillHints: const [AutofillHints.newPassword],
              decoration: const InputDecoration(labelText: 'Neues Passwort wiederholen'),
              onSubmitted: (_) => _submit(),
            ),
            _ErrorLine(_error),
            SizedBox(height: t.space.xl),
            _SubmitButton(label: 'Passwort ändern', busy: _busy, onPressed: _submit),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ user management

/// Admin view: every account on the server with its usage, plus actions.
class AdminUsersSheet extends ConsumerStatefulWidget {
  const AdminUsersSheet({super.key});

  @override
  ConsumerState<AdminUsersSheet> createState() => _AdminUsersSheetState();
}

class _AdminUsersSheetState extends ConsumerState<AdminUsersSheet> {
  late Future<List<ServerUser>> _users = _load();

  Future<List<ServerUser>> _load() => ref.read(syncProvider.notifier).withApi((api) => api.adminUsers());

  void _reload() => setState(() => _users = _load());

  Future<void> _add() async {
    final created = await showReadrSheet<bool>(context, (_) => const _NewUserSheet());
    if (created == true) _reload();
  }

  Future<void> _open(ServerUser user, String? me) async {
    final changed = await showReadrSheet<bool>(
      context,
      (_) => _UserActionsSheet(user: user, isSelf: user.username == me),
    );
    if (changed == true) _reload();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = t.colors;
    final me = ref.watch(syncProvider.select((s) => s.account?.username));
    return Padding(
      padding: EdgeInsets.fromLTRB(t.space.xl, 0, t.space.xl, t.space.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('Benutzer', style: t.text.headline.copyWith(color: c.onSurface)),
              ),
              IconBtn(icon: LucideIcons.userPlus, label: 'Benutzer anlegen', color: c.onSurface, onTap: _add),
            ],
          ),
          SizedBox(height: t.space.md),
          FutureBuilder<List<ServerUser>>(
            future: _users,
            builder: (context, snap) {
              if (snap.hasError) {
                final e = snap.error;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _ErrorLine(e is ApiException ? accountError(e) : '$e'),
                    SizedBox(height: t.space.md),
                    OutlinedButton(onPressed: _reload, child: const Text('Erneut versuchen')),
                  ],
                );
              }
              final users = snap.data;
              if (users == null) {
                return Column(
                  children: [
                    for (var i = 0; i < 3; i++)
                      Padding(
                        padding: EdgeInsets.only(bottom: t.space.sm),
                        child: Skeleton(height: t.space.hitTarget + t.space.md, radius: t.shape.controlRadius),
                      ),
                  ],
                );
              }
              return SettingsGroup(
                children: [
                  for (final u in users)
                    SettingsTile(
                      icon: u.isAdmin ? LucideIcons.shieldCheck : LucideIcons.user,
                      title: '${u.displayName}${u.username == me ? ' (du)' : ''}',
                      subtitle: [
                        '@${u.username}',
                        if (u.isAdmin) 'Administrator',
                        '${u.sessionCount} ${u.sessionCount == 1 ? 'Gerät' : 'Geräte'}',
                        Fmt.bytes(u.storageBytes),
                        if (u.lastSeenAt != null) 'aktiv ${Fmt.relative(u.lastSeenAt!)}',
                      ].join(' · '),
                      trailing: Icon(LucideIcons.chevronRight, color: c.onSurfaceMuted),
                      onTap: () => _open(u, me),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _NewUserSheet extends ConsumerStatefulWidget {
  const _NewUserSheet();

  @override
  ConsumerState<_NewUserSheet> createState() => _NewUserSheetState();
}

class _NewUserSheetState extends ConsumerState<_NewUserSheet> {
  final _user = TextEditingController();
  final _name = TextEditingController();
  final _pass = TextEditingController();
  bool _admin = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _user.dispose();
    _name.dispose();
    _pass.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final name = _name.text.trim();
      final u = await ref
          .read(syncProvider.notifier)
          .withApi(
            (api) => api.adminCreateUser(
              username: _user.text.trim(),
              password: _pass.text,
              displayName: name.isEmpty ? null : name,
              isAdmin: _admin,
            ),
          );
      if (!mounted) return;
      Navigator.pop(context, true);
      toast(context, '„${u.username}“ angelegt');
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = accountError(e));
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
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Benutzer anlegen', style: t.text.headline.copyWith(color: c.onSurface)),
          SizedBox(height: t.space.lg),
          TextField(
            controller: _user,
            autocorrect: false,
            decoration: const InputDecoration(
              labelText: 'Benutzername',
              helperText: '3–32 Zeichen: Buchstaben, Ziffern, . _ -',
            ),
          ),
          SizedBox(height: t.space.md),
          TextField(
            controller: _name,
            decoration: const InputDecoration(labelText: 'Anzeigename (optional)'),
          ),
          SizedBox(height: t.space.md),
          TextField(
            controller: _pass,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'Passwort', helperText: 'Mindestens 8 Zeichen'),
          ),
          SizedBox(height: t.space.md),
          SettingsGroup(
            children: [
              SwitchTile(
                icon: LucideIcons.shieldCheck,
                title: 'Administrator',
                subtitle: 'Darf Benutzer anlegen, ändern und löschen',
                value: _admin,
                onChanged: (v) => setState(() => _admin = v),
              ),
            ],
          ),
          _ErrorLine(_error),
          SizedBox(height: t.space.xl),
          _SubmitButton(label: 'Anlegen', busy: _busy, onPressed: _submit),
        ],
      ),
    );
  }
}

class _UserActionsSheet extends ConsumerStatefulWidget {
  const _UserActionsSheet({required this.user, required this.isSelf});

  final ServerUser user;
  final bool isSelf;

  @override
  ConsumerState<_UserActionsSheet> createState() => _UserActionsSheetState();
}

class _UserActionsSheetState extends ConsumerState<_UserActionsSheet> {
  late bool _admin = widget.user.isAdmin;
  bool _busy = false;
  String? _error;

  SyncEngine get _sync => ref.read(syncProvider.notifier);

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = accountError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleAdmin(bool v) => _run(() async {
    await _sync.withApi((api) => api.adminUpdateUser(widget.user.id, isAdmin: v));
    if (mounted) setState(() => _admin = v);
  });

  Future<void> _resetPassword() async {
    final pass = await promptText(
      context,
      title: 'Neues Passwort für „${widget.user.username}“',
      hint: 'Mindestens 8 Zeichen',
    );
    if (pass == null || !mounted) return;
    if (pass.length < 8) {
      setState(() => _error = 'Das Passwort braucht mindestens 8 Zeichen.');
      return;
    }
    await _run(() async {
      await _sync.withApi((api) => api.adminUpdateUser(widget.user.id, password: pass));
      if (!mounted) return;
      Navigator.pop(context, true);
      toast(context, 'Passwort geändert – alle Geräte von „${widget.user.username}“ wurden abgemeldet.');
    });
  }

  Future<void> _delete() async {
    final ok = await confirm(
      context,
      title: '„${widget.user.username}“ löschen?',
      message:
          'Das Konto wird mit allen Büchern, Markierungen, Lesefortschritten und Dateien endgültig vom Server gelöscht. Das lässt sich nicht rückgängig machen.',
      action: 'Endgültig löschen',
    );
    if (!ok || !mounted) return;
    await _run(() async {
      await _sync.withApi((api) => api.adminDeleteUser(widget.user.id));
      if (!mounted) return;
      Navigator.pop(context, true);
      toast(context, '„${widget.user.username}“ gelöscht');
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = t.colors;
    final u = widget.user;
    return Padding(
      padding: EdgeInsets.fromLTRB(t.space.xl, 0, t.space.xl, t.space.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FitWordsText(u.displayName, maxLines: 2, style: t.text.headline.copyWith(color: c.onSurface)),
          SizedBox(height: t.space.xs),
          Text(
            [
              '@${u.username}',
              if (u.createdAt != null) 'seit ${Fmt.dateMs(u.createdAt!)}',
              Fmt.bytes(u.storageBytes),
            ].join(' · '),
            style: t.text.caption.copyWith(color: c.onSurfaceMuted),
          ),
          SizedBox(height: t.space.lg),
          SettingsGroup(
            footer: widget.isSelf ? 'Dein eigenes Konto verwaltest du über „Passwort ändern“ im Profil.' : null,
            children: [
              SwitchTile(
                icon: LucideIcons.shieldCheck,
                title: 'Administrator',
                subtitle: widget.isSelf ? 'Eigene Rechte lassen sich hier nicht ändern' : 'Darf Benutzer verwalten',
                value: _admin,
                onChanged: widget.isSelf || _busy ? null : _toggleAdmin,
              ),
              if (!widget.isSelf) ...[
                SettingsTile(
                  icon: LucideIcons.keyRound,
                  title: 'Passwort zurücksetzen',
                  subtitle: 'Meldet alle Geräte dieses Kontos ab',
                  onTap: _busy ? null : _resetPassword,
                ),
                SettingsTile(
                  icon: LucideIcons.trash2,
                  title: 'Benutzer löschen',
                  danger: true,
                  onTap: _busy ? null : _delete,
                ),
              ],
            ],
          ),
          _ErrorLine(_error),
        ],
      ),
    );
  }
}

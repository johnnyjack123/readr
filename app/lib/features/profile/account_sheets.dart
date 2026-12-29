import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/sync.dart';
import '../../core/design/tokens.dart';
import '../../core/util/format.dart';
import '../../core/widgets/widgets.dart';
import '../../data/sync/api.dart';
import '../../l10n/l10n.dart';
import '../book/book_sheet.dart';
import '../common/status_text.dart';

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
      setState(() => _error = context.l10n.passwordNewTooShort);
      return;
    }
    if (_next.text != _repeat.text) {
      setState(() => _error = context.l10n.passwordMismatch);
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
      toast(context, context.l10n.passwordChanged);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = accountErrorText(context.l10n, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = t.colors;
    final l = context.l10n;
    return Padding(
      padding: EdgeInsets.fromLTRB(t.space.xl, 0, t.space.xl, t.space.xl + MediaQuery.viewInsetsOf(context).bottom),
      child: AutofillGroup(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l.profileChangePassword, style: t.text.headline.copyWith(color: c.onSurface)),
            SizedBox(height: t.space.xs),
            Text(l.passwordChangeNote, style: t.text.caption.copyWith(color: c.onSurfaceMuted)),
            SizedBox(height: t.space.lg),
            TextField(
              controller: _current,
              obscureText: true,
              autofillHints: const [AutofillHints.password],
              decoration: InputDecoration(labelText: l.passwordCurrent),
            ),
            SizedBox(height: t.space.md),
            TextField(
              controller: _next,
              obscureText: true,
              autofillHints: const [AutofillHints.newPassword],
              decoration: InputDecoration(labelText: l.passwordNew, helperText: l.signInPasswordHelper),
            ),
            SizedBox(height: t.space.md),
            TextField(
              controller: _repeat,
              obscureText: true,
              autofillHints: const [AutofillHints.newPassword],
              decoration: InputDecoration(labelText: l.passwordRepeat),
              onSubmitted: (_) => _submit(),
            ),
            _ErrorLine(_error),
            SizedBox(height: t.space.xl),
            _SubmitButton(label: l.profileChangePassword, busy: _busy, onPressed: _submit),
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
  bool? _registrationOpen;
  bool _savingRegistration = false;

  @override
  void initState() {
    super.initState();
    unawaited(
      ref
          .read(syncProvider.notifier)
          .withApi((api) => api.adminRegistrationOpen())
          .then((v) {
            if (mounted) setState(() => _registrationOpen = v);
          })
          .catchError((Object _) {}),
    );
  }

  Future<void> _setRegistration(bool open) async {
    setState(() => _savingRegistration = true);
    try {
      final v = await ref.read(syncProvider.notifier).withApi((api) => api.adminSetRegistrationOpen(open));
      if (mounted) setState(() => _registrationOpen = v);
      ref.invalidate(serverInfoProvider);
    } on ApiException catch (e) {
      if (mounted) toast(context, accountErrorText(context.l10n, e));
    } finally {
      if (mounted) setState(() => _savingRegistration = false);
    }
  }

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
    final l = context.l10n;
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
                child: Text(l.usersTitle, style: t.text.headline.copyWith(color: c.onSurface)),
              ),
              IconBtn(icon: LucideIcons.userPlus, label: l.usersAdd, color: c.onSurface, onTap: _add),
            ],
          ),
          SizedBox(height: t.space.md),
          if (_registrationOpen != null) ...[
            SettingsGroup(
              children: [
                SwitchTile(
                  icon: LucideIcons.userRoundPlus,
                  title: l.usersRegistrationOpen,
                  subtitle: _registrationOpen! ? l.usersRegistrationOpenHint : l.usersRegistrationClosedHint,
                  value: _registrationOpen!,
                  onChanged: _savingRegistration ? null : _setRegistration,
                ),
              ],
            ),
            SizedBox(height: t.space.md),
          ],
          FutureBuilder<List<ServerUser>>(
            future: _users,
            builder: (context, snap) {
              if (snap.hasError) {
                final e = snap.error;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _ErrorLine(e is ApiException ? accountErrorText(context.l10n, e) : '$e'),
                    SizedBox(height: t.space.md),
                    OutlinedButton(onPressed: _reload, child: Text(l.commonRetry)),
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
                      title: u.username == me ? l.usersYou(u.displayName) : u.displayName,
                      subtitle: [
                        '@${u.username}',
                        if (u.isAdmin) l.usersAdmin,
                        l.usersDeviceCount(u.sessionCount),
                        Fmt.bytes(u.storageBytes),
                        if (u.lastSeenAt != null) l.usersActive(Fmt.relative(u.lastSeenAt!)),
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
      toast(context, context.l10n.usersCreated(u.username));
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = accountErrorText(context.l10n, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = t.colors;
    final l = context.l10n;
    return Padding(
      padding: EdgeInsets.fromLTRB(t.space.xl, 0, t.space.xl, t.space.xl + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l.usersAdd, style: t.text.headline.copyWith(color: c.onSurface)),
          SizedBox(height: t.space.lg),
          TextField(
            controller: _user,
            autocorrect: false,
            decoration: InputDecoration(labelText: l.signInUsername, helperText: l.usersUsernameHelper),
          ),
          SizedBox(height: t.space.md),
          TextField(
            controller: _name,
            decoration: InputDecoration(labelText: l.usersDisplayName),
          ),
          SizedBox(height: t.space.md),
          TextField(
            controller: _pass,
            obscureText: true,
            decoration: InputDecoration(labelText: l.signInPassword, helperText: l.signInPasswordHelper),
          ),
          SizedBox(height: t.space.md),
          SettingsGroup(
            children: [
              SwitchTile(
                icon: LucideIcons.shieldCheck,
                title: l.usersAdmin,
                subtitle: l.usersAdminHint,
                value: _admin,
                onChanged: (v) => setState(() => _admin = v),
              ),
            ],
          ),
          _ErrorLine(_error),
          SizedBox(height: t.space.xl),
          _SubmitButton(label: l.commonCreate, busy: _busy, onPressed: _submit),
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
      if (mounted) setState(() => _error = accountErrorText(context.l10n, e));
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
      title: context.l10n.usersNewPasswordFor(widget.user.username),
      hint: context.l10n.signInPasswordHelper,
    );
    if (pass == null || !mounted) return;
    if (pass.length < 8) {
      setState(() => _error = context.l10n.passwordTooShort);
      return;
    }
    await _run(() async {
      await _sync.withApi((api) => api.adminUpdateUser(widget.user.id, password: pass));
      if (!mounted) return;
      Navigator.pop(context, true);
      toast(context, context.l10n.usersPasswordReset(widget.user.username));
    });
  }

  Future<void> _delete() async {
    final l = context.l10n;
    final ok = await confirm(
      context,
      title: l.usersDeleteTitle(widget.user.username),
      message: l.usersDeleteMessage,
      action: l.usersDeleteAction,
    );
    if (!ok || !mounted) return;
    await _run(() async {
      await _sync.withApi((api) => api.adminDeleteUser(widget.user.id));
      if (!mounted) return;
      Navigator.pop(context, true);
      toast(context, context.l10n.usersDeleted(widget.user.username));
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = t.colors;
    final l = context.l10n;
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
              if (u.createdAt != null) l.usersSince(Fmt.dateMs(u.createdAt!)),
              Fmt.bytes(u.storageBytes),
            ].join(' · '),
            style: t.text.caption.copyWith(color: c.onSurfaceMuted),
          ),
          SizedBox(height: t.space.lg),
          SettingsGroup(
            footer: widget.isSelf ? l.usersSelfFooter : null,
            children: [
              SwitchTile(
                icon: LucideIcons.shieldCheck,
                title: l.usersAdmin,
                subtitle: widget.isSelf ? l.usersAdminSelf : l.usersAdminHintShort,
                value: _admin,
                onChanged: widget.isSelf || _busy ? null : _toggleAdmin,
              ),
              if (!widget.isSelf) ...[
                SettingsTile(
                  icon: LucideIcons.keyRound,
                  title: l.usersResetPassword,
                  subtitle: l.usersResetPasswordHint,
                  onTap: _busy ? null : _resetPassword,
                ),
                SettingsTile(
                  icon: LucideIcons.trash2,
                  title: l.usersDelete,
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

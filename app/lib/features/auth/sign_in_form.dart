import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/sync.dart';
import '../../core/design/tokens.dart';
import '../../data/sync/api.dart';
import '../../l10n/l10n.dart';
import '../common/status_text.dart';

/// Server address, user name and password; signs in or, where the server
/// allows it, creates an account. Used by the sign-in sheet and the web
/// app's sign-in page.
class SignInForm extends ConsumerStatefulWidget {
  const SignInForm({super.key, this.onDone, this.title});

  /// Called after a successful sign-in.
  final VoidCallback? onDone;

  /// Replaces the "Sign in" / "Create account" headline.
  final String? title;

  @override
  ConsumerState<SignInForm> createState() => _SignInFormState();
}

class _SignInFormState extends ConsumerState<SignInForm> {
  final _server = TextEditingController();
  final _user = TextEditingController();
  final _pass = TextEditingController();
  Timer? _probe;

  bool _register = false;
  bool _busy = false;
  String? _error;

  /// What the server says: whether anyone may register there. Null until it
  /// answered; registration is only offered when it is open.
  bool? _registrationOpen;

  /// The web app came from this server; its address is only shown on demand.
  bool _ownServer = false;

  @override
  void initState() {
    super.initState();
    final last = ref.read(syncProvider.notifier).lastLogin;
    if (kIsWeb && Uri.base.hasAuthority) {
      // The server image also hosts the web app, so its own origin is the
      // most likely server address.
      _server.text = Uri.base.origin;
      _ownServer = true;
      if (last != null && ReadrApi.normalizeServer(last.server) == Uri.base.origin) _user.text = last.username;
    } else if (last != null) {
      _server.text = last.server;
      _user.text = last.username;
    }
    _server.addListener(_serverChanged);
    unawaited(_checkServer());
  }

  @override
  void dispose() {
    _probe?.cancel();
    _server.dispose();
    _user.dispose();
    _pass.dispose();
    super.dispose();
  }

  void _serverChanged() {
    _probe?.cancel();
    _probe = Timer(const Duration(milliseconds: 600), _checkServer);
  }

  Future<void> _checkServer() async {
    final address = _server.text.trim();
    if (address.isEmpty) return;
    ReadrApi? api;
    bool? open;
    try {
      api = ReadrApi(address);
      final health = await api.health();
      open = health['name'] == 'readr' && health['registrationOpen'] == true;
    } on Object {
      open = null;
    } finally {
      api?.close();
    }
    if (!mounted || address != _server.text.trim()) return;
    setState(() {
      _registrationOpen = open;
      if (open != true) _register = false;
      // The page's own origin is no readr server (a static copy of the web
      // app): the address has to be entered.
      if (_ownServer && open == null) _ownServer = false;
    });
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(syncProvider.notifier).signIn(_server.text, _user.text.trim(), _pass.text, register: _register);
      if (mounted) widget.onDone?.call();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = signInErrorText(context.l10n, e));
    } on FormatException {
      if (mounted) setState(() => _error = context.l10n.errorInvalidServerAddress);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = t.colors;
    final l = context.l10n;
    return AutofillGroup(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _register ? l.signInRegisterTitle : widget.title ?? l.signInTitle,
            style: t.text.headline.copyWith(color: c.onSurface),
          ),
          SizedBox(height: t.space.lg),
          if (_ownServer)
            Row(
              children: [
                Icon(LucideIcons.server, size: 16, color: c.onSurfaceMuted),
                SizedBox(width: t.space.sm),
                Expanded(
                  child: Text(
                    Uri.base.host,
                    style: t.text.caption.copyWith(color: c.onSurfaceMuted),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                TextButton(
                  onPressed: _busy ? null : () => setState(() => _ownServer = false),
                  child: Text(l.signInOtherServer),
                ),
              ],
            )
          else
            TextField(
              controller: _server,
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: InputDecoration(labelText: l.signInServer, hintText: l.signInServerHint),
            ),
          SizedBox(height: t.space.md),
          TextField(
            controller: _user,
            autocorrect: false,
            autofillHints: const [AutofillHints.username],
            decoration: InputDecoration(labelText: l.signInUsername),
          ),
          SizedBox(height: t.space.md),
          TextField(
            controller: _pass,
            obscureText: true,
            autofillHints: [_register ? AutofillHints.newPassword : AutofillHints.password],
            decoration: InputDecoration(
              labelText: l.signInPassword,
              helperText: _register ? l.signInPasswordHelper : null,
            ),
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
                ? SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.5, color: c.onAccent))
                : Text(_register ? l.signInRegisterTitle : l.signInTitle),
          ),
          if (_registrationOpen == true || _register) ...[
            SizedBox(height: t.space.sm),
            TextButton(
              onPressed: _busy ? null : () => setState(() => _register = !_register),
              child: Text(_register ? l.signInHaveAccount : l.signInCreateAccount),
            ),
          ],
        ],
      ),
    );
  }
}

import 'package:material_ui/material_ui.dart';

import '../../app/version.dart';
import '../../core/design/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import 'sign_in_form.dart';

/// The web app's first page: its library lives on the server, so nothing
/// works before signing in. The router leaves it once an account is set.
class LoginScreen extends StatelessWidget {
  const LoginScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = t.colors;
    final l = context.l10n;
    return Scaffold(
      backgroundColor: c.canvasBottom,
      body: CanvasBackground(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: EdgeInsets.all(t.space.gutter),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'readr',
                      style: t.text.display.copyWith(color: c.onCanvas),
                      textAlign: TextAlign.center,
                    ),
                    SizedBox(height: t.space.sm),
                    Text(
                      l.loginWebHint,
                      style: t.text.body.copyWith(color: c.onCanvasMuted),
                      textAlign: TextAlign.center,
                    ),
                    SizedBox(height: t.space.xl),
                    Container(
                      padding: EdgeInsets.all(t.space.xl),
                      decoration: BoxDecoration(
                        color: c.surface,
                        borderRadius: t.shape.cardRadius,
                        border: Border.all(color: c.divider),
                      ),
                      child: const SignInForm(),
                    ),
                    if (appVersion.isNotEmpty) ...[
                      SizedBox(height: t.space.lg),
                      Text(
                        'readr $appVersion',
                        style: t.text.caption.copyWith(color: c.onCanvasMuted),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

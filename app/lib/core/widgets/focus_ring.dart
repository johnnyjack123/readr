import 'package:material_ui/material_ui.dart';

import '../design/tokens.dart';

/// Two-tone focus ring drawn only for keyboard focus, visible on canvas and on
/// cards alike.
class FocusRing extends StatefulWidget {
  const FocusRing({
    super.key,
    required this.child,
    required this.radius,
    this.onActivate,
    this.focusNode,
    this.autofocus = false,
  });

  final Widget child;
  final BorderRadius radius;
  final VoidCallback? onActivate;
  final FocusNode? focusNode;
  final bool autofocus;

  @override
  State<FocusRing> createState() => _FocusRingState();
}

class _FocusRingState extends State<FocusRing> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final c = context.tokens.colors;
    return FocusableActionDetector(
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      enabled: widget.onActivate != null,
      onShowFocusHighlight: (v) => setState(() => _focused = v),
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onActivate?.call();
            return null;
          },
        ),
      },
      child: AnimatedContainer(
        duration: context.motion.fast,
        decoration: BoxDecoration(
          borderRadius: widget.radius,
          boxShadow: _focused
              ? [BoxShadow(color: c.focusHalo, spreadRadius: 2), BoxShadow(color: c.focus, spreadRadius: 4)]
              : const [],
        ),
        child: widget.child,
      ),
    );
  }
}

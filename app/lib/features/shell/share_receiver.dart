import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../book/book_sheet.dart';
import 'add_sheet.dart';

/// Saves web pages shared to readr from other apps (Android's share sheet)
/// as articles, once the user agrees. The platform side is `MainActivity.kt`.
class ShareReceiver extends ConsumerStatefulWidget {
  const ShareReceiver({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<ShareReceiver> createState() => _ShareReceiverState();
}

class _ShareReceiverState extends ConsumerState<ShareReceiver> {
  static const _channel = MethodChannel('readr/share');

  static bool get _supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  void initState() {
    super.initState();
    if (!_supported) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'shared') unawaited(_received(call.arguments as String?));
    });
    // A share that started the app waits until the app can show the result.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final text = await _channel.invokeMethod<String>('initial').catchError((Object _) => null);
      await _received(text);
    });
  }

  @override
  void dispose() {
    if (_supported) _channel.setMethodCallHandler(null);
    super.dispose();
  }

  Future<void> _received(String? text) async {
    if (!mounted || text == null) return;
    final l = context.l10n;
    final url = extractUrl(text);
    if (url == null) {
      toast(context, l.shareNoLink);
      return;
    }
    // Any app may share to readr, and the server fetches what gets saved: the user decides.
    final ok = await confirm(
      context,
      title: l.shareConfirmTitle,
      message: url,
      action: l.shareConfirmSave,
      danger: false,
    );
    if (!ok || !mounted) return;
    unawaited(saveLink(context, ref, url));
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

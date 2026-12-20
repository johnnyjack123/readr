import 'package:pdfrx/pdfrx.dart';

Future<void>? _ready;

/// Loads pdfium the first time a PDF is opened instead of at start-up, so
/// sessions that never touch a PDF do not carry it.
Future<void> ensurePdfium() => _ready ??= pdfrxFlutterInitialize();

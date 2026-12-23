import 'dart:typed_data';

import 'package:pdfrx/pdfrx.dart';

/// Without FFI there is no font data: every character is plain.
Future<Uint8List?> loadCharStyles(PdfPage page) async => null;

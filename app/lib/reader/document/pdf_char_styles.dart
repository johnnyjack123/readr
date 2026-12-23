/// Inline styles (italics) of each character on a PDF page. PDFium's font
/// data is only reachable through FFI, so the web build reflows without them.
library;

export 'pdf_char_styles_stub.dart' if (dart.library.ffi) 'pdf_char_styles_ffi.dart';

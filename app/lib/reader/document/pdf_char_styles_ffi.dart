import 'dart:ffi';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:pdfium_dart/pdfium_dart.dart' as pdfium_bindings;
import 'package:pdfrx/pdfrx.dart';

import 'doc_model.dart';

/// Style flags ([Inline.italic]) for each character of [page], indexed like
/// the characters of [PdfPage.loadText]. Null when nothing on the page is
/// styled or PDFium's font data cannot be reached.
Future<Uint8List?> loadCharStyles(PdfPage page) async {
  final int handle;
  try {
    // pdfrx has no API for fonts, but keeps PDFium's document handle in a
    // public field of its (private) document class.
    // The private class has no type to cast to, hence dynamic.
    final doc = page.document as dynamic;
    // ignore: avoid_dynamic_calls
    if (doc.isDisposed == true) return null;
    // ignore: avoid_dynamic_calls
    handle = (doc.document as Pointer).address;
  } on Object {
    return null;
  }
  try {
    // pdfrx's PDFium worker runs this after everything queued before it, as
    // it does pdfrx's own calls: PDFium must only be used from one thread.
    return await PdfrxEntryFunctions.instance.compute(_styles, (doc: handle, page: page.pageNumber - 1));
  } on Object {
    return null;
  }
}

pdfium_bindings.PDFium? _pdfium;

Uint8List? _styles(({int doc, int page}) p) {
  final pdfium = _pdfium ??= pdfium_bindings.getPdfium(modulePath: Pdfrx.pdfiumModulePath);
  final page = pdfium.FPDF_LoadPage(pdfium_bindings.FPDF_DOCUMENT.fromAddress(p.doc), p.page);
  if (page == nullptr) return null;
  final text = pdfium.FPDFText_LoadPage(page);
  const cap = 256;
  final name = calloc<Uint8>(cap);
  final flags = calloc<Int>();
  final matrix = calloc<pdfium_bindings.FS_MATRIX>();
  try {
    if (text == nullptr) return null;
    final n = pdfium.FPDFText_CountChars(text);
    if (n <= 0) return null;
    final out = Uint8List(n);
    final byFont = <String, bool>{};
    var any = false;
    for (var i = 0; i < n; i++) {
      final len = pdfium.FPDFText_GetFontInfo(text, i, name.cast(), cap, flags);
      // Spaces and line breaks PDFium inserts itself have no font.
      if (len <= 1) continue;
      final font = String.fromCharCodes(name.asTypedList(math.min(len, cap) - 1));
      var italic = byFont['$font/${flags.value}'] ??= isItalicFont(font, flags.value);
      if (!italic && pdfium.FPDFText_GetMatrix(text, i, matrix) != 0) {
        final m = matrix.ref;
        italic = isSlanted(m.a, m.b, m.c, m.d);
      }
      if (italic) {
        out[i] = Inline.italic;
        any = true;
      }
    }
    return any ? out : null;
  } finally {
    calloc
      ..free(name)
      ..free(flags)
      ..free(matrix);
    if (text != nullptr) pdfium.FPDFText_ClosePage(text);
    pdfium.FPDF_ClosePage(page);
  }
}

final _italicName = RegExp('italic|oblique|kursiv|slanted', caseSensitive: false);

/// "MinionPro-It", "MyriadPro-SemiboldIt", "Meta-NormalIta".
final _italicStyle = RegExp(r'(^|[a-z])(It|Ita|Ital|Obl)$');

/// Whether a font is an italic cut, by its descriptor flags (bit 7, Italic)
/// or by its name, for fonts whose descriptor leaves the flag out.
@visibleForTesting
bool isItalicFont(String name, int flags) {
  if (flags & 0x40 != 0) return true;
  // Embedded subsets carry a tag: "ABCDEF+Lyon-Italic".
  final base = name.substring(name.indexOf('+') + 1);
  if (_italicName.hasMatch(base)) return true;
  final cut = base.lastIndexOf(RegExp('[-,]'));
  return cut > 0 && _italicStyle.hasMatch(base.substring(cut + 1));
}

/// Whether a text matrix leans upright glyphs to the right: a synthetic
/// italic of a font that has no italic cut.
@visibleForTesting
bool isSlanted(double a, double b, double c, double d) =>
    a != 0 && d != 0 && (b / a).abs() < 0.02 && c / d > 0.1 && c / d < 0.6;

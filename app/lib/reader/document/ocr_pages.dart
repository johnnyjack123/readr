import 'dart:math' as math;

import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;
import 'package:pdfrx/pdfrx.dart';
// pdfrx's documents take only pages they can unwrap to their own, through
// this interface, which pdfrx_engine does not export.
// ignore: implementation_imports
import 'package:pdfrx_engine/src/pdf_page_proxies.dart' show PdfPageProxy;

import 'pdf_reflow.dart' show OcrLine, TextLayer;

/// A scanned page that answers [loadText] with its OCR text layer. pdfrx's
/// find bar and text selection read page text that way, so they search and
/// select the recognised text as if the PDF had it.
class OcrTextPage implements PdfPageProxy {
  OcrTextPage(this.basePage, this.lines);

  @override
  final PdfPage basePage;

  final List<OcrLine> lines;

  @override
  Future<PdfPageRawText?> loadText() async => isLoaded ? ocrRawText(lines, this) : null;

  @override
  PdfDocument get document => basePage.document;

  @override
  int get pageNumber => basePage.pageNumber;

  @override
  double get width => basePage.width;

  @override
  double get height => basePage.height;

  @override
  PdfPageRotation get rotation => basePage.rotation;

  @override
  bool get isLoaded => basePage.isLoaded;

  @override
  PdfPageRenderCancellationToken createCancellationToken() => basePage.createCancellationToken();

  @override
  Future<List<PdfLink>> loadLinks({bool compact = false, bool enableAutoLinkDetection = true}) =>
      basePage.loadLinks(compact: compact, enableAutoLinkDetection: enableAutoLinkDetection);

  @override
  Future<PdfImage?> render({
    int x = 0,
    int y = 0,
    int? width,
    int? height,
    double? fullWidth,
    double? fullHeight,
    int? backgroundColor,
    PdfPageRotation? rotationOverride,
    PdfAnnotationRenderingMode annotationRenderingMode = PdfAnnotationRenderingMode.annotationAndForms,
    int flags = PdfPageRenderFlags.none,
    PdfPageRenderCancellationToken? cancellationToken,
  }) => basePage.render(
    x: x,
    y: y,
    width: width,
    height: height,
    fullWidth: fullWidth,
    fullHeight: fullHeight,
    backgroundColor: backgroundColor,
    rotationOverride: rotationOverride,
    annotationRenderingMode: annotationRenderingMode,
    flags: flags,
    cancellationToken: cancellationToken,
  );
}

extension OcrTextPages on PdfDocument {
  /// Puts the OCR text of [layer]'s scanned pages where pdfrx looks for page
  /// text. False when the PDF backend refuses the pages; the PDF then keeps
  /// only its own text.
  bool useTextLayer(TextLayer layer) {
    var changed = false;
    final next = <PdfPage>[];
    for (final page in pages) {
      final lines = layer.pages[page.pageNumber];
      if (page is! OcrTextPage && lines != null && lines.isNotEmpty) {
        next.add(OcrTextPage(page, lines));
        changed = true;
      } else {
        next.add(page);
      }
    }
    if (!changed) return true;
    try {
      pages = next;
      return true;
    } on Object catch (e) {
      debugPrint('OCR text not attached: $e');
      return false;
    }
  }
}

extension NativePdfPage on PdfPage {
  /// The page with only the PDF's own text (no OCR).
  PdfPage get nativePage => switch (this) {
    final OcrTextPage page => page.basePage,
    final page => page,
  };
}

/// [lines] as PDFium reports a page's text: one rectangle per character in
/// PDF space (origin bottom-left, before the page's rotation). Characters
/// share their word's box evenly and the line's height; a space spans the gap
/// between two words and a line feed ends each line.
@visibleForTesting
PdfPageRawText ocrRawText(List<OcrLine> lines, PdfPage page) {
  final w = page.width;
  final h = page.height;
  final rotation = page.rotation.index;
  PdfRect toPdf(double left, double top, double right, double bottom) =>
      PdfRect(left * w, (1 - top) * h, right * w, (1 - bottom) * h).rotateReverse(rotation, page);

  final text = StringBuffer();
  final rects = <PdfRect>[];
  for (final line in lines) {
    final top = line.y;
    final bottom = line.y + line.h;
    var end = line.x;
    for (var i = 0; i < line.words.length; i++) {
      final word = line.words[i];
      final (x, _, ww, _) = line.word(i);
      if (i > 0) {
        text.write(' ');
        rects.add(toPdf(math.min(end, x), top, x, bottom));
      }
      final cw = ww / word.length;
      for (var k = 0; k < word.length; k++) {
        text.write(word[k]);
        rects.add(toPdf(x + k * cw, top, x + (k + 1) * cw, bottom));
      }
      end = x + ww;
    }
    text.write('\n');
    rects.add(toPdf(end, top, end, bottom));
  }
  return PdfPageRawText(text.toString(), rects);
}

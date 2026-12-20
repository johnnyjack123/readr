import 'package:flutter/widgets.dart';

/// Shrinks [style] (not below [minScale]) until the longest word of [text]
/// fits into [width]. Flutter cannot hyphenate, so long German compounds
/// would otherwise break in the middle of the word.
TextStyle fitWordsStyle(String text, TextStyle style, double width, TextScaler scaler, {double minScale = 0.6}) {
  final longest = text.split(RegExp(r'\s+')).fold('', (a, b) => b.length > a.length ? b : a);
  if (longest.isEmpty || width <= 0) return style;
  final tp = TextPainter(
    text: TextSpan(text: longest, style: style),
    textDirection: TextDirection.ltr,
    textScaler: scaler,
  )..layout();
  final w = tp.width;
  tp.dispose();
  if (w <= width) return style;
  final scale = (width / w * 0.97).clamp(minScale, 1.0);
  return style.copyWith(fontSize: (style.fontSize ?? 14) * scale);
}

/// [Text] whose words never break in the middle while shrinking a little is
/// enough; see [fitWordsStyle].
class FitWordsText extends StatelessWidget {
  const FitWordsText(this.text, {super.key, required this.style, this.maxLines, this.minScale = 0.75, this.textAlign});

  final String text;
  final TextStyle style;
  final int? maxLines;
  final double minScale;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) => Text(
        text,
        maxLines: maxLines,
        textAlign: textAlign,
        overflow: maxLines == null ? null : TextOverflow.ellipsis,
        style: fitWordsStyle(text, style, box.maxWidth, MediaQuery.textScalerOf(context), minScale: minScale),
      ),
    );
  }
}

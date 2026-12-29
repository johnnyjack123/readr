import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/services.dart';
import '../../core/design/tokens.dart';
import '../../core/widgets/fit_text.dart';
import '../../data/models/models.dart';

/// Image provider for content-addressed blobs. Keyed by hash, so the image
/// cache shares one decoded cover between feed, library and details.
@immutable
class BlobImage extends ImageProvider<BlobImage> {
  const BlobImage(this.hash, this.blobs);

  final String hash;
  final Blobs blobs;

  @override
  Future<BlobImage> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(BlobImage key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(codec: _load(decode), scale: 1);

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    final bytes = await blobs.read(hash);
    if (bytes == null) throw StateError('Blob $hash missing');
    return decode(await ui.ImmutableBuffer.fromUint8List(bytes));
  }

  @override
  bool operator ==(Object other) => other is BlobImage && other.hash == hash;

  @override
  int get hashCode => hash.hashCode;
}

/// Dominant, contrast-safe card colour derived from a cover (Apple-Music
/// style). The result keeps the theme's `onCard` text readable.
final coverColorProvider = FutureProvider.family<Color?, (String, Color)>((ref, key) async {
  final (hash, onCard) = key;
  final blobs = ref.watch(servicesProvider).blobs;
  final bytes = await blobs.read(hash);
  if (bytes == null) return null;
  final codec = await ui.instantiateImageCodec(bytes, targetWidth: 16, targetHeight: 16);
  final frame = await codec.getNextFrame();
  final data = await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
  frame.image.dispose();
  if (data == null) return null;
  var r = 0.0, g = 0.0, b = 0.0, wsum = 0.0;
  for (var i = 0; i < data.lengthInBytes; i += 4) {
    final c = Color.fromARGB(255, data.getUint8(i), data.getUint8(i + 1), data.getUint8(i + 2));
    final hsl = HSLColor.fromColor(c);
    // Saturated mid-tones describe a cover better than paper white or black.
    final w = 0.15 + hsl.saturation * (1 - (hsl.lightness - 0.5).abs() * 1.6).clamp(0.05, 1);
    r += c.r * w;
    g += c.g * w;
    b += c.b * w;
    wsum += w;
  }
  final avg = Color.from(alpha: 1, red: r / wsum, green: g / wsum, blue: b / wsum);
  final hsl = HSLColor.fromColor(avg);
  final lightText = onCard.computeLuminance() > 0.5;
  return hsl
      .withSaturation((hsl.saturation * 1.1).clamp(0.15, 0.65))
      .withLightness(lightText ? hsl.lightness.clamp(0.14, 0.24) : hsl.lightness.clamp(0.80, 0.88))
      .toColor();
});

/// Book cover with a typographic fallback for books without one.
class Cover extends ConsumerWidget {
  const Cover({super.key, required this.book, this.width, this.height, this.radius, this.heroTag});

  final Book book;
  final double? width;
  final double? height;
  final BorderRadius? radius;
  final Object? heroTag;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final r = radius ?? t.shape.coverRadius;
    final hash = book.coverHash;
    final blobs = ref.watch(servicesProvider).blobs;
    final local = ref.watch(localHashesProvider).value?.contains(hash) ?? false;
    Widget child;
    if (hash != null && local) {
      child = LayoutBuilder(
        builder: (context, c) {
          final dpr = MediaQuery.devicePixelRatioOf(context);
          final w = (c.maxWidth.isFinite ? c.maxWidth : (width ?? 300)) * dpr;
          return Image(
            image: ResizeImage(BlobImage(hash, blobs), width: _decodeWidth(w), policy: ResizeImagePolicy.fit),
            fit: BoxFit.cover,
            width: width,
            height: height,
            gaplessPlayback: true,
            frameBuilder: (context, child, frame, sync) => sync
                ? child
                : AnimatedOpacity(
                    opacity: frame == null ? 0 : 1,
                    duration: context.motion.medium,
                    curve: context.motion.enter,
                    child: child,
                  ),
            errorBuilder: (context, _, _) => GeneratedCover(book: book),
          );
        },
      );
    } else {
      child = GeneratedCover(book: book);
    }
    child = ClipRRect(
      borderRadius: r,
      child: SizedBox(width: width, height: height, child: child),
    );
    return heroTag == null ? child : Hero(tag: heroTag!, child: child);
  }
}

/// Decode widths in physical pixels. Covers that grow with a gesture (the
/// feed card) would otherwise decode a new size every frame and fill the
/// image cache with near-duplicates; a few fixed steps keep one or two
/// decoded copies per cover.
const _decodeSteps = [96, 160, 240, 360, 540, 810, 1200, 1600];

int _decodeWidth(double physical) => _decodeSteps.firstWhere((s) => s >= physical, orElse: () => _decodeSteps.last);

/// Typographic cover in theme colours, varied per title.
class GeneratedCover extends StatelessWidget {
  const GeneratedCover({super.key, required this.book});

  final Book book;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = t.colors;
    final seed = book.title.codeUnits.fold<int>(7, (a, b) => (a * 31 + b) & 0xFFFFFF);
    // Vary the theme's card colour per title; lightness stays put so the
    // card/onCard contrast pair remains valid.
    // Glass themes use a translucent card colour; a cover is always opaque,
    // and pure white would leave no room for the hue to show.
    final card = HSLColor.fromColor(c.card.withValues(alpha: 1));
    final base = card.lightness > 0.92 ? card.withLightness(0.92) : card;
    final hue = (base.hue + (seed % 70) - 35) % 360;
    final sat = (base.saturation + 0.12).clamp(0.0, 0.7);
    final from = base.withHue(hue).withSaturation(sat).toColor();
    final to = base
        .withHue((hue + 24) % 360)
        .withSaturation(sat)
        .withLightness((base.lightness + (base.lightness < 0.5 ? 0.07 : -0.05)).clamp(0.0, 1.0))
        .toColor();
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [from, to]),
      ),
      padding: EdgeInsets.all(t.space.lg),
      child: LayoutBuilder(
        builder: (context, box) {
          final small = box.maxWidth < 120;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                book.format.label.toUpperCase(),
                style: t.text.overline.copyWith(color: c.onCardMuted, fontSize: small ? 8 : null),
              ),
              const Spacer(),
              FitWordsText(
                book.title,
                maxLines: small ? 3 : 4,
                style: t.text.headline.copyWith(color: c.onCard, fontSize: small ? 13 : null),
              ),
              if (book.author != null && !small) ...[
                SizedBox(height: t.space.sm),
                Text(
                  book.author!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: t.text.caption.copyWith(color: c.onCardMuted),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

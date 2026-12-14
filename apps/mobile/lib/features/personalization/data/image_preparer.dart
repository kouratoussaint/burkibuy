import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:image/image.dart' as img;

import '../domain/image_import_rules.dart';

/// Image prête à l'envoi : original (éventuellement converti ou réduit selon M14) et
/// copie allégée pour l'éditeur.
class PreparedImage {
  const PreparedImage({
    required this.bytes,
    required this.mime,
    required this.widthPx,
    required this.heightPx,
    required this.sha256,
    required this.previewBytes,
    required this.previewMime,
    required this.preview,
    this.converted = false,
    this.reduced = false,
  });

  final Uint8List bytes;
  final String mime;
  final int widthPx;
  final int heightPx;
  final String sha256;
  final Uint8List previewBytes;
  final String previewMime;

  /// Copie allégée décodée, affichée tout de suite dans l'éditeur.
  final ui.Image preview;

  /// HEIC converti en JPEG.
  final bool converted;

  /// Réduit à 8 000 px sur le plus grand côté.
  final bool reduced;
}

/// Prépare une image choisie par le client (M14) :
/// - formats JPEG, PNG, WebP ; HEIC converti en JPEG ; tout autre format refusé ;
/// - 15 Mo au maximum, 300 px minimum sur le plus petit côté ;
/// - au-delà de 8 000 px, réduction à 8 000 px (mémoire des téléphones modestes) ;
/// - sinon l'original part **tel quel** (aucune recompression) ;
/// - copie allégée de 1 600 px au plus, PNG si l'image peut être transparente.
Future<PreparedImage> prepareImage(Uint8List source) async {
  final format = detectFormat(source);
  if (format == null) {
    throw const ImportFailure('Format non accepté : choisissez une image JPEG, PNG ou WebP.');
  }
  if (format != SourceFormat.heic && source.length > ImportRules.maxBytes) {
    throw ImportFailure('Image trop lourde (${formatMegabytes(source.length)}) : 15 Mo au maximum.');
  }

  final ui.ImmutableBuffer buffer;
  final ui.ImageDescriptor descriptor;
  try {
    buffer = await ui.ImmutableBuffer.fromUint8List(source);
    descriptor = await ui.ImageDescriptor.encoded(buffer);
  } catch (_) {
    throw ImportFailure(
      format == SourceFormat.heic
          ? 'Cette photo HEIC ne peut pas être lue sur ce téléphone : enregistrez-la en JPEG puis réessayez.'
          : 'Image illisible ou abîmée.',
    );
  }
  try {
    final w = descriptor.width, h = descriptor.height;
    if (math.min(w, h) < ImportRules.minSidePx) {
      throw ImportFailure(
        'Image trop petite ($w × $h px) : ${ImportRules.minSidePx} pixels au minimum sur le plus petit côté.',
      );
    }

    var bytes = source;
    var mime = format.mime;
    var outW = w, outH = h;
    final tooLarge = math.max(w, h) > ImportRules.maxSidePx;
    if (format == SourceFormat.heic || tooLarge) {
      final ratio = tooLarge ? ImportRules.maxSidePx / math.max(w, h) : 1.0;
      outW = math.max(1, (w * ratio).round());
      outH = math.max(1, (h * ratio).round());
      final image = await _decode(descriptor, outW, outH);
      final encoded = await _encode(image, alpha: format.mayHaveAlpha, quality: 92);
      image.dispose();
      bytes = encoded.bytes;
      mime = encoded.mime;
      if (bytes.length > ImportRules.maxBytes) {
        throw ImportFailure('Image trop lourde (${formatMegabytes(bytes.length)}) : 15 Mo au maximum.');
      }
    }

    // Copie allégée pour l'éditeur.
    final pr = math.min(1.0, ImportRules.previewMaxSidePx / math.max(w, h));
    final preview = await _decode(descriptor, math.max(1, (w * pr).round()), math.max(1, (h * pr).round()));
    final previewEncoded = await _encode(preview, alpha: format.mayHaveAlpha, quality: 85);

    return PreparedImage(
      bytes: bytes,
      mime: mime,
      widthPx: outW,
      heightPx: outH,
      sha256: sha256.convert(bytes).toString(),
      previewBytes: previewEncoded.bytes,
      previewMime: previewEncoded.mime,
      preview: preview,
      converted: format == SourceFormat.heic,
      reduced: tooLarge,
    );
  } finally {
    descriptor.dispose();
    buffer.dispose();
  }
}

Future<ui.Image> _decode(ui.ImageDescriptor d, int width, int height) async {
  final codec = await d.instantiateCodec(targetWidth: width, targetHeight: height);
  try {
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
}

/// PNG (transparence conservée) par le moteur Flutter ; JPEG par le paquet `image`,
/// dans un isolat pour ne pas figer l'écran.
Future<({Uint8List bytes, String mime})> _encode(ui.Image image, {required bool alpha, required int quality}) async {
  if (alpha) {
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    return (bytes: png!.buffer.asUint8List(), mime: 'image/png');
  }
  final rgba = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!.buffer.asUint8List();
  final w = image.width, h = image.height;
  final jpg = await Isolate.run(
    () => img.encodeJpg(
      img.Image.fromBytes(width: w, height: h, bytes: rgba.buffer, numChannels: 4),
      quality: quality,
    ),
  );
  return (bytes: jpg, mime: 'image/jpeg');
}

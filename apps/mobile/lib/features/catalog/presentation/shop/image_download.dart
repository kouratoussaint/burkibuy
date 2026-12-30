import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data' show ByteBuffer;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gal/gal.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import '../../../../design_system/tokens.g.dart';

/// Nom inscrit sur les images téléchargées : « BurkiBuy - FS SHOP » ; « BurkiBuy » pour sa propre boutique.
String watermarkText(String? shop) => shop == null || shop.trim().isEmpty || shop.trim().toLowerCase() == 'burkibuy'
    ? 'BurkiBuy'
    : 'BurkiBuy - ${shop.trim()}';

/// Enregistre des images dans la galerie du téléphone, avec le filigrane. Rend le nombre d'images enregistrées.
/// L'image d'origine, sur le serveur, n'est jamais modifiée (maquettes L1-6 à L1-8, B98).
typedef ImageDownloader = Future<int> Function(List<String> urls, {required String mark, required String name});

final imageDownloaderProvider = Provider<ImageDownloader>((ref) => downloadImages);

/// Accès à la galerie refusé par la personne (Android 10 et avant).
class GalleryDenied implements Exception {
  const GalleryDenied();
}

Future<int> downloadImages(List<String> urls, {required String mark, required String name}) async {
  if (!await Gal.hasPermission() && !await Gal.requestPermission()) throw const GalleryDenied();
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  var saved = 0;
  try {
    for (final (i, url) in urls.indexed) {
      try {
        final res = await (await client.getUrl(Uri.parse(url))).close().timeout(const Duration(seconds: 30));
        if (res.statusCode != 200) continue;
        final bytes = await watermarkImage(await consolidateHttpClientResponseBytes(res), mark);
        await Gal.putImageBytes(bytes, name: '$name-${i + 1}');
        saved++;
      } on GalException catch (e) {
        if (e.type == GalExceptionType.permissionDenied) throw const GalleryDenied();
      } on Exception {
        // Image suivante ; le nombre rendu dit combien ont réussi.
      }
    }
  } finally {
    client.close();
  }
  return saved;
}

/// Image avec [mark] en travers, au milieu, en blanc un peu transparent ; JPEG, taille d'origine.
Future<Uint8List> watermarkImage(Uint8List bytes, String mark) async {
  final image = (await (await ui.instantiateImageCodec(bytes)).getNextFrame()).image;
  final w = image.width.toDouble(), h = image.height.toDouble();
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)
    ..drawRect(Rect.fromLTWH(0, 0, w, h), Paint()..color = Colors.white)
    ..drawImage(image, Offset.zero, Paint());
  TextPainter painter(double size) => TextPainter(
    textDirection: TextDirection.ltr,
    maxLines: 1,
    text: TextSpan(
      text: mark,
      style: TextStyle(
        fontFamily: MmFonts.heading,
        fontWeight: FontWeight.w700,
        fontSize: size,
        color: const Color(0xB8FFFFFF),
        shadows: [Shadow(offset: Offset(0, size * .03), blurRadius: size * .08, color: const Color(0xA6000000))],
      ),
    ),
  )..layout();
  final probe = painter(100);
  final text = painter(math.max(8, math.min(100 * w * .74 / probe.width, h * .12)));
  canvas
    ..translate(w / 2, h / 2)
    ..rotate(-math.pi / 10);
  text.paint(canvas, Offset(-text.width / 2, -text.height / 2));
  final out = await recorder.endRecording().toImage(image.width, image.height);
  final raw = (await out.toByteData())!.buffer;
  image.dispose();
  out.dispose();
  return compute(_encode, (raw, w.toInt(), h.toInt()));
}

Uint8List _encode((ByteBuffer, int, int) a) =>
    img.encodeJpg(img.Image.fromBytes(width: a.$2, height: a.$3, bytes: a.$1, numChannels: 4), quality: 90);

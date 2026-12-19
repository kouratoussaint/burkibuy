import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Photo de profil recadrée (correction du 19/12/2026) : partie gardée (normalisée 0..1, écran de recadrage du
/// Lot 07), orientation de l'appareil appliquée, 800 px au plus de côté, JPEG. À lancer hors du fil d'affichage
/// (`compute`).
Uint8List cropAvatar((Uint8List bytes, double x, double y, double w, double h) a) {
  final (bytes, x, y, w, h) = a;
  final decoded = img.decodeImage(bytes);
  if (decoded == null) throw const FormatException('Image illisible.');
  final src = img.bakeOrientation(decoded);
  final left = (x * src.width).round().clamp(0, src.width - 1);
  final top = (y * src.height).round().clamp(0, src.height - 1);
  final width = (w * src.width).round().clamp(1, src.width - left);
  final height = (h * src.height).round().clamp(1, src.height - top);
  var out = img.copyCrop(src, x: left, y: top, width: width, height: height);
  final longest = out.width > out.height ? out.width : out.height;
  if (longest > 800) {
    out = out.width >= out.height ? img.copyResize(out, width: 800) : img.copyResize(out, height: 800);
  }
  return Uint8List.fromList(img.encodeJpg(out, quality: 85));
}

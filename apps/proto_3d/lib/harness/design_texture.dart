import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

/// Texture de mesure du tee-shirt (assets/tshirt.glb) : face avant sur la moitié gauche,
/// dos sur la moitié droite, haut de l'image = encolure.
///
/// Le motif change à chaque numéro d'essai pour que chaque synchronisation 2D → 3D soit
/// visible à l'écran. Ce n'est pas un rendu de création MON MOOD : c'est un motif d'essai
/// dessiné sur un Canvas, à la taille d'une vraie texture d'aperçu.
class DesignTexture {
  const DesignTexture({required this.width, this.flipVertical = false});

  /// Largeur totale (avant + dos). Hauteur = largeur / 2.
  final int width;

  /// Retourne l'image (haut/bas) au dessin, sans coût supplémentaire, si un moteur
  /// attend la première ligne en bas.
  final bool flipVertical;

  int get height => width ~/ 2;

  // Zone poitrine du modèle de mesure, en fraction de la face avant (voir tool/generate_tshirt.py).
  static const _zoneLeft = 0.29, _zoneRight = 0.71, _zoneTop = 0.19, _zoneBottom = 0.78;

  /// Image PNG (chemin model-viewer : la WebView reçoit une URL data:).
  Future<Uint8List> png(int trial) => _encode(trial, ui.ImageByteFormat.png);

  /// Pixels RGBA 8 bits bruts (chemin Thermion : envoi direct à la texture, sans PNG).
  Future<Uint8List> rgba(int trial) => _encode(trial, ui.ImageByteFormat.rawRgba);

  Future<Uint8List> _encode(int trial, ui.ImageByteFormat format) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final w = width.toDouble(), h = height.toDouble(), face = w / 2;
    if (flipVertical) {
      canvas
        ..translate(0, h)
        ..scale(1, -1);
    }

    canvas.drawRect(Rect.fromLTWH(0, 0, w, h), Paint()..color = const Color(0xFFF4F4F2));

    final hue = (trial * 47) % 360;
    final main = HSLColor.fromAHSL(1, hue.toDouble(), 0.65, 0.45).toColor();
    final second = HSLColor.fromAHSL(1, ((hue + 150) % 360).toDouble(), 0.6, 0.55).toColor();

    // Face avant : cadre de zone, cercle, bandeau et numéro d'essai.
    final zone = Rect.fromLTRB(face * _zoneLeft, h * _zoneTop, face * _zoneRight, h * _zoneBottom);
    canvas.drawRect(
      zone,
      Paint()
        ..color = const Color(0xFFBDBDBD)
        ..style = PaintingStyle.stroke
        ..strokeWidth = w / 1024,
    );
    canvas.drawCircle(zone.center.translate(0, -zone.height * 0.12), zone.width * 0.28, Paint()..color = main);
    canvas.drawRect(
      Rect.fromLTWH(zone.left, zone.top + zone.height * 0.72, zone.width, zone.height * 0.12),
      Paint()..color = second,
    );
    _text(canvas, 'ESSAI $trial', zone.center.translate(0, zone.height * 0.36), zone.width * 0.11, Colors.black);
    _text(canvas, 'avant', Offset(face / 2, h * 0.9), w / 60, const Color(0xFF9E9E9E));

    // Dos : grand numéro et marque de face.
    _text(canvas, '$trial', Offset(face * 1.5, h * 0.45), face * 0.25, main);
    _text(canvas, 'dos', Offset(face * 1.5, h * 0.9), w / 60, const Color(0xFF9E9E9E));

    final picture = recorder.endRecording();
    final image = await picture.toImage(width, height);
    picture.dispose();
    final data = await image.toByteData(format: format);
    image.dispose();
    return data!.buffer.asUint8List();
  }

  void _text(Canvas canvas, String text, Offset center, double size, Color color) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(fontSize: size, color: color, fontWeight: FontWeight.w700),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas, center - Offset(painter.width / 2, painter.height / 2));
    painter.dispose();
  }
}

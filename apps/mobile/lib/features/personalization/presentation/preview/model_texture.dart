import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:mm_design_engine/mm_design_engine.dart' as engine;

import '../../data/models_3d.dart';
import '../../data/zones_repository.dart';
import '../editor/element_painting.dart';

/// Place d'une zone dans la texture d'un modèle 3D.
class ZonePlacement {
  const ZonePlacement({required this.rect, required this.face, required this.pxPerMm, this.copies = const [0]});

  /// Zone, en pixels de texture.
  final Rect rect;

  /// Face du modèle qui la reçoit, en pixels (la zone n'en déborde pas, sauf tour complet).
  final Rect face;
  final double pxPerMm;

  /// Décalages horizontaux où la zone est dessinée (tour complet : aussi de l'autre côté).
  final List<double> copies;
}

/// Place [zone] dans la face du modèle qui correspond à sa face : à l'échelle (taille réelle en mm),
/// centrée sur sa position d'aperçu (preview_box) si elle existe, sinon au centre par défaut de la face.
ZonePlacement placeZone(Model3d model, PersonalizationZone zone, Size texture) {
  final f = model.faceFor(zone.face);
  final face = Rect.fromLTRB(
    f.uv.left * texture.width,
    f.uv.top * texture.height,
    f.uv.right * texture.width,
    f.uv.bottom * texture.height,
  );
  final k = face.width / f.mm.width;
  final box = zone.previewBox;
  final center = box == null ? f.center : Offset(box.x + box.w / 2, box.y + box.h / 2);
  final rect = Rect.fromCenter(
    center: Offset(face.left + center.dx * face.width, face.top + center.dy * face.height),
    width: zone.widthMm * k,
    height: zone.heightMm * k,
  );
  return ZonePlacement(rect: rect, face: face, pxPerMm: k, copies: f.wrap ? [-face.width, 0, face.width] : const [0]);
}

/// Taille de texture utilisée : celle du modèle, ramenée à [maxWidth] (proportions gardées).
Size textureSizeFor(Model3d model, {int maxWidth = 1024}) {
  final s = model.textureSize;
  final scale = math.min(1.0, maxWidth / s.width);
  return Size((s.width * scale).roundToDouble(), (s.height * scale).roundToDouble());
}

/// Une zone de la création et sa définition.
typedef TextureZone = ({PersonalizationZone zone, engine.ZoneDesign design});

/// Dessine la texture du modèle : couleur de la variante partout, puis chaque zone de la
/// création à sa place, découpée à la zone (comme à l'impression). Retourne un PNG.
Future<Uint8List> composeTexture({
  required Model3d model,
  required List<TextureZone> zones,
  required Color support,
  ui.Image? Function(String assetId)? imageOf,
  int maxWidth = 1024,
}) async {
  final size = textureSizeFor(model, maxWidth: maxWidth);
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(Offset.zero & size, Paint()..color = support);
  for (final z in zones) {
    final p = placeZone(model, z.zone, size);
    final frame = z.design.frame;
    for (final dx in p.copies) {
      final rect = p.rect.shift(Offset(dx, 0));
      canvas
        ..save()
        ..clipRect(p.copies.length > 1 ? Offset.zero & size : p.face)
        ..clipRect(rect)
        ..translate(rect.left, rect.top);
      for (final e in z.design.elements) {
        if (e.visible) paintElement(canvas, e, frame, p.pxPerMm, imageOf: imageOf);
      }
      canvas.restore();
    }
  }
  final picture = recorder.endRecording();
  final image = await picture.toImage(size.width.toInt(), size.height.toInt());
  picture.dispose();
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mm_design_engine/mm_design_engine.dart' as engine;

import '../../../design_system/tokens.g.dart';
import '../data/creation_store.dart';
import 'creations_providers.dart';
import 'editor/element_painting.dart';

/// Vignette d'une création : la première zone qui contient des éléments, dessinée par le
/// même rendu que l'atelier. (Le placement sur la photo du produit arrive au lot 4.7.)
class CreationThumbnail extends StatelessWidget {
  const CreationThumbnail({super.key, required this.creation});
  final LocalCreation creation;

  @override
  Widget build(BuildContext context) => DocumentThumbnail(document: creation.document);
}

/// Vignette d'un document de création ou de modèle (ADR-003).
class DocumentThumbnail extends ConsumerWidget {
  const DocumentThumbnail({super.key, required this.document, this.background = MmColors.background});
  final Map<String, dynamic> document;
  final Color background;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final doc = parseDocument(document);
    final zone = doc == null || doc.zones.isEmpty
        ? null
        : doc.zones.firstWhere((z) => z.elements.isNotEmpty, orElse: () => doc.zones.first);
    final images = <String, ui.Image>{};
    if (zone != null) {
      for (final e in zone.elements.whereType<engine.ImageElement>()) {
        final img = ref.watch(localPreviewProvider(e.assetId)).value;
        if (img != null) images[e.assetId] = img;
      }
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(MmRadius.lg),
      child: ColoredBox(
        color: background,
        child: zone == null
            ? const Center(child: Icon(Icons.brush_outlined, color: MmColors.disabled))
            : CustomPaint(painter: _ThumbPainter(zone, images), child: const SizedBox.expand()),
      ),
    );
  }
}

class _ThumbPainter extends CustomPainter {
  _ThumbPainter(this.zone, this.images);
  final engine.ZoneDesign zone;
  final Map<String, ui.Image> images;

  @override
  void paint(Canvas canvas, Size size) {
    final frame = zone.frame;
    const pad = 8.0;
    final k = math.max(
      0.01,
      math.min((size.width - 2 * pad) / frame.widthMm, (size.height - 2 * pad) / frame.heightMm),
    );
    final w = frame.widthMm * k, h = frame.heightMm * k;
    final rect = Rect.fromLTWH((size.width - w) / 2, (size.height - h) / 2, w, h);
    canvas.drawRect(rect, Paint()..color = MmColors.tile);
    canvas
      ..save()
      ..clipRect(rect)
      ..translate(rect.left, rect.top);
    for (final e in zone.elements) {
      if (e.visible) paintElement(canvas, e, frame, k, imageOf: (id) => images[id]);
    }
    canvas.restore();
    canvas.drawRect(
      rect,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = MmColors.border,
    );
  }

  @override
  bool shouldRepaint(_ThumbPainter old) => old.zone != zone || old.images.length != images.length;
}

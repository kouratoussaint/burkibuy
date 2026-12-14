import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:mm_design_engine/mm_design_engine.dart' as engine;

import '../../../../design_system/components/mm_banner.dart';
import '../../../../design_system/components/mm_tile.dart';
import '../../../../design_system/tokens.g.dart';
import '../../data/zones_repository.dart' show cm;
import '../../domain/editor_palette.dart';
import 'design_editor_controller.dart';
import 'element_painting.dart';

/// Aperçu 2D de repli (Lot 07 §6 ; rapport de phase 1 : « un aperçu 2D de repli est
/// obligatoire »), ouvert par « Aperçu 3D » tant que le moteur 3D n'est pas choisi (J5).
///
/// Chaque zone est montrée comme elle sera imprimée : sur la couleur du support (couleur de
/// la variante choisie), découpée à la zone, sans repères ni poignées. La projection sur
/// les photos par face du produit viendra quand ces photos existeront (question A10).
class PreviewPage extends StatefulWidget {
  const PreviewPage({super.key, required this.controller, this.supportHex, this.supportName});

  final DesignEditorController controller;

  /// Couleur de la variante (« #1E3A8A ») ; absente : gris clair neutre.
  final String? supportHex;
  final String? supportName;

  @override
  State<PreviewPage> createState() => _PreviewPageState();
}

class _PreviewPageState extends State<PreviewPage> {
  late String _zoneId = widget.controller.zoneId;

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final text = Theme.of(context).textTheme;
    final zone = c.editor.document.zone(_zoneId)!;
    final editorZone = c.zones.firstWhere((z) => z.id == _zoneId);
    final support = widget.supportHex == null ? const Color(0xFFE5E7EB) : colorFromHex(widget.supportHex!);
    return Scaffold(
      appBar: AppBar(title: const Text('Aperçu')),
      body: ListView(
        padding: const EdgeInsets.all(MmSizes.pageGutter),
        children: [
          const MmBanner(
            kind: MmBannerKind.info,
            message:
                'Aperçu 2D : votre création telle qu\'elle sera imprimée. L\'aperçu 3D arrivera après le prototype.',
          ),
          const SizedBox(height: MmSpace.s4),
          if (c.zones.length > 1) ...[
            Wrap(
              spacing: MmSpace.s2,
              runSpacing: MmSpace.s2,
              children: [
                for (final z in c.zones)
                  ChoiceChip(
                    label: Text(z.label),
                    selected: z.id == _zoneId,
                    showCheckmark: false,
                    selectedColor: MmColors.primary,
                    onSelected: (_) => setState(() => _zoneId = z.id),
                  ),
              ],
            ),
            const SizedBox(height: MmSpace.s4),
          ],
          MmTile(
            children: [
              AspectRatio(
                aspectRatio: 1,
                child: Semantics(
                  label: 'Aperçu de la zone ${editorZone.label}',
                  child: CustomPaint(
                    painter: _SupportPainter(zone: zone, support: support, imageOf: c.imageOf),
                  ),
                ),
              ),
              const SizedBox(height: MmSpace.s3),
              Text(editorZone.label, style: text.titleSmall),
              Text(
                'Zone imprimable : ${cm(zone.widthMm)} × ${cm(zone.heightMm)}'
                '${widget.supportName == null ? '' : ' · support ${widget.supportName}'}',
                style: text.bodySmall?.copyWith(color: MmColors.inkMuted),
              ),
              if (zone.elements.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: MmSpace.s2),
                  child: Text('Cette zone est vide.', style: text.bodySmall),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SupportPainter extends CustomPainter {
  _SupportPainter({required this.zone, required this.support, required this.imageOf});
  final engine.ZoneDesign zone;
  final Color support;
  final ui.Image? Function(String) imageOf;

  @override
  void paint(Canvas canvas, Size size) {
    // Le support (couleur de la variante) déborde de 15 % autour de la zone.
    final frame = zone.frame;
    final k = math.min(size.width / (frame.widthMm * 1.3), size.height / (frame.heightMm * 1.3));
    final w = frame.widthMm * k, h = frame.heightMm * k;
    final rect = Rect.fromCenter(center: size.center(Offset.zero), width: w, height: h);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(MmRadius.lg)),
      Paint()..color = support,
    );
    canvas
      ..save()
      ..clipRect(rect)
      ..translate(rect.left, rect.top);
    for (final e in zone.elements) {
      if (e.visible) paintElement(canvas, e, frame, k, imageOf: imageOf);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SupportPainter old) => old.zone != zone || old.support != support;
}

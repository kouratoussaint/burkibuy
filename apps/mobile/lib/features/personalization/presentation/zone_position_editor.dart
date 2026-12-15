import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../design_system/tokens.g.dart';
import '../data/models_3d.dart';
import '../data/zones_repository.dart';

typedef PreviewBox = ({double x, double y, double w, double h});

/// Position de la zone sur sa face, en fractions de la face du modèle 3D (lot 5.6).
/// Enregistrée dans preview_box : {x, y} = coin haut gauche, {w, h} = taille, 0..1.
/// La zone reste entièrement sur la face (sauf face « tour complet » : mug, gourde).
PreviewBox boxAt(Model3dFace face, double widthMm, double heightMm, Offset center) {
  final w = math.min(1.0, widthMm / face.mm.width);
  final h = math.min(1.0, heightMm / face.mm.height);
  final cx = face.wrap ? center.dx.clamp(0.0, 1.0) : center.dx.clamp(w / 2, 1 - w / 2);
  final cy = center.dy.clamp(h / 2, 1 - h / 2);
  double r(double v) => (v * 10000).roundToDouble() / 10000;
  return (
    x: r((cx - w / 2).clamp(0.0, 1.0)),
    y: r((cy - h / 2).clamp(0.0, 1.0)),
    w: r(math.max(w, 0.0001)),
    h: r(math.max(h, 0.0001)),
  );
}

Offset centerOf(PreviewBox box) => Offset(box.x + box.w / 2, box.y + box.h / 2);

/// Réglage de la position : aperçu à l'échelle de la face (glisser la zone au doigt) et deux
/// curseurs. Sans modèle 3D pour le produit, rien à régler : la zone suit la position par défaut.
class ZonePositionEditor extends StatelessWidget {
  const ZonePositionEditor({
    super.key,
    required this.model,
    required this.face,
    required this.widthMm,
    required this.heightMm,
    required this.value,
    required this.onChanged,
  });

  final Model3d? model;
  final SupportFace face;
  final double? widthMm;
  final double? heightMm;

  /// Position enregistrée ; null : position par défaut du modèle.
  final PreviewBox? value;
  final ValueChanged<PreviewBox?> onChanged;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = text.bodySmall?.copyWith(color: MmColors.inkMuted);
    final m = model;
    final w = widthMm, h = heightMm;
    if (m == null) {
      return Text(
        'Choisissez d\'abord un modèle 3D pour ce produit (tuile « Aperçu 3D ») : la zone se place sur sa face.',
        style: muted,
      );
    }
    if (w == null || h == null || w <= 0 || h <= 0) {
      return Text('Saisissez d\'abord les dimensions de la zone.', style: muted);
    }
    final f = m.faceFor(face);
    final center = value == null ? f.center : centerOf(value!);
    final box = boxAt(f, w, h, center);
    void move(Offset c) => onChanged(boxAt(f, w, h, c));
    String pct(double v) => '${(v * 100).round()} %';
    final faceLabel = m.faces.containsKey(face.name) ? face.label : '${face.label} (face principale du modèle)';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('$faceLabel · ${m.label} · ${cm(f.mm.width)} × ${cm(f.mm.height)}', style: muted),
        const SizedBox(height: MmSpace.s2),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 280, maxHeight: 280),
            child: AspectRatio(
              aspectRatio: f.mm.width / f.mm.height,
              child: LayoutBuilder(
                builder: (context, c) {
                  Offset toFace(Offset local) => Offset(local.dx / c.maxWidth, local.dy / c.maxHeight);
                  return Semantics(
                    label: 'Position de la zone : ${pct(center.dx)} horizontal, ${pct(center.dy)} vertical',
                    child: GestureDetector(
                      key: const Key('zone-position-face'),
                      onPanUpdate: (d) => move(toFace(d.localPosition)),
                      onTapDown: (d) => move(toFace(d.localPosition)),
                      child: CustomPaint(
                        painter: _FacePainter(box: box, defaultCenter: f.center, wrap: f.wrap),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
        const SizedBox(height: MmSpace.s2),
        _Slider(label: 'Horizontal', value: center.dx, onChanged: (v) => move(Offset(v, center.dy))),
        _Slider(label: 'Vertical', value: center.dy, onChanged: (v) => move(Offset(center.dx, v))),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: value == null ? null : () => onChanged(null),
            child: const Text('Position par défaut du modèle'),
          ),
        ),
      ],
    );
  }
}

class _Slider extends StatelessWidget {
  const _Slider({required this.label, required this.value, required this.onChanged});

  final String label;
  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(width: 96, child: Text(label, style: Theme.of(context).textTheme.bodySmall)),
        Expanded(
          child: Slider(
            value: value.clamp(0.0, 1.0),
            activeColor: MmColors.primary,
            semanticFormatterCallback: (v) => '${(v * 100).round()} %',
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}

class _FacePainter extends CustomPainter {
  _FacePainter({required this.box, required this.defaultCenter, required this.wrap});

  final PreviewBox box;
  final Offset defaultCenter;
  final bool wrap;

  @override
  void paint(Canvas canvas, Size size) {
    final face = Offset.zero & size;
    canvas.drawRRect(
      RRect.fromRectAndRadius(face, const Radius.circular(MmRadius.md)),
      Paint()..color = MmColors.fieldOnTile,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(face.deflate(0.5), const Radius.circular(MmRadius.md)),
      Paint()
        ..color = MmColors.border
        ..style = PaintingStyle.stroke,
    );
    // Centre par défaut du modèle : petite croix.
    final d = Offset(defaultCenter.dx * size.width, defaultCenter.dy * size.height);
    final cross = Paint()
      ..color = MmColors.inkMuted
      ..strokeWidth = 1;
    canvas
      ..drawLine(d - const Offset(6, 0), d + const Offset(6, 0), cross)
      ..drawLine(d - const Offset(0, 6), d + const Offset(0, 6), cross);
    final zone = Rect.fromLTWH(box.x * size.width, box.y * size.height, box.w * size.width, box.h * size.height);
    for (final dx in wrap ? [-size.width, 0.0, size.width] : [0.0]) {
      final r = zone.shift(Offset(dx, 0));
      canvas
        ..save()
        ..clipRect(face)
        ..drawRect(r, Paint()..color = MmColors.primary.withValues(alpha: 0.25))
        ..drawRect(
          r,
          Paint()
            ..color = MmColors.primary
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        )
        ..restore();
    }
  }

  @override
  bool shouldRepaint(_FacePainter old) => old.box != box || old.defaultCenter != defaultCenter;
}

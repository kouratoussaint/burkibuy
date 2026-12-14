import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:mm_design_engine/mm_design_engine.dart' as engine;

import '../../../../design_system/tokens.g.dart';
import 'design_editor_controller.dart';
import 'element_painting.dart';

/// Distance (px) entre le haut de la boîte et la poignée de rotation.
const _rotateHandleGap = 28.0;

/// Rayon (px) de détection d'une poignée : au moins une cible tactile de 48 px.
const _handleHitRadius = 24.0;

/// Canevas de l'éditeur (maquette « Mon design ») : fond quadrillé, zone imprimable en
/// pointillés, marge de sécurité, éléments, repères d'aimantation, sélection avec poignées
/// (coins : taille, rond du haut : rotation). Un doigt déplace, deux doigts agrandissent et
/// tournent. La partie d'un élément hors de la zone est voilée : elle ne serait pas imprimée.
class DesignCanvas extends StatefulWidget {
  const DesignCanvas({super.key, required this.controller, required this.onRefused});

  final DesignEditorController controller;

  /// Motif d'un refus du moteur (élément verrouillé…), affiché par l'écran.
  final ValueChanged<String> onRefused;

  @override
  State<DesignCanvas> createState() => _DesignCanvasState();
}

/// Placement de la zone dans le canevas : [k] pixels par millimètre, [origin] = coin haut-gauche.
class CanvasLayout {
  const CanvasLayout(this.k, this.origin);
  final double k;
  final Offset origin;

  static CanvasLayout fit(Size size, engine.ZoneFrame frame, {double padding = 24}) {
    final k = math.max(
      0.01,
      math.min((size.width - 2 * padding) / frame.widthMm, (size.height - 2 * padding) / frame.heightMm),
    );
    final origin = Offset((size.width - frame.widthMm * k) / 2, (size.height - frame.heightMm * k) / 2);
    return CanvasLayout(k, origin);
  }

  engine.Vec toMm(Offset p) => engine.Vec((p.dx - origin.dx) / k, (p.dy - origin.dy) / k);
  Offset toPx(engine.Vec mm) => Offset(origin.dx + mm.x * k, origin.dy + mm.y * k);
}

/// Poignées de la sélection, en pixels du canevas.
({List<Offset> corners, Offset rotate, Offset topCenter, Offset center}) selectionHandles(
  engine.Box box,
  engine.ZoneFrame frame,
  CanvasLayout layout,
) {
  final corners = [for (final c in frame.cornersMm(box)) layout.toPx(c)];
  final center = layout.toPx(engine.Vec(frame.toMmX(box.x), frame.toMmY(box.y)));
  final topCenter = Offset.lerp(corners[0], corners[1], 0.5)!;
  final a = box.rotation * math.pi / 180;
  // Vers le « haut » de l'élément tourné.
  final up = Offset(math.sin(a), -math.cos(a));
  return (corners: corners, rotate: topCenter + up * _rotateHandleGap, topCenter: topCenter, center: center);
}

class _DesignCanvasState extends State<DesignCanvas> {
  CanvasLayout? _layout;
  GestureMode? _mode;
  Offset _startFocal = Offset.zero;
  Offset _center = Offset.zero;
  bool _refusedShown = false;

  DesignEditorController get c => widget.controller;

  void _guard(void Function() op) {
    try {
      op();
    } on engine.EditRefused catch (e) {
      _mode = null;
      if (!_refusedShown) widget.onRefused(e.message);
      _refusedShown = true;
    }
  }

  GestureMode? _handleAt(Offset p) {
    final e = c.selected;
    final layout = _layout;
    if (e == null || layout == null || !e.canEdit) return null;
    final h = selectionHandles(e.box, c.frame, layout);
    if ((h.rotate - p).distance <= _handleHitRadius) return GestureMode.rotate;
    if (h.corners.any((corner) => (corner - p).distance <= _handleHitRadius)) return GestureMode.resize;
    return null;
  }

  void _onStart(ScaleStartDetails d) {
    final layout = _layout;
    if (layout == null) return;
    _refusedShown = false;
    _startFocal = d.localFocalPoint;
    if (d.pointerCount >= 2) {
      if (c.selected == null) return;
      _mode = GestureMode.pinch;
    } else {
      _mode = _handleAt(d.localFocalPoint);
      if (_mode == null) {
        final hit = c.hitTest(layout.toMm(d.localFocalPoint), toleranceMm: 6 / layout.k);
        c.select(hit?.id);
        if (hit == null) return;
        _mode = GestureMode.move;
      }
    }
    final e = c.selected!;
    _center = layout.toPx(engine.Vec(c.frame.toMmX(e.box.x), c.frame.toMmY(e.box.y)));
    _guard(() => c.beginGesture(_mode!));
  }

  void _onUpdate(ScaleUpdateDetails d) {
    final layout = _layout;
    final mode = _mode;
    if (layout == null || mode == null) return;
    _guard(() {
      switch (mode) {
        case GestureMode.move:
          final delta = d.localFocalPoint - _startFocal;
          c.dragBy(delta.dx / layout.k, delta.dy / layout.k);
        case GestureMode.pinch:
          c.transformBy(factor: d.scale, rotationDeg: d.rotation * 180 / math.pi);
        case GestureMode.resize:
          final start = (_startFocal - _center).distance;
          if (start < 1) return;
          c.transformBy(factor: (d.localFocalPoint - _center).distance / start);
        case GestureMode.rotate:
          final a0 = (_startFocal - _center).direction, a1 = (d.localFocalPoint - _center).direction;
          c.transformBy(rotationDeg: (a1 - a0) * 180 / math.pi);
      }
    });
  }

  void _onEnd(ScaleEndDetails _) {
    _mode = null;
    c.endGesture();
  }

  void _onTapUp(TapUpDetails d) {
    final layout = _layout;
    if (layout == null || _handleAt(d.localPosition) != null) return;
    c.select(c.hitTest(layout.toMm(d.localPosition), toleranceMm: 6 / layout.k)?.id);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        return ListenableBuilder(
          listenable: c,
          builder: (context, _) {
            final layout = _layout = CanvasLayout.fit(size, c.frame);
            final zone = c.zone;
            return Semantics(
              label:
                  'Zone ${c.currentZone.label}, ${_cm(zone.widthMm)} sur ${_cm(zone.heightMm)}, '
                  '${zone.elements.length} élément${zone.elements.length > 1 ? 's' : ''}',
              child: GestureDetector(
                key: const Key('design-canvas'),
                behavior: HitTestBehavior.opaque,
                onTapUp: _onTapUp,
                onScaleStart: _onStart,
                onScaleUpdate: _onUpdate,
                onScaleEnd: _onEnd,
                child: CustomPaint(
                  size: size,
                  painter: _CanvasPainter(
                    zone: zone,
                    layout: layout,
                    selected: c.selected,
                    guides: c.guides,
                    issues: c.issues,
                    imageOf: c.imageOf,
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

String _cm(double mm) {
  final v = mm / 10;
  return '${(v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1)).replaceAll('.', ',')} cm';
}

class _CanvasPainter extends CustomPainter {
  _CanvasPainter({
    required this.zone,
    required this.layout,
    required this.selected,
    required this.guides,
    required this.issues,
    required this.imageOf,
  });

  final ui.Image? Function(String assetId) imageOf;
  final engine.ZoneDesign zone;
  final CanvasLayout layout;
  final engine.DesignElement? selected;
  final Set<engine.Guide> guides;
  final List<engine.ZoneIssue> issues;

  @override
  void paint(Canvas canvas, Size size) {
    final frame = zone.frame;
    final k = layout.k;
    final zoneRect = layout.origin & Size(frame.widthMm * k, frame.heightMm * k);

    // Fond quadrillé (maquette), puis zone imprimable blanche.
    canvas.drawRect(Offset.zero & size, Paint()..color = MmColors.background);
    final check = Paint()..color = const Color(0xFFF0F1F4);
    const sq = 12.0;
    for (var y = 0.0; y < size.height; y += sq) {
      for (var x = ((y / sq).round().isOdd ? sq : 0.0); x < size.width; x += 2 * sq) {
        canvas.drawRect(Rect.fromLTWH(x, y, sq, sq), check);
      }
    }
    canvas.drawShadow(Path()..addRect(zoneRect), const Color(0x33111827), 2, false);
    canvas.drawRect(zoneRect, Paint()..color = MmColors.tile);

    // Éléments, dans l'ordre des calques.
    canvas
      ..save()
      ..translate(layout.origin.dx, layout.origin.dy);
    for (final e in zone.elements) {
      if (e.visible) paintElement(canvas, e, frame, k, imageOf: imageOf);
    }
    canvas.restore();

    // Voile hors zone : ce qui dépasse ne sera pas imprimé.
    canvas.drawPath(
      Path.combine(ui.PathOperation.difference, Path()..addRect(Offset.zero & size), Path()..addRect(zoneRect)),
      Paint()..color = MmColors.background.withValues(alpha: 0.78),
    );

    // Limites : zone (gris) et marge de sécurité (orange léger).
    _dashed(canvas, Path()..addRect(zoneRect), Paint()..color = MmColors.disabled, 1.2);
    if (frame.safeMarginMm > 0) {
      final m = frame.safeMarginMm * k;
      _dashed(
        canvas,
        Path()..addRect(zoneRect.deflate(m)),
        Paint()..color = MmColors.primary.withValues(alpha: 0.45),
        1,
        dash: 4,
        gap: 4,
      );
    }

    // Repères atteints par l'aimantation.
    final guide = Paint()
      ..color = MmColors.primary
      ..strokeWidth = 1.2;
    final safe = frame.safeAreaMm;
    for (final g in guides) {
      switch (g) {
        case engine.Guide.centerVertical:
          canvas.drawLine(zoneRect.topCenter, zoneRect.bottomCenter, guide);
        case engine.Guide.centerHorizontal:
          canvas.drawLine(zoneRect.centerLeft, zoneRect.centerRight, guide);
        case engine.Guide.safeLeft || engine.Guide.safeRight:
          final x = layout.origin.dx + (g == engine.Guide.safeLeft ? safe.left : safe.right) * k;
          canvas.drawLine(Offset(x, zoneRect.top), Offset(x, zoneRect.bottom), guide);
        case engine.Guide.safeTop || engine.Guide.safeBottom:
          final y = layout.origin.dy + (g == engine.Guide.safeTop ? safe.top : safe.bottom) * k;
          canvas.drawLine(Offset(zoneRect.left, y), Offset(zoneRect.right, y), guide);
      }
    }

    // Contours des éléments à vérifier (rouge : coupé à l'impression ; orange : près du bord).
    for (final issue in issues) {
      final e = zone.elements.where((x) => x.id == issue.elementId).firstOrNull;
      if (e == null || e.id == selected?.id) continue;
      final color = issue.severity == engine.IssueSeverity.error ? MmColors.error : MmColors.warning;
      _dashed(canvas, _outline(e.box, frame), Paint()..color = color, 1.5);
    }

    final s = selected;
    if (s != null) {
      final h = selectionHandles(s.box, frame, layout);
      final issue = issues.where((i) => i.elementId == s.id).firstOrNull;
      final color = !s.canEdit
          ? MmColors.inkMuted
          : issue == null
          ? MmColors.primary
          : issue.severity == engine.IssueSeverity.error
          ? MmColors.error
          : MmColors.warning;
      _dashed(canvas, _outline(s.box, frame), Paint()..color = color, 1.5, dash: 5, gap: 3);
      if (s.canEdit) {
        final stroke = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = color;
        final fill = Paint()..color = MmColors.tile;
        canvas.drawLine(h.topCenter, h.rotate, stroke..strokeWidth = 1.5);
        for (final p in [...h.corners, h.rotate]) {
          canvas
            ..drawCircle(p, 7, fill)
            ..drawCircle(p, 7, stroke..strokeWidth = 2);
        }
        // Flèche circulaire dans la poignée de rotation.
        canvas.drawArc(
          Rect.fromCircle(center: h.rotate, radius: 3.5),
          -math.pi / 2,
          1.5 * math.pi,
          false,
          stroke..strokeWidth = 1.4,
        );
      }
    }
  }

  Path _outline(engine.Box box, engine.ZoneFrame frame) {
    final pts = [for (final c in frame.cornersMm(box)) layout.toPx(c)];
    return Path()..addPolygon(pts, true);
  }

  void _dashed(Canvas canvas, Path path, Paint paint, double width, {double dash = 6, double gap = 4}) {
    paint
      ..style = PaintingStyle.stroke
      ..strokeWidth = width;
    for (final metric in path.computeMetrics()) {
      var d = 0.0;
      while (d < metric.length) {
        canvas.drawPath(metric.extractPath(d, math.min(d + dash, metric.length)), paint);
        d += dash + gap;
      }
    }
  }

  @override
  bool shouldRepaint(_CanvasPainter old) => true;
}

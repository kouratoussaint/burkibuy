import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:mm_design_engine/mm_design_engine.dart' as engine;

import '../../../../design_system/components/mm_button.dart';
import '../../../../design_system/tokens.g.dart';

/// Recadrage d'une image (Lot 07 §4) : la partie gardée est encadrée, le reste voilé.
/// Glisser un coin redimensionne, glisser l'intérieur déplace. Le recadrage est stocké
/// normalisé (0..1) : l'original n'est jamais modifié.
/// [original] : dimensions de l'original (affichage des pixels gardés).
Future<engine.CropRect?> showCropSheet(
  BuildContext context,
  ui.Image image,
  engine.CropRect initial, {
  required engine.AssetSize original,
}) => showModalBottomSheet<engine.CropRect>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  enableDrag: false,
  backgroundColor: MmColors.tile,
  constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.9),
  builder: (_) => _CropSheet(image: image, initial: initial, original: original),
);

/// Plus petit côté gardé : 10 % de l'image.
const _minSide = 0.1;

class _CropSheet extends StatefulWidget {
  const _CropSheet({required this.image, required this.initial, required this.original});
  final ui.Image image;
  final engine.AssetSize original;
  final engine.CropRect initial;

  @override
  State<_CropSheet> createState() => _CropSheetState();
}

enum _Drag { move, topLeft, topRight, bottomRight, bottomLeft }

class _CropSheetState extends State<_CropSheet> {
  late engine.CropRect _crop = widget.initial;
  _Drag? _drag;
  Rect _display = Rect.zero;

  double get _iw => widget.image.width.toDouble();
  double get _ih => widget.image.height.toDouble();

  Rect _cropPx() => Rect.fromLTWH(
    _display.left + _crop.x * _display.width,
    _display.top + _crop.y * _display.height,
    _crop.w * _display.width,
    _crop.h * _display.height,
  );

  void _onStart(DragStartDetails d) {
    final r = _cropPx();
    final p = d.localPosition;
    const hit = 28.0;
    final corners = {
      _Drag.topLeft: r.topLeft,
      _Drag.topRight: r.topRight,
      _Drag.bottomRight: r.bottomRight,
      _Drag.bottomLeft: r.bottomLeft,
    };
    for (final MapEntry(:key, :value) in corners.entries) {
      if ((value - p).distance <= hit) {
        _drag = key;
        return;
      }
    }
    _drag = r.contains(p) ? _Drag.move : null;
  }

  void _onUpdate(DragUpdateDetails d) {
    final drag = _drag;
    if (drag == null || _display.isEmpty) return;
    final dx = d.delta.dx / _display.width, dy = d.delta.dy / _display.height;
    var l = _crop.x, t = _crop.y, r = _crop.x + _crop.w, b = _crop.y + _crop.h;
    switch (drag) {
      case _Drag.move:
        final mx = dx.clamp(-l, 1 - r), my = dy.clamp(-t, 1 - b);
        l += mx;
        r += mx;
        t += my;
        b += my;
      case _Drag.topLeft:
        l = (l + dx).clamp(0, r - _minSide);
        t = (t + dy).clamp(0, b - _minSide);
      case _Drag.topRight:
        r = (r + dx).clamp(l + _minSide, 1);
        t = (t + dy).clamp(0, b - _minSide);
      case _Drag.bottomRight:
        r = (r + dx).clamp(l + _minSide, 1);
        b = (b + dy).clamp(t + _minSide, 1);
      case _Drag.bottomLeft:
        l = (l + dx).clamp(0, r - _minSide);
        b = (b + dy).clamp(t + _minSide, 1);
    }
    setState(() => _crop = engine.CropRect(x: l, y: t, w: r - l, h: b - t));
  }

  void _square() {
    final side = math.min(_iw, _ih);
    final w = side / _iw, h = side / _ih;
    setState(() => _crop = engine.CropRect(x: (1 - w) / 2, y: (1 - h) / 2, w: w, h: h));
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final keptW = (_crop.w * widget.original.widthPx).round(), keptH = (_crop.h * widget.original.heightPx).round();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(MmSizes.pageGutter, 0, MmSizes.pageGutter, MmSpace.s2),
          child: Text('Recadrer l\'image', style: text.titleMedium),
        ),
        Flexible(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: MmSizes.pageGutter),
            child: LayoutBuilder(
              builder: (context, c) {
                final size = Size(c.maxWidth, math.min(c.maxHeight, MediaQuery.sizeOf(context).height * 0.55));
                final scale = math.min(size.width / _iw, size.height / _ih);
                final w = _iw * scale, h = _ih * scale;
                _display = Rect.fromLTWH((size.width - w) / 2, (size.height - h) / 2, w, h);
                return Semantics(
                  label: 'Zone de recadrage. Glissez un coin pour redimensionner, l\'intérieur pour déplacer.',
                  child: GestureDetector(
                    key: const Key('crop-area'),
                    onPanStart: _onStart,
                    onPanUpdate: _onUpdate,
                    onPanEnd: (_) => _drag = null,
                    child: CustomPaint(
                      size: size,
                      painter: _CropPainter(image: widget.image, display: _display, crop: _cropPx()),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(MmSizes.pageGutter, MmSpace.s3, MmSizes.pageGutter, 0),
          child: Wrap(
            spacing: MmSpace.s2,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ActionChip(label: const Text('Carré'), onPressed: _square),
              ActionChip(
                label: const Text('Toute l\'image'),
                onPressed: () => setState(() => _crop = const engine.CropRect()),
              ),
              Text('Partie gardée : $keptW × $keptH px', style: text.bodySmall),
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(MmSizes.pageGutter, MmSpace.s3, MmSizes.pageGutter, MmSpace.s3),
            child: Row(
              children: [
                Expanded(
                  child: MmButton(
                    label: 'Annuler',
                    variant: MmButtonVariant.secondary,
                    onPressed: () => Navigator.pop(context),
                  ),
                ),
                const SizedBox(width: MmSpace.s3),
                Expanded(
                  child: MmButton(label: 'Appliquer', onPressed: () => Navigator.pop(context, _crop)),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _CropPainter extends CustomPainter {
  _CropPainter({required this.image, required this.display, required this.crop});
  final ui.Image image;
  final Rect display;
  final Rect crop;

  @override
  void paint(Canvas canvas, Size size) {
    // Damier sous l'image : la transparence reste visible.
    final check = Paint()..color = const Color(0xFFE5E7EB);
    const sq = 10.0;
    canvas
      ..save()
      ..clipRect(display);
    for (var y = display.top; y < display.bottom; y += sq) {
      final odd = ((y - display.top) / sq).round().isOdd;
      for (var x = display.left + (odd ? sq : 0); x < display.right; x += 2 * sq) {
        canvas.drawRect(Rect.fromLTWH(x, y, sq, sq), check);
      }
    }
    canvas.restore();
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      display,
      Paint()..filterQuality = FilterQuality.medium,
    );
    canvas.drawPath(
      Path.combine(ui.PathOperation.difference, Path()..addRect(display), Path()..addRect(crop)),
      Paint()..color = const Color(0xA6111827),
    );
    final border = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = MmColors.primary;
    canvas.drawRect(crop, border);
    // Tiers (aide au cadrage).
    final thin = Paint()
      ..color = MmColors.tile.withValues(alpha: 0.6)
      ..strokeWidth = 0.8;
    for (var i = 1; i < 3; i++) {
      final x = crop.left + crop.width * i / 3, y = crop.top + crop.height * i / 3;
      canvas
        ..drawLine(Offset(x, crop.top), Offset(x, crop.bottom), thin)
        ..drawLine(Offset(crop.left, y), Offset(crop.right, y), thin);
    }
    final fill = Paint()..color = MmColors.tile;
    for (final p in [crop.topLeft, crop.topRight, crop.bottomRight, crop.bottomLeft]) {
      canvas
        ..drawCircle(p, 8, fill)
        ..drawCircle(p, 8, border);
    }
  }

  @override
  bool shouldRepaint(_CropPainter old) => old.crop != crop || old.display != display || old.image != image;
}

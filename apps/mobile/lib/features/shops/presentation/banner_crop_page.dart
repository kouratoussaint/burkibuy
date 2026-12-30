import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/tokens.g.dart';
import '../shops.dart';
import 'shop_widgets.dart';

/// Largeur envoyée : nette sur un grand écran, légère sur un réseau mobile.
const _outWidth = 1200;

/// Partie gardée de l'image, en fractions (0 à 1), trois fois plus large que haute.
Rect bannerCrop(double width, double height, double zoom, Offset center) {
  final w = math.min(1.0, 3 * height / width) / zoom;
  final h = w * width / 3 / height;
  return Rect.fromLTWH((center.dx - w / 2).clamp(0.0, 1 - w), (center.dy - h / 2).clamp(0.0, 1 - h), w, h);
}

/// À lancer hors du fil d'affichage : orientation appliquée, recadrée, 1200 px, JPEG.
Uint8List cropBanner((Uint8List bytes, double x, double y, double w, double h) a) {
  final (bytes, x, y, w, h) = a;
  final decoded = img.decodeImage(bytes);
  if (decoded == null) throw const FormatException('Image illisible.');
  final src = img.bakeOrientation(decoded);
  var out = img.copyCrop(
    src,
    x: (x * src.width).round(),
    y: (y * src.height).round(),
    width: math.max(1, (w * src.width).round()),
    height: math.max(1, (h * src.height).round()),
  );
  if (out.width > _outWidth) {
    out = img.copyResize(out, width: _outWidth, height: _outWidth ~/ 3, interpolation: img.Interpolation.average);
  }
  // Un PNG transparent deviendrait noir en JPEG.
  if (out.hasAlpha) {
    out = img.compositeImage(img.Image(width: out.width, height: out.height)..clear(img.ColorRgb8(255, 255, 255)), out);
  }
  return Uint8List.fromList(img.encodeJpg(out, quality: 85));
}

/// Recadrer la bannière (maquette B5-8, B97) : l'image glisse sous un cadre fixe ; aperçu avant de valider.
class BannerCropPage extends StatefulWidget {
  const BannerCropPage({super.key, required this.photo, required this.image, required this.name, this.logoPath});

  final PickedPhoto photo;
  final ui.Image image;
  final String name;
  final String? logoPath;

  /// null : annulé, ou image illisible (la personne est prévenue).
  static Future<PickedPhoto?> open(
    BuildContext context,
    PickedPhoto photo, {
    required String name,
    String? logoPath,
  }) async {
    final ui.Image image;
    try {
      image = (await (await ui.instantiateImageCodec(photo.bytes)).getNextFrame()).image;
    } catch (_) {
      if (context.mounted) {
        MmToast.show(context, 'Cette image ne s’ouvre pas. Choisissez-en une autre.', kind: MmBannerKind.error);
      }
      return null;
    }
    if (!context.mounted) return null;
    return Navigator.of(context).push<PickedPhoto>(
      MaterialPageRoute(
        builder: (_) => BannerCropPage(photo: photo, image: image, name: name, logoPath: logoPath),
      ),
    );
  }

  @override
  State<BannerCropPage> createState() => _BannerCropPageState();
}

class _BannerCropPageState extends State<BannerCropPage> {
  static const _maxZoom = 4.0;
  double _zoom = 1;
  double _startZoom = 1;
  Offset _center = const Offset(.5, .5);
  bool _busy = false;

  double get _w => widget.image.width.toDouble();
  double get _h => widget.image.height.toDouble();
  Rect get _crop => bannerCrop(_w, _h, _zoom, _center);

  void _setZoom(double z) => setState(() {
    _zoom = z.clamp(1, _maxZoom);
    _center = _crop.center;
  });

  Future<void> _done() async {
    setState(() => _busy = true);
    try {
      final c = _crop;
      final bytes = await compute(cropBanner, (widget.photo.bytes, c.left, c.top, c.width, c.height));
      if (mounted) Navigator.pop(context, PickedPhoto(bytes, 'jpg'));
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      MmToast.show(
        context,
        'Cette image ne peut pas être recadrée. Choisissez-en une autre.',
        kind: MmBannerKind.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Recadrer la bannière')),
    body: ListView(
      children: [
        LayoutBuilder(
          builder: (context, c) {
            final frame = c.maxWidth - 32;
            return Semantics(
              label: 'Image à placer. Glissez pour la déplacer, écartez deux doigts pour agrandir.',
              child: GestureDetector(
                key: const ValueKey('banner-area'),
                onScaleStart: (_) => _startZoom = _zoom,
                onScaleUpdate: (d) => setState(() {
                  _zoom = (_startZoom * d.scale).clamp(1, _maxZoom);
                  final k = _crop;
                  _center -= Offset(
                    d.focalPointDelta.dx * k.width / frame,
                    d.focalPointDelta.dy * k.height / (frame / 3),
                  );
                  _center = _crop.center;
                }),
                child: ClipRect(
                  child: CustomPaint(
                    size: Size(c.maxWidth, frame / 3 + 160),
                    painter: _CropPainter(widget.image, _crop, frame),
                  ),
                ),
              ),
            );
          },
        ),
        Padding(
          padding: const EdgeInsets.all(MmSizes.pageGutter),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: MmSpace.s3,
            children: [
              Row(
                children: [
                  IconButton.outlined(
                    tooltip: 'Réduire',
                    icon: const Icon(Icons.remove),
                    onPressed: () => _setZoom(_zoom - .25),
                  ),
                  Expanded(
                    child: Slider(
                      key: const ValueKey('banner-zoom'),
                      value: _zoom,
                      min: 1,
                      max: _maxZoom,
                      activeColor: MmColors.primary,
                      semanticFormatterCallback: (v) => 'Agrandie ${(v * 100).round()} %',
                      onChanged: _setZoom,
                    ),
                  ),
                  IconButton.outlined(
                    tooltip: 'Agrandir',
                    icon: const Icon(Icons.add),
                    onPressed: () => _setZoom(_zoom + .25),
                  ),
                ],
              ),
              const Text(
                'Glissez l’image pour la placer. Gardez le texte et les produits au milieu : '
                'sur un ordinateur, le haut et le bas sont coupés.',
                style: TextStyle(fontSize: 13, color: MmColors.inkMuted),
              ),
              MmTile(
                title: 'Aperçu dans la boutique',
                children: [
                  AspectRatio(
                    aspectRatio: 3,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(MmRadius.lg),
                      child: CustomPaint(painter: _PreviewPainter(widget.image, _crop)),
                    ),
                  ),
                  Row(
                    children: [
                      ShopLogo(name: widget.name, path: widget.logoPath, size: 40),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          widget.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontFamily: MmFonts.heading, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    ),
    bottomNavigationBar: MmActionBar(
      children: [
        MmButton(key: const ValueKey('banner-use'), label: 'Utiliser cette bannière', loading: _busy, onPressed: _done),
      ],
    ),
  );
}

Rect _source(ui.Image i, Rect crop) =>
    Rect.fromLTWH(crop.left * i.width, crop.top * i.height, crop.width * i.width, crop.height * i.height);

class _CropPainter extends CustomPainter {
  _CropPainter(this.image, this.crop, this.frame);

  final ui.Image image;
  final Rect crop;
  final double frame;

  @override
  void paint(Canvas canvas, Size size) {
    final box = Rect.fromLTWH(16, (size.height - frame / 3) / 2, frame, frame / 3);
    canvas.drawRect(Offset.zero & size, Paint()..color = MmColors.navDark);
    // Toute l'image, à l'échelle du cadre, voilée en dehors.
    final w = box.width / crop.width, h = box.height / crop.height;
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      Rect.fromLTWH(box.left - crop.left * w, box.top - crop.top * h, w, h),
      Paint()..filterQuality = FilterQuality.medium,
    );
    final hole = RRect.fromRectAndRadius(box, const Radius.circular(MmRadius.lg));
    canvas
      ..drawPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(Offset.zero & size)
          ..addRRect(hole),
        Paint()..color = const Color(0xA6111827),
      )
      ..drawRRect(
        hole,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = MmColors.tile,
      );
  }

  @override
  bool shouldRepaint(_CropPainter old) => old.crop != crop || old.frame != frame || old.image != image;
}

class _PreviewPainter extends CustomPainter {
  _PreviewPainter(this.image, this.crop);

  final ui.Image image;
  final Rect crop;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawImageRect(
    image,
    _source(image, crop),
    Offset.zero & size,
    Paint()..filterQuality = FilterQuality.medium,
  );

  @override
  bool shouldRepaint(_PreviewPainter old) => old.crop != crop || old.image != image;
}

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mm_design_engine/mm_design_engine.dart' as engine;

import '../../../pricing/presentation/quote_widgets.dart';
import '../../../../design_system/components/mm_banner.dart';
import '../../../../design_system/components/mm_tile.dart';
import '../../../../design_system/tokens.g.dart';
import '../../data/models_3d.dart';
import '../../data/zones_repository.dart' show cm;
import '../../domain/editor_palette.dart';
import '../preview/model_3d_providers.dart';
import '../preview/model_texture.dart';
import 'design_editor_controller.dart';
import 'element_painting.dart';

/// Aperçu de la création, ouvert par « Aperçu 3D » (ADR-004 : model_viewer_plus).
///
/// Si l'article a un modèle 3D (choisi par l'admin, lot 5.4), la création est posée sur le
/// modèle, sur la couleur de la variante, et l'article se tourne au doigt. Sinon, ou si la 3D
/// ne s'affiche pas sur ce téléphone, l'aperçu 2D de repli montre chaque zone telle qu'elle sera
/// imprimée (Lot 07 §6 : repli obligatoire). On peut toujours passer de l'un à l'autre.
class PreviewPage extends ConsumerStatefulWidget {
  const PreviewPage({
    super.key,
    required this.controller,
    this.supportHex,
    this.supportName,
    this.creationId,
    this.beforeQuote,
    this.onAddToCart,
  });

  final DesignEditorController controller;

  /// Création synchronisée (absente pour un modèle en cours d'édition) : affiche son prix estimé.
  final String? creationId;
  final Future<void> Function()? beforeQuote;
  final Future<void> Function(int quantity)? onAddToCart;

  /// Couleur de la variante (« #1E3A8A ») ; absente : gris clair neutre.
  final String? supportHex;
  final String? supportName;

  @override
  ConsumerState<PreviewPage> createState() => _PreviewPageState();
}

enum _Mode { view3d, view2d }

class _PreviewPageState extends ConsumerState<PreviewPage> {
  late String _zoneId = widget.controller.zoneId;
  _Mode _mode = _Mode.view3d;
  bool _failed3d = false;
  Uint8List? _texture;
  String? _textureFor;

  Color get _support => widget.supportHex == null ? const Color(0xFFE5E7EB) : colorFromHex(widget.supportHex!);

  /// Texture préparée une fois par modèle (la création ne change pas pendant l'aperçu).
  void _prepareTexture(Model3d model) {
    if (_textureFor == model.src) return;
    _textureFor = model.src;
    final c = widget.controller;
    unawaited(
      composeTexture(
        model: model,
        zones: [
          for (final z in c.zones)
            if (c.editor.document.zone(z.id) case final design?) (zone: z.zone, design: design),
        ],
        support: _support,
        imageOf: c.imageOf,
      ).then((png) {
        if (mounted) setState(() => _texture = png);
      }, onError: (Object e) => _on3dError(e)),
    );
  }

  void _on3dError(Object error) {
    if (mounted && !_failed3d) setState(() => _failed3d = true);
  }

  @override
  Widget build(BuildContext context) {
    final productId = widget.controller.editor.document.productId;
    final model = ref.watch(productModel3dProvider(productId));
    if (model.isLoading) {
      return Scaffold(
        appBar: AppBar(title: const Text('Aperçu')),
        body: const Center(child: CircularProgressIndicator(color: MmColors.primary)),
      );
    }
    final m = model.value;
    final has3d = m != null && !_failed3d;
    if (has3d) _prepareTexture(m);
    final show3d = has3d && _mode == _Mode.view3d;
    return Scaffold(
      appBar: AppBar(title: const Text('Aperçu')),
      body: ListView(
        padding: const EdgeInsets.all(MmSizes.pageGutter),
        physics: show3d ? const ClampingScrollPhysics() : null,
        children: [
          if (has3d) ...[
            Wrap(
              spacing: MmSpace.s2,
              children: [
                for (final (mode, label) in [(_Mode.view3d, 'Vue 3D'), (_Mode.view2d, 'Zones à plat (2D)')])
                  ChoiceChip(
                    label: Text(label),
                    selected: _mode == mode,
                    showCheckmark: false,
                    selectedColor: MmColors.primary,
                    labelStyle: TextStyle(color: _mode == mode ? MmColors.onPrimary : MmColors.ink),
                    onSelected: (_) => setState(() => _mode = mode),
                  ),
              ],
            ),
            const SizedBox(height: MmSpace.s4),
          ],
          if (show3d) ..._view3d(context, m) else ..._view2d(context, model: m),
          if (widget.creationId case final creationId?) ...[
            const SizedBox(height: MmSpace.s4),
            CreationPriceTile(
              productId: productId,
              variantId: widget.controller.editor.document.variantId,
              creationId: creationId,
              beforeQuote: widget.beforeQuote,
              onAdd: widget.onAddToCart,
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _view3d(BuildContext context, Model3d model) {
    final text = Theme.of(context).textTheme;
    final view = ref.read(model3dViewBuilderProvider);
    return [
      if (model.provisional)
        const MmBanner(
          kind: MmBannerKind.info,
          message:
              'Modèle 3D provisoire : forme et dimensions génériques, en attendant le modèle de l\'atelier. '
              'Votre création y est posée à sa taille réelle.',
        ),
      const SizedBox(height: MmSpace.s4),
      MmTile(
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: Semantics(
              label: 'Aperçu 3D de votre création sur l\'article',
              child: view(src: model.src, texture: _texture, onError: _on3dError),
            ),
          ),
          const SizedBox(height: MmSpace.s3),
          Text('Faites tourner l\'article avec le doigt.', style: text.bodySmall),
          if (widget.supportName != null)
            Text('Support ${widget.supportName}', style: text.bodySmall?.copyWith(color: MmColors.inkMuted)),
          if (model.credit case final credit?)
            Text(
              'Modèle 3D : ${creditLine(credit)}, modifié par BurkiBuy.',
              style: text.bodySmall?.copyWith(color: MmColors.inkMuted),
            ),
        ],
      ),
    ];
  }

  List<Widget> _view2d(BuildContext context, {Model3d? model}) {
    final c = widget.controller;
    final text = Theme.of(context).textTheme;
    final zone = c.editor.document.zone(_zoneId)!;
    final editorZone = c.zones.firstWhere((z) => z.id == _zoneId);
    final message = _failed3d
        ? 'L\'aperçu 3D n\'a pas pu s\'afficher sur ce téléphone. Aperçu 2D : votre création telle qu\'elle sera imprimée.'
        : model == null
        ? 'Aperçu 2D : votre création telle qu\'elle sera imprimée. Cet article n\'a pas encore de modèle 3D.'
        : 'Aperçu 2D : chaque zone telle qu\'elle sera imprimée.';
    return [
      MmBanner(kind: _failed3d ? MmBannerKind.warning : MmBannerKind.info, message: message),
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
                labelStyle: TextStyle(color: z.id == _zoneId ? MmColors.onPrimary : MmColors.ink),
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
                painter: _SupportPainter(zone: zone, support: _support, imageOf: c.imageOf),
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
    ];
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

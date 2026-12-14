import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mm_design_engine/mm_design_engine.dart' as engine;

import '../../../../design_system/components/mm_banner.dart';
import '../../../../design_system/components/mm_button.dart';
import '../../../../design_system/components/mm_tile.dart';
import '../../../../design_system/components/mm_toast.dart';
import '../../../../design_system/tokens.g.dart';
import '../../../catalog/data/catalog_repository.dart';
import '../../data/zones_repository.dart';
import '../../domain/editor_fonts.dart';
import '../admin_zones_page.dart' show zonesRepositoryProvider;
import '../../data/imports_repository.dart';
import '../../domain/image_import_rules.dart';
import 'crop_sheet.dart';
import 'design_canvas.dart';
import 'design_editor_controller.dart';
import 'editor_sheets.dart';
import 'image_import.dart';

/// Zones actives proposées pour une variante (lot 4.2) : le serveur ne renvoie au client que
/// les zones actives des produits publiés (RLS).
final editorZonesProvider = FutureProvider.autoDispose.family<List<PersonalizationZone>, (String, String)>(
  (ref, key) => ref.watch(zonesRepositoryProvider).activeZonesFor(key.$1, key.$2),
);

/// Atelier de création 2D (maquette planche 06 / 12 n° 9 « Mon design ») : barre du haut
/// (retour, annuler, rétablir, calques), canevas, outils Texte · Image · Éléments · Couleur ·
/// Calques, barre d'actions Enregistrer · Aperçu 3D.
///
/// Lots 4.3 et 4.4 : édition en mémoire, images importées (M14). L'enregistrement (lot 4.5)
/// et l'aperçu 3D (moteur à choisir, Lot 07 §6) ne sont pas encore disponibles : les
/// boutons correspondants le disent clairement.
class DesignEditorPage extends ConsumerStatefulWidget {
  const DesignEditorPage({super.key, required this.productId, required this.variantId});

  static const route = '/creer/:productId';
  static String routeFor(String productId, String variantId) => '/creer/$productId?variante=$variantId';

  final String productId;
  final String variantId;

  @override
  ConsumerState<DesignEditorPage> createState() => _DesignEditorPageState();
}

class _DesignEditorPageState extends ConsumerState<DesignEditorPage> {
  DesignEditorController? _controller;

  /// Étape d'un import en cours (« Préparation… », « Envoi… »), affichée par-dessus l'atelier.
  String? _busy;

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  void _refused(String message) {
    if (mounted) MmToast.show(context, message, kind: MmBannerKind.warning);
  }

  void _guard(void Function() op) {
    try {
      op();
    } on engine.EditRefused catch (e) {
      _refused(e.message);
    }
  }

  Future<bool> _confirmLeave() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Quitter l\'atelier ?'),
        content: const Text(
          'Votre design n\'est pas enregistré : il sera perdu. '
          'L\'enregistrement des créations arrive au lot 4.5.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Rester')),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: MmColors.error),
            child: const Text('Quitter'),
          ),
        ],
      ),
    );
    return leave ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final zones = ref.watch(editorZonesProvider((widget.productId, widget.variantId)));
    final list = zones.value;
    final controller = _controller ??= list == null || list.isEmpty
        ? null
        : DesignEditorController(
            productId: widget.productId,
            variantId: widget.variantId,
            zones: [for (final z in list) EditorZone(zone: z)],
          );
    if (controller == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Mon design')),
        body: Padding(
          padding: const EdgeInsets.all(MmSizes.pageGutter),
          child: zones.isLoading
              ? const Center(child: CircularProgressIndicator(color: MmColors.primary))
              : zones.hasError
              ? MmBanner(
                  kind: MmBannerKind.error,
                  message: zones.error is CatalogFailure
                      ? (zones.error! as CatalogFailure).message
                      : 'Impossible de charger les zones de personnalisation. Vérifiez votre connexion.',
                )
              : const MmBanner(
                  kind: MmBannerKind.info,
                  message: 'Ce produit n\'a pas encore de zone de personnalisation. Revenez bientôt !',
                ),
        ),
      );
    }

    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => PopScope(
        canPop: !controller.hasChanges,
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop) return;
          if (await _confirmLeave() && context.mounted) context.pop();
        },
        child: Scaffold(
          backgroundColor: MmColors.background,
          appBar: AppBar(
            title: const Text('Mon design'),
            actions: [
              IconButton(
                tooltip: 'Annuler',
                icon: const Icon(Icons.undo),
                onPressed: controller.editor.canUndo ? controller.undo : null,
              ),
              IconButton(
                tooltip: 'Rétablir',
                icon: const Icon(Icons.redo),
                onPressed: controller.editor.canRedo ? controller.redo : null,
              ),
              IconButton(
                tooltip: 'Calques',
                icon: const Icon(Icons.layers_outlined),
                onPressed: () => showLayersSheet(context, controller, onRefused: _refused),
              ),
              const SizedBox(width: MmSpace.s1),
            ],
          ),
          body: Stack(
            children: [
              Positioned.fill(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (controller.zones.length > 1) _ZoneChips(controller: controller),
                    Expanded(
                      child: DesignCanvas(controller: controller, onRefused: _refused),
                    ),
                    _StatusLine(controller: controller),
                    if (controller.selected != null)
                      _SelectionBar(controller: controller, onEdit: _editSelected, guard: _guard),
                    _ToolBar(
                      controller: controller,
                      onText: _addText,
                      onImage: _importImage,
                      onShape: _addShape,
                      onColor: _color,
                      onLayers: () => showLayersSheet(context, controller, onRefused: _refused),
                    ),
                  ],
                ),
              ),
              if (_busy != null) ...[
                const ModalBarrier(dismissible: false, color: Color(0x66111827)),
                Center(
                  child: Container(
                    margin: const EdgeInsets.all(MmSpace.s8),
                    padding: const EdgeInsets.all(MmSpace.s6),
                    decoration: BoxDecoration(
                      color: MmColors.tile,
                      borderRadius: BorderRadius.circular(MmRadius.tile),
                      boxShadow: MmShadows.medium,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const CircularProgressIndicator(color: MmColors.primary),
                        const SizedBox(height: MmSpace.s4),
                        Text(_busy!, key: const Key('import-busy'), textAlign: TextAlign.center),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
          bottomNavigationBar: MmActionBar(
            children: [
              Row(
                children: [
                  Expanded(
                    child: MmButton(
                      label: 'Enregistrer',
                      variant: MmButtonVariant.secondary,
                      onPressed: () => MmToast.show(
                        context,
                        'L\'enregistrement des créations arrive au lot 4.5 : ce design n\'est pas encore conservé.',
                        kind: MmBannerKind.warning,
                      ),
                    ),
                  ),
                  const SizedBox(width: MmSpace.s3),
                  Expanded(
                    child: MmButton(
                      label: 'Aperçu 3D',
                      onPressed: () => MmToast.show(
                        context,
                        'L\'aperçu 3D n\'est pas encore disponible : le moteur 3D reste à choisir.',
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  double get _maxFontMm {
    // Une ligne de texte au plus aussi haute que le petit côté de la zone sûre.
    final safe = _controller!.frame.safeAreaMm;
    return (safe.width < safe.height ? safe.width : safe.height).clamp(20, 300).toDouble();
  }

  Future<void> _addText() async {
    final c = _controller!;
    if (!c.currentZone.allows(engine.ElementType.text)) {
      _refused('Cette zone n\'accepte pas de texte.');
      return;
    }
    final result = await showTextSheet(
      context,
      isNew: true,
      maxSizeMm: _maxFontMm,
      initial: engine.TextElement(
        id: '',
        box: const engine.Box(x: 0.5, y: 0.5, w: 0.1, h: 0.1),
        text: '',
        fontFamily: editorFonts.first.family,
        fontWeight: 700,
        fontSizeMm: c.defaultFontSizeMm.roundToDouble(),
      ),
    );
    if (result != null) _guard(() => c.addText(result));
  }

  /// Import d'une image (M14) : règles et case des droits, choix, préparation sur le
  /// téléphone (HEIC → JPEG, réduction au-delà de 8 000 px, copie allégée), envoi, ajout.
  Future<void> _importImage() async {
    final c = _controller!;
    try {
      c.checkCanAddImage();
    } on engine.EditRefused catch (e) {
      _refused(e.message);
      return;
    }
    final source = await showImportSheet(context, remaining: ImportRules.maxImagesPerCreation - c.imageCount);
    if (source == null || !mounted) return;
    final importer = ref.read(imageImporterProvider);
    final Uint8List? bytes;
    try {
      bytes = await importer.pick(source);
    } catch (_) {
      if (mounted) {
        MmToast.show(context, 'Impossible d\'ouvrir la galerie ou l\'appareil photo.', kind: MmBannerKind.error);
      }
      return;
    }
    if (bytes == null || !mounted) return;
    setState(() => _busy = 'Préparation de l\'image…');
    try {
      final prepared = await importer.prepare(bytes);
      if (!mounted) return;
      setState(() => _busy = 'Envoi de l\'image…');
      final ImportedAsset asset;
      try {
        asset = await importer.upload(prepared, rightsConfirmed: true);
      } catch (_) {
        prepared.preview.dispose();
        rethrow;
      }
      if (!mounted) return;
      c.addImage(assetId: asset.id, widthPx: asset.widthPx, heightPx: asset.heightPx, preview: prepared.preview);
      final notes = [
        if (prepared.converted) 'photo HEIC convertie en JPEG',
        if (prepared.reduced) 'image réduite à 8 000 pixels',
      ];
      MmToast.show(
        context,
        notes.isEmpty ? 'Image importée.' : 'Image importée (${notes.join(', ')}).',
        kind: MmBannerKind.success,
      );
    } on ImportFailure catch (e) {
      if (mounted) MmToast.show(context, e.message, kind: MmBannerKind.error, duration: const Duration(seconds: 5));
    } on ImportFailureServer catch (e) {
      if (mounted) MmToast.show(context, e.message, kind: MmBannerKind.error, duration: const Duration(seconds: 5));
    } on engine.EditRefused catch (e) {
      _refused(e.message);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _addShape() async {
    final c = _controller!;
    if (!c.currentZone.allows(engine.ElementType.shape)) {
      _refused('Cette zone n\'accepte pas de forme.');
      return;
    }
    final kind = await showShapePicker(context);
    if (kind != null) _guard(() => c.addShape(kind));
  }

  Future<void> _editSelected() async {
    final c = _controller!;
    final e = c.selected;
    if (e == null) return;
    if (!e.canEdit) {
      _refused(e.editable ? 'Cet élément est verrouillé.' : 'Cet élément fait partie du modèle.');
      return;
    }
    switch (e) {
      case engine.TextElement():
        final result = await showTextSheet(context, initial: e, maxSizeMm: _maxFontMm, isNew: false);
        if (result != null) _guard(() => c.updateText((_) => result));
      case engine.ShapeElement():
        final result = await showShapeSheet(context, e);
        if (result != null) _guard(() => c.updateShape((_) => result));
      case engine.ImageElement():
        final image = c.imageOf(e.assetId);
        final original = c.assetSize(e.assetId);
        if (image == null || original == null) {
          _refused('Image pas encore chargée.');
          return;
        }
        final crop = await showCropSheet(context, image, e.crop, original: original);
        if (crop != null) _guard(() => c.setCrop(crop));
    }
  }

  Future<void> _color() async {
    final c = _controller!;
    final e = c.selected;
    final (title, current) = switch (e) {
      engine.TextElement(:final color) => ('Couleur du texte', color),
      engine.ShapeElement(:final fill) => ('Couleur de la forme', fill),
      _ => ('', null),
    };
    if (e == null) {
      _refused('Sélectionnez un texte ou une forme pour changer sa couleur.');
      return;
    }
    if (e is engine.ImageElement) {
      _refused('La couleur d\'une image ne se modifie pas.');
      return;
    }
    if (!e.canEdit) {
      _refused(e.editable ? 'Cet élément est verrouillé.' : 'Cet élément fait partie du modèle.');
      return;
    }
    final hex = await showColorSheet(context, title: title, current: current);
    if (hex != null) _guard(() => c.setColor(hex));
  }
}

class _ZoneChips extends StatelessWidget {
  const _ZoneChips({required this.controller});
  final DesignEditorController controller;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 52,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: MmSizes.pageGutter, vertical: MmSpace.s2),
        children: [
          for (final z in controller.zones)
            Padding(
              padding: const EdgeInsets.only(right: MmSpace.s2),
              child: ChoiceChip(
                label: Text(z.label),
                selected: z.id == controller.zoneId,
                showCheckmark: false,
                selectedColor: MmColors.primary,
                labelStyle: TextStyle(
                  color: MmColors.ink,
                  fontWeight: z.id == controller.zoneId ? FontWeight.w600 : FontWeight.w400,
                ),
                onSelected: (_) => controller.selectZone(z.id),
              ),
            ),
        ],
      ),
    );
  }
}

/// Ligne d'état sous le canevas : avertissement de l'élément sélectionné, sinon résumé des
/// éléments à vérifier, sinon dimensions de la zone imprimable.
class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.controller});
  final DesignEditorController controller;

  @override
  Widget build(BuildContext context) {
    final issues = controller.issues;
    final selected = controller.selected;
    final own = selected == null ? null : controller.issueOf(selected.id);
    final z = controller.zone;
    final (IconData icon, Color color, String message) = own != null
        ? (
            own.severity == engine.IssueSeverity.error ? Icons.error_outline : Icons.warning_amber_rounded,
            own.severity == engine.IssueSeverity.error ? MmColors.error : MmColors.warning,
            own.message,
          )
        : issues.isNotEmpty
        ? (
            Icons.warning_amber_rounded,
            MmColors.warning,
            '${issues.map((i) => i.elementId).toSet().length} élément(s) à vérifier : touchez un contour coloré.',
          )
        : (Icons.straighten, MmColors.inkMuted, 'Zone imprimable : ${cm(z.widthMm)} × ${cm(z.heightMm)}');
    return Semantics(
      liveRegion: own != null,
      child: Container(
        color: MmColors.tile,
        padding: const EdgeInsets.symmetric(horizontal: MmSizes.pageGutter, vertical: MmSpace.s2),
        child: Row(
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: MmSpace.s2),
            Expanded(
              child: Text(
                message,
                key: const Key('editor-status'),
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: own == null ? MmColors.inkMuted : MmColors.ink),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Actions sur l'élément sélectionné.
class _SelectionBar extends StatelessWidget {
  const _SelectionBar({required this.controller, required this.onEdit, required this.guard});
  final DesignEditorController controller;
  final VoidCallback onEdit;
  final void Function(void Function()) guard;

  @override
  Widget build(BuildContext context) {
    final e = controller.selected!;
    final actions = <(IconData, String, VoidCallback)>[
      if (e is engine.ImageElement) (Icons.crop, 'Recadrer', onEdit) else (Icons.edit_outlined, 'Modifier', onEdit),
      (Icons.copy_outlined, 'Dupliquer', () => guard(controller.duplicate)),
      (Icons.center_focus_strong_outlined, 'Centrer', () => guard(controller.center)),
      (Icons.flip_to_front, 'Devant', () => guard(controller.bringForward)),
      (Icons.flip_to_back, 'Derrière', () => guard(controller.sendBackward)),
      (
        e.locked ? Icons.lock_outline : Icons.lock_open_outlined,
        e.locked ? 'Déverrouiller' : 'Verrouiller',
        () => guard(controller.toggleLock),
      ),
      (Icons.delete_outline, 'Supprimer', () => guard(controller.delete)),
    ];
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: MmColors.tile,
        border: Border(top: BorderSide(color: MmColors.border)),
      ),
      child: SizedBox(
        height: 56,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: MmSpace.s2),
          children: [
            for (final (icon, label, onTap) in actions)
              IconButton(
                tooltip: label,
                icon: Icon(icon, color: label == 'Supprimer' ? MmColors.error : MmColors.ink),
                onPressed: onTap,
              ),
          ],
        ),
      ),
    );
  }
}

/// Outils de la maquette : Texte · Image · Éléments · Couleur · Calques.
class _ToolBar extends StatelessWidget {
  const _ToolBar({
    required this.controller,
    required this.onText,
    required this.onImage,
    required this.onShape,
    required this.onColor,
    required this.onLayers,
  });

  final DesignEditorController controller;
  final VoidCallback onText;
  final VoidCallback onImage;
  final VoidCallback onShape;
  final VoidCallback onColor;
  final VoidCallback onLayers;

  @override
  Widget build(BuildContext context) {
    final zone = controller.currentZone;
    Widget tool(IconData icon, String label, VoidCallback onTap, {bool enabled = true}) => Expanded(
      child: Semantics(
        button: true,
        enabled: enabled,
        label: label,
        excludeSemantics: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(MmRadius.lg),
          onTap: enabled ? onTap : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: MmSpace.s2),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: enabled ? MmColors.iconTint : MmColors.background,
                    borderRadius: BorderRadius.circular(MmRadius.lg),
                  ),
                  child: Icon(icon, size: 22, color: enabled ? MmColors.ink : MmColors.disabled),
                ),
                const SizedBox(height: MmSpace.s1),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall
                      ?.copyWith(color: enabled ? MmColors.ink : MmColors.disabled),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: MmColors.tile,
        border: Border(top: BorderSide(color: MmColors.border)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: MmSpace.s2),
        child: Row(
          children: [
            tool(Icons.title, 'Texte', onText, enabled: zone.allows(engine.ElementType.text)),
            tool(Icons.image_outlined, 'Image', onImage, enabled: zone.allows(engine.ElementType.image)),
            tool(Icons.category_outlined, 'Éléments', onShape, enabled: zone.allows(engine.ElementType.shape)),
            tool(Icons.water_drop_outlined, 'Couleur', onColor),
            tool(Icons.layers_outlined, 'Calques', onLayers),
          ],
        ),
      ),
    );
  }
}

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_text_field.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/tokens.g.dart';
import '../../catalog/data/catalog_repository.dart';
import '../../catalog/domain/catalog_helpers.dart';
import '../../catalog/presentation/admin/catalog_admin_providers.dart';
import '../data/zones_repository.dart';
import '../data/imports_repository.dart' show newAssetId;
import '../data/models_3d.dart';
import '../domain/glb_inspection.dart';
import 'preview/model_3d_providers.dart';
import 'zone_position_editor.dart';

final zonesRepositoryProvider = Provider<ZonesRepository>((ref) => ZonesRepository(ref.watch(supabaseClientProvider)));

final zonesProvider = FutureProvider.autoDispose.family<List<PersonalizationZone>, String>(
  (ref, productId) => ref.watch(zonesRepositoryProvider).zones(productId),
);

final techniquesProvider = FutureProvider.autoDispose<List<Technique>>(
  (ref) => ref.watch(zonesRepositoryProvider).techniques(),
);

/// « Zones de personnalisation » (maquette ADM-06) : bouton « + » orange, pastilles de
/// produits, une tuile par zone (nom, L × H en cm, statut, menu). Permission zones.manage.
class AdminZonesPage extends ConsumerStatefulWidget {
  const AdminZonesPage({super.key});

  static const route = '/admin/personnalisation/zones';

  @override
  ConsumerState<AdminZonesPage> createState() => _AdminZonesPageState();
}

class _AdminZonesPageState extends ConsumerState<AdminZonesPage> {
  String? _productId;

  Future<void> _edit(PersonalizationZone? zone, String productId, int count) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: MmColors.tile,
      builder: (_) => _ZoneSheet(zone: zone, productId: productId, nextPosition: count + 1),
    );
    if (saved ?? false) {
      ref.invalidate(zonesProvider(productId));
      if (mounted) MmToast.show(context, 'Zone enregistrée', kind: MmBannerKind.success);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    // Sans la permission, rien n'est chargé.
    if (!perms.contains('zones.manage')) {
      return Scaffold(
        appBar: AppBar(title: Text('Personnalisation', style: text.titleLarge)),
        body: const Padding(
          padding: EdgeInsets.all(MmSizes.pageGutter),
          child: MmBanner(kind: MmBannerKind.info, message: 'Les zones nécessitent la permission « Gérer les zones ».'),
        ),
      );
    }
    final products = ref.watch(adminProductsProvider((search: '', status: null)));
    final list = (products.value ?? const <ProductSummary>[])
        .where((p) => p.status != PublicationStatus.archived)
        .toList();
    final productId = list.any((p) => p.id == _productId) ? _productId : (list.isEmpty ? null : list.first.id);
    final zones = productId == null ? null : ref.watch(zonesProvider(productId));

    return Scaffold(
      appBar: AppBar(
        title: Text('Zones de personnalisation', style: text.titleLarge),
        actions: [
          if (productId != null)
            Padding(
              padding: const EdgeInsets.only(right: MmSpace.s3),
              child: IconButton.filled(
                tooltip: 'Ajouter une zone',
                style: IconButton.styleFrom(backgroundColor: MmColors.primary, foregroundColor: MmColors.onPrimary),
                icon: const Icon(Icons.add),
                onPressed: () => _edit(null, productId, zones?.value?.length ?? 0),
              ),
            ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(MmSizes.pageGutter, MmSpace.s2, MmSizes.pageGutter, 0),
            child: Row(
              children: [
                for (final p in list)
                  Padding(
                    padding: const EdgeInsets.only(right: MmSpace.s2),
                    child: ChoiceChip(
                      label: Text(p.name),
                      selected: p.id == productId,
                      showCheckmark: false,
                      selectedColor: MmColors.primary,
                      backgroundColor: MmColors.tile,
                      side: BorderSide(color: p.id == productId ? MmColors.primary : MmColors.border),
                      labelStyle: TextStyle(
                        color: MmColors.ink,
                        fontWeight: p.id == productId ? FontWeight.w600 : FontWeight.w500,
                      ),
                      onSelected: (_) => setState(() => _productId = p.id),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: productId == null
                ? const Padding(
                    padding: EdgeInsets.all(MmSizes.pageGutter),
                    child: MmBanner(kind: MmBannerKind.info, message: 'Créez d\'abord un produit dans le Catalogue.'),
                  )
                : RefreshIndicator(
                    color: MmColors.primary,
                    onRefresh: () => ref.refresh(zonesProvider(productId).future),
                    child: ListView(
                      padding: const EdgeInsets.all(MmSizes.pageGutter),
                      children: [
                        Text('Dimensions réelles mesurées par l\'atelier, en millimètres.', style: text.bodySmall),
                        const SizedBox(height: MmSpace.s3),
                        Model3dTile(productId: productId),
                        const SizedBox(height: MmSpace.s3),
                        ...switch (zones!) {
                          AsyncData(:final value) when value.isEmpty => [
                            const MmTile(
                              title: 'Aucune zone',
                              icon: Icons.crop_free,
                              children: [Text('Appuyez sur « + » pour définir une zone imprimable de ce produit.')],
                            ),
                          ],
                          AsyncData(:final value) => [
                            for (final z in value) ...[
                              _ZoneTile(zone: z, onEdit: () => _edit(z, productId, value.length)),
                              const SizedBox(height: MmSpace.s3),
                            ],
                          ],
                          AsyncError(:final error) => [
                            MmBanner(
                              kind: MmBannerKind.error,
                              message: error is CatalogFailure ? error.message : 'Chargement impossible.',
                            ),
                          ],
                          _ => [const Center(child: CircularProgressIndicator(color: MmColors.primary))],
                        },
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// Modèle 3D de l'aperçu client (lot 5.4). Les modèles proposés sont provisoires : formes
/// génériques embarquées dans l'application, en attendant ceux de l'atelier (A10).
class Model3dTile extends ConsumerStatefulWidget {
  const Model3dTile({super.key, required this.productId});

  final String productId;

  @override
  ConsumerState<Model3dTile> createState() => _Model3dTileState();
}

class _Model3dTileState extends ConsumerState<Model3dTile> {
  bool _saving = false;

  /// Incrémenté après un échec : la liste revient au modèle réellement enregistré.
  int _reset = 0;

  /// Valeur de la liste pour le fichier de l'atelier déjà en place (non resélectionnable ici).
  static const _file = '__fichier__';

  Future<void> _choose(String? key, ProductModel3dRow? current) async {
    if (key == _file) return;
    setState(() => _saving = true);
    try {
      await ref.read(product3dRepositoryProvider).setModel(widget.productId, key, previousPath: current?.storagePath);
      ref
        ..invalidate(product3dRowProvider(widget.productId))
        ..invalidate(productModel3dProvider(widget.productId));
      if (mounted) {
        MmToast.show(
          context,
          key == null ? 'Aperçu 2D pour cet article.' : 'Modèle 3D enregistré.',
          kind: MmBannerKind.success,
        );
      }
    } on CatalogFailure catch (e) {
      if (mounted) {
        setState(() => _reset++);
        MmToast.show(context, e.message, kind: MmBannerKind.error);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = text.bodySmall?.copyWith(color: MmColors.inkMuted);
    final catalog = ref.watch(model3dCatalogProvider).value;
    final current = ref.watch(product3dRowProvider(widget.productId));
    final row = current.value;
    final base = catalog?.byKey(row?.key);
    return MmTile(
      title: 'Aperçu 3D',
      icon: Icons.view_in_ar,
      children: [
        switch (current) {
          AsyncError(:final error) => MmBanner(
            kind: MmBannerKind.error,
            message: error is CatalogFailure ? error.message : 'Chargement impossible.',
          ),
          AsyncData() when catalog != null => DropdownButtonFormField<String?>(
            key: ValueKey('model3d-${row?.key}-${row?.storagePath}-$_reset'),
            initialValue: row == null ? null : (row.isUploaded ? _file : base?.key),
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Modèle 3D de l\'article'),
            items: [
              const DropdownMenuItem<String?>(child: Text('Aucun (aperçu 2D)')),
              if (row?.isUploaded ?? false)
                DropdownMenuItem<String?>(
                  value: _file,
                  child: Text('Modèle de l\'atelier : ${row!.fileName}', overflow: TextOverflow.ellipsis),
                ),
              for (final m in catalog.models) DropdownMenuItem<String?>(value: m.key, child: Text(m.label)),
            ],
            onChanged: _saving ? null : (key) => _choose(key, row),
          ),
          _ => const LinearProgressIndicator(color: MmColors.primary),
        },
        const SizedBox(height: MmSpace.s2),
        if (row?.isUploaded ?? false) ...[
          Text(
            'Fichier de l\'atelier (${megabytes(row!.fileSize ?? 0)}), type ${base?.name ?? row.key} ; faces '
            '${row.layout != null ? 'décrites par le fichier' : 'disposées comme le modèle provisoire de ce type'}. '
            'Choisir un modèle provisoire ou « Aucun » supprime ce fichier.',
            style: muted,
          ),
          if (row.credit case final credit?) ...[
            const SizedBox(height: MmSpace.s1),
            Text('Crédit affiché au client : ${creditLine(credit)}', style: muted),
          ],
          const SizedBox(height: MmSpace.s2),
        ],
        Text(
          'Modèles provisoires : formes et dimensions génériques, en attendant les modèles de l\'atelier. '
          'Chaque zone est posée à sa taille réelle sur la face correspondante (avant, dos, côtés).',
          style: muted,
        ),
        const SizedBox(height: MmSpace.s3),
        MmButton(
          label: 'Déposer le modèle de l\'atelier',
          icon: Icons.upload_file,
          variant: MmButtonVariant.secondary,
          onPressed: _saving || catalog == null || current is! AsyncData ? null : () => _pick(catalog, row),
        ),
        const SizedBox(height: MmSpace.s2),
        Text(
          'Fichier .glb préparé selon le cahier des charges (matériau « impression », face avant vers +Z, 10 Mo au '
          'maximum). Il est contrôlé avant l\'envoi.',
          style: muted,
        ),
      ],
    );
  }

  Future<void> _pick(Model3dCatalog catalog, ProductModel3dRow? current) async {
    final picked = await ref.read(glbPickerProvider)();
    if (picked == null || !mounted) return;
    final report = picked.bytes == null
        ? (GlbReport()..errors.add('Fichier trop lourd : 10 Mo au maximum.'))
        : inspectGlb(picked.bytes!);
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: MmColors.tile,
      builder: (_) => _GlbUploadSheet(
        productId: widget.productId,
        file: picked,
        report: report,
        catalog: catalog,
        current: current,
      ),
    );
    if ((saved ?? false) && mounted) {
      ref
        ..invalidate(product3dRowProvider(widget.productId))
        ..invalidate(productModel3dProvider(widget.productId));
      MmToast.show(context, 'Modèle de l\'atelier enregistré.', kind: MmBannerKind.success);
    }
  }
}

/// Résultat du contrôle d'un fichier GLB et envoi (mêmes règles que l'admin Web).
class _GlbUploadSheet extends ConsumerStatefulWidget {
  const _GlbUploadSheet({
    required this.productId,
    required this.file,
    required this.report,
    required this.catalog,
    required this.current,
  });

  final String productId;
  final PickedGlb file;
  final GlbReport report;
  final Model3dCatalog catalog;
  final ProductModel3dRow? current;

  @override
  ConsumerState<_GlbUploadSheet> createState() => _GlbUploadSheetState();
}

class _GlbUploadSheetState extends ConsumerState<_GlbUploadSheet> {
  late String? _key = widget.current?.key;
  bool _sending = false;
  String? _error;

  Future<void> _send() async {
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await ref
          .read(product3dRepositoryProvider)
          .upload(
            productId: widget.productId,
            key: _key!,
            bytes: widget.file.bytes!,
            fileName: widget.file.name,
            fileId: newAssetId(),
            layout: widget.report.layout,
            credit: widget.report.credit,
            previousPath: widget.current?.storagePath,
          );
      if (mounted) Navigator.of(context).pop(true);
    } on CatalogFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final r = widget.report;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        MmSizes.pageGutter,
        0,
        MmSizes.pageGutter,
        MmSpace.s4 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Modèle de l\'atelier', style: text.titleMedium),
            const SizedBox(height: MmSpace.s2),
            Text(
              '${widget.file.name} · ${megabytes(widget.file.size)}'
              '${r.triangles > 0 ? ' · ${r.triangles} triangles' : ''}',
              style: text.bodySmall?.copyWith(color: MmColors.inkMuted),
            ),
            const SizedBox(height: MmSpace.s3),
            for (final m in r.errors) ...[
              MmBanner(kind: MmBannerKind.error, message: m),
              const SizedBox(height: MmSpace.s2),
            ],
            for (final m in r.warnings) ...[
              MmBanner(kind: MmBannerKind.warning, message: m),
              const SizedBox(height: MmSpace.s2),
            ],
            if (r.ok) ...[
              Text(
                r.layout != null
                    ? 'Faces décrites par le fichier (${(r.layout!['faces'] as Map).length}).'
                    : 'Le fichier ne décrit pas ses faces : elles seront disposées comme celles du modèle provisoire '
                          'du type choisi.',
                style: text.bodySmall,
              ),
              if (r.credit case final credit?) ...[
                const SizedBox(height: MmSpace.s2),
                Text(
                  'Crédit trouvé dans le fichier (affiché au client) : ${creditLine(credit)}. '
                  'Vérifiez que la licence permet l\'usage commercial.',
                  style: text.bodySmall,
                ),
              ],
              const SizedBox(height: MmSpace.s3),
              DropdownButtonFormField<String>(
                initialValue: _key,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Type d\'article'),
                items: [for (final m in widget.catalog.models) DropdownMenuItem(value: m.key, child: Text(m.name))],
                onChanged: _sending ? null : (v) => setState(() => _key = v),
              ),
              const SizedBox(height: MmSpace.s4),
              if (_error != null) ...[
                MmBanner(kind: MmBannerKind.error, message: _error!),
                const SizedBox(height: MmSpace.s3),
              ],
              MmButton(label: 'Enregistrer ce modèle', loading: _sending, onPressed: _key == null ? null : _send),
            ] else
              MmButton(
                label: 'Fermer',
                variant: MmButtonVariant.secondary,
                onPressed: () => Navigator.of(context).pop(false),
              ),
          ],
        ),
      ),
    );
  }
}

/// 834 512 → « 0,8 Mo ».
String megabytes(int bytes) => '${(bytes / 1048576).toStringAsFixed(1).replaceAll('.', ',')} Mo';

class _ZoneTile extends ConsumerWidget {
  const _ZoneTile({required this.zone, required this.onEdit});

  final PersonalizationZone zone;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final repo = ref.read(zonesRepositoryProvider);
    Future<void> run(Future<void> Function() action, String done) async {
      try {
        await action();
        ref.invalidate(zonesProvider(zone.productId));
        if (context.mounted) MmToast.show(context, done, kind: MmBannerKind.success);
      } on CatalogFailure catch (e) {
        if (context.mounted) MmToast.show(context, e.message, kind: MmBannerKind.error);
      }
    }

    final statusColor = switch (zone.status) {
      ZoneStatus.active => MmColors.success.withValues(alpha: 0.18),
      ZoneStatus.draft => MmColors.iconTint,
      ZoneStatus.archived => MmColors.border,
    };
    return Semantics(
      label: '${zone.name}, ${zone.status.label}',
      child: DecoratedBox(
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(MmRadius.tile), boxShadow: MmShadows.light),
        child: Material(
          color: MmColors.tile,
          borderRadius: BorderRadius.circular(MmRadius.tile),
          child: InkWell(
            borderRadius: BorderRadius.circular(MmRadius.tile),
            onTap: onEdit,
            child: Padding(
              padding: const EdgeInsets.all(MmSpace.s3),
              child: Row(
                children: [
                  _ZoneThumb(zone: zone),
                  const SizedBox(width: MmSpace.s3),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(zone.name, style: text.titleMedium, maxLines: 2, overflow: TextOverflow.ellipsis),
                        Text('L : ${cm(zone.widthMm)}   H : ${cm(zone.heightMm)}', style: text.bodySmall),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: MmSpace.s2, vertical: 2),
                              decoration: BoxDecoration(color: statusColor, borderRadius: BorderRadius.circular(999)),
                              child: Text(
                                zone.status.label,
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                              ),
                            ),
                            if (zone.techniques.isEmpty)
                              const Text(
                                'Aucune technique',
                                style: TextStyle(fontSize: 12, color: MmColors.error, fontWeight: FontWeight.w600),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'Actions sur la zone',
                    onSelected: (v) async {
                      switch (v) {
                        case 'edit':
                          onEdit();
                        case 'activate':
                          await run(() => repo.setStatus(zone.id!, ZoneStatus.active), 'Zone activée');
                        case 'archive':
                          await run(() => repo.setStatus(zone.id!, ZoneStatus.archived), 'Zone archivée');
                        case 'restore':
                          await run(() => repo.setStatus(zone.id!, ZoneStatus.draft), 'Zone restaurée en brouillon');
                        case 'delete':
                          await run(() => repo.deleteDraft(zone.id!), 'Zone supprimée');
                      }
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(value: 'edit', child: Text('Modifier')),
                      if (zone.status == ZoneStatus.draft) ...[
                        PopupMenuItem(
                          value: 'activate',
                          enabled: zone.techniques.isNotEmpty,
                          child: const Text('Activer'),
                        ),
                        const PopupMenuItem(value: 'delete', child: Text('Supprimer')),
                      ],
                      if (zone.status == ZoneStatus.active)
                        const PopupMenuItem(value: 'archive', child: Text('Archiver')),
                      if (zone.status == ZoneStatus.archived)
                        const PopupMenuItem(value: 'restore', child: Text('Restaurer')),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Vignette : rectangle aux proportions réelles de la zone (aperçu de forme, sans photo).
class _ZoneThumb extends StatelessWidget {
  const _ZoneThumb({required this.zone});

  final PersonalizationZone zone;

  @override
  Widget build(BuildContext context) {
    const box = 52.0;
    final ratio = zone.widthMm / zone.heightMm;
    final w = ratio >= 1 ? box - 12 : (box - 12) * ratio;
    final h = ratio >= 1 ? (box - 12) / ratio : box - 12;
    return Container(
      width: box,
      height: box,
      decoration: BoxDecoration(color: MmColors.background, borderRadius: BorderRadius.circular(MmRadius.md)),
      alignment: Alignment.center,
      child: Container(
        width: w,
        height: h,
        decoration: BoxDecoration(
          border: Border.all(color: MmColors.primary, width: 1.5),
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }
}

class _ZoneSheet extends ConsumerStatefulWidget {
  const _ZoneSheet({required this.zone, required this.productId, required this.nextPosition});

  final PersonalizationZone? zone;
  final String productId;
  final int nextPosition;

  @override
  ConsumerState<_ZoneSheet> createState() => _ZoneSheetState();
}

class _ZoneSheetState extends ConsumerState<_ZoneSheet> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.zone?.name);
  late final _code = TextEditingController(text: widget.zone?.code);
  late final _width = TextEditingController(text: _fmt(widget.zone?.widthMm));
  late final _height = TextEditingController(text: _fmt(widget.zone?.heightMm));
  late final _margin = TextEditingController(text: _fmt(widget.zone?.safeMarginMm ?? 0));
  late SupportFace _face = widget.zone?.face ?? SupportFace.front;
  late final Set<String> _elements = {
    ...(widget.zone?.allowedElementTypes ?? const ['text', 'image', 'shape']),
  };
  late final Set<String> _techniques = {...?widget.zone?.techniques};
  late bool _codeTouched = widget.zone != null;
  late PreviewBox? _previewBox = widget.zone?.previewBox;
  bool _saving = false;
  String? _error;

  static String _fmt(double? v) => v == null ? '' : (v == v.roundToDouble() ? v.toStringAsFixed(0) : '$v');

  double? _num(TextEditingController c) => double.tryParse(c.text.trim().replaceAll(',', '.'));

  @override
  void dispose() {
    for (final c in [_name, _code, _width, _height, _margin]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _dimsError() {
    final w = _num(_width), h = _num(_height), m = _num(_margin) ?? 0;
    if (w == null || h == null || w <= 0 || h <= 0) return null;
    if (m * 2 >= (w < h ? w : h)) return 'La marge doit laisser une surface imprimable (2 × marge < plus petit côté).';
    return null;
  }

  Future<void> _save() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    if (_elements.isEmpty) {
      setState(() => _error = 'Autorisez au moins un type d\'élément.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(zonesRepositoryProvider)
          .save(
            PersonalizationZone(
              id: widget.zone?.id,
              productId: widget.productId,
              variantId: widget.zone?.variantId,
              code: _code.text,
              name: _name.text,
              face: _face,
              widthMm: _num(_width)!,
              heightMm: _num(_height)!,
              safeMarginMm: _num(_margin) ?? 0,
              allowedElementTypes: _elements.toList(),
              techniques: _techniques.toList(),
              notes: widget.zone?.notes,
              position: widget.zone?.position ?? widget.nextPosition,
              status: widget.zone?.status ?? ZoneStatus.draft,
              previewBox: _previewBox,
            ),
          );
      if (mounted) Navigator.pop(context, true);
    } on CatalogFailure catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final techniques = ref.watch(techniquesProvider).value ?? const <Technique>[];
    final dimsError = _dimsError();
    final z = widget.zone;
    final w = _num(_width), h = _num(_height), m = _num(_margin);
    final dimsChanged = z != null && (w != z.widthMm || h != z.heightMm || m != z.safeMarginMm);
    String? dimValidator(String? v) {
      final d = double.tryParse((v ?? '').trim().replaceAll(',', '.'));
      return (d == null || d <= 0 || d > 5000) ? 'Entre 0,01 et 5 000 mm' : null;
    }

    final numberFormatters = [
      FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
      LengthLimitingTextInputFormatter(8),
    ];
    return Padding(
      padding: EdgeInsets.fromLTRB(
        MmSizes.pageGutter,
        0,
        MmSizes.pageGutter,
        MediaQuery.viewInsetsOf(context).bottom + MmSpace.s4,
      ),
      child: Form(
        key: _form,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(z == null ? 'Nouvelle zone' : 'Modifier la zone (v${z.version})', style: text.titleLarge),
              const SizedBox(height: MmSpace.s3),
              if (_error != null) ...[
                MmBanner(kind: MmBannerKind.error, message: _error!),
                const SizedBox(height: MmSpace.s3),
              ],
              MmTextField(
                label: 'Nom',
                hint: 'Ex. Poitrine (centrale)',
                controller: _name,
                showLabelAbove: true,
                onChanged: (v) {
                  if (!_codeTouched) _code.text = slugify(v);
                },
                validator: (v) => (v == null || v.trim().isEmpty) ? 'Indiquez un nom.' : null,
              ),
              const SizedBox(height: MmSpace.s3),
              MmTextField(
                label: 'Code',
                controller: _code,
                showLabelAbove: true,
                onChanged: (_) => _codeTouched = true,
                validator: (v) => RegExp(r'^[a-z0-9]+(-[a-z0-9]+)*$').hasMatch(v ?? '') && (v ?? '').length <= 40
                    ? null
                    : 'Minuscules, chiffres et tirets.',
              ),
              const SizedBox(height: MmSpace.s3),
              DropdownButtonFormField<SupportFace>(
                initialValue: _face,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Face du support'),
                items: [for (final f in SupportFace.values) DropdownMenuItem(value: f, child: Text(f.label))],
                onChanged: (v) => setState(() => _face = v ?? SupportFace.front),
              ),
              const SizedBox(height: MmSpace.s4),
              Text('Dimensions imprimables (mm)', style: text.titleSmall),
              const SizedBox(height: MmSpace.s2),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final (label, c) in [('Largeur', _width), ('Hauteur', _height), ('Marge', _margin)]) ...[
                    Expanded(
                      child: TextFormField(
                        controller: c,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        inputFormatters: numberFormatters,
                        onChanged: (_) => setState(() {}),
                        validator: c == _margin ? null : dimValidator,
                        decoration: InputDecoration(
                          labelText: label,
                          helperText: c != _margin && _num(c) != null && _num(c)! > 0 ? cm(_num(c)!) : null,
                        ),
                      ),
                    ),
                    if (c != _margin) const SizedBox(width: MmSpace.s2),
                  ],
                ],
              ),
              if (dimsError != null) ...[
                const SizedBox(height: MmSpace.s2),
                Text(dimsError, style: const TextStyle(color: MmColors.error)),
              ],
              if (dimsChanged && dimsError == null) ...[
                const SizedBox(height: MmSpace.s2),
                MmBanner(
                  kind: MmBannerKind.info,
                  message:
                      'Les dimensions changent : la zone passera en v${z.version + 1}. Les créations existantes gardent leurs dimensions d\'origine.',
                ),
              ],
              const SizedBox(height: MmSpace.s4),
              Text('Position sur l\'article', style: text.titleSmall),
              const SizedBox(height: MmSpace.s2),
              ZonePositionEditor(
                model: ref.watch(productModel3dProvider(widget.productId)).value,
                face: _face,
                widthMm: w,
                heightMm: h,
                value: _previewBox,
                onChanged: (b) => setState(() => _previewBox = b),
              ),
              const SizedBox(height: MmSpace.s4),
              Text('Techniques possibles', style: text.titleSmall),
              Wrap(
                spacing: MmSpace.s2,
                children: [
                  for (final t in techniques)
                    FilterChip(
                      label: Text(t.name),
                      selected: _techniques.contains(t.code),
                      selectedColor: MmColors.primary.withValues(alpha: 0.25),
                      checkmarkColor: MmColors.ink,
                      onSelected: (on) => setState(() => on ? _techniques.add(t.code) : _techniques.remove(t.code)),
                    ),
                ],
              ),
              const SizedBox(height: MmSpace.s3),
              Text('Éléments autorisés', style: text.titleSmall),
              Wrap(
                spacing: MmSpace.s2,
                children: [
                  for (final e in elementTypeLabels.entries)
                    FilterChip(
                      label: Text(e.value),
                      selected: _elements.contains(e.key),
                      selectedColor: MmColors.primary.withValues(alpha: 0.25),
                      checkmarkColor: MmColors.ink,
                      onSelected: (on) => setState(() => on ? _elements.add(e.key) : _elements.remove(e.key)),
                    ),
                ],
              ),
              const SizedBox(height: MmSpace.s4),
              MmButton(label: 'Enregistrer', loading: _saving, onPressed: _saving || dimsError != null ? null : _save),
            ],
          ),
        ),
      ),
    );
  }
}

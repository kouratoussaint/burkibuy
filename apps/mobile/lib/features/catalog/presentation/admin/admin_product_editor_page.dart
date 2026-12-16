import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/features.dart';
import '../../../../design_system/components/mm_banner.dart';
import '../../../../design_system/components/mm_button.dart';
import '../../../../design_system/components/mm_text_field.dart';
import '../../../../design_system/components/mm_tile.dart';
import '../../../../design_system/components/mm_toast.dart';
import '../../../../design_system/tokens.g.dart';
import '../../data/catalog_repository.dart';
import '../../domain/catalog_helpers.dart';
import 'admin_catalog_page.dart';
import 'catalog_admin_providers.dart';

/// Fiche produit de l'admin Android (création et modification). Pas de maquette dédiée :
/// composants validés (tuiles UI-01, barre d'actions UI-02), comme la fiche de l'admin Web.
class AdminProductEditorPage extends ConsumerWidget {
  const AdminProductEditorPage({super.key, required this.productId});

  static const route = '/admin/catalogue/produit/:id';
  static String routeFor(String? id) => '/admin/catalogue/produit/${id ?? 'nouveau'}';

  /// null = nouveau produit.
  final String? productId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (productId == null) return const _Editor(product: null);
    final product = ref.watch(adminProductProvider(productId!));
    return switch (product) {
      AsyncData(:final value) => _Editor(key: ValueKey(value.id), product: value),
      AsyncError(:final error) => Scaffold(
        appBar: AppBar(),
        body: Padding(
          padding: const EdgeInsets.all(MmSizes.pageGutter),
          child: MmBanner(
            kind: MmBannerKind.error,
            message: error is CatalogFailure ? error.message : 'Produit introuvable.',
          ),
        ),
      ),
      _ => const Scaffold(
        body: Center(child: CircularProgressIndicator(color: MmColors.primary)),
      ),
    };
  }
}

class _Editor extends ConsumerStatefulWidget {
  const _Editor({super.key, required this.product});

  final ProductDetail? product;

  @override
  ConsumerState<_Editor> createState() => _EditorState();
}

class _EditorState extends ConsumerState<_Editor> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.product?.name);
  late final _slug = TextEditingController(text: widget.product?.slug);
  late final _description = TextEditingController(text: widget.product?.description);
  late final _kind = TextEditingController(text: widget.product?.productKind);
  late final _price = TextEditingController(text: widget.product?.priceFcfa?.toString());
  late final _promo = TextEditingController(text: widget.product?.promoPriceFcfa?.toString());
  late DateTime? _promoStart = widget.product?.promoStartsAt?.toLocal();
  late DateTime? _promoEnd = widget.product?.promoEndsAt?.toLocal();
  late String? _categoryId = widget.product?.categoryId;
  late bool _slugTouched = widget.product != null;
  bool _saving = false;
  String? _error;

  ProductDetail? get _product => widget.product;

  @override
  void dispose() {
    _name.dispose();
    _slug.dispose();
    _description.dispose();
    _kind.dispose();
    _price.dispose();
    _promo.dispose();
    super.dispose();
  }

  ProductDetail _draft() => ProductDetail(
    id: _product?.id ?? '',
    categoryId: _categoryId,
    slug: _slug.text,
    name: _name.text,
    description: _description.text,
    productKind: _kind.text,
    position: _product?.position ?? 0,
    status: _product?.status ?? PublicationStatus.draft,
    priceFcfa: parseFcfa(_price.text),
    promoPriceFcfa: parseFcfa(_promo.text),
    promoStartsAt: _promoStart,
    promoEndsAt: _promoEnd,
  );

  Future<void> _pickDate({required bool start}) async {
    final now = DateTime.now();
    final current = start ? _promoStart : _promoEnd;
    final picked = await showDatePicker(
      context: context,
      initialDate: current ?? now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 2),
      helpText: start ? 'Début de la promotion' : 'Fin de la promotion',
    );
    if (picked == null) return;
    // Début : 0 h ; fin : le lendemain à 0 h (le jour choisi est inclus).
    setState(() => start ? _promoStart = picked : _promoEnd = picked.add(const Duration(days: 1)));
  }

  Future<void> _run(Future<void> Function() action, String success) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await action();
      ref.invalidate(adminProductsProvider);
      if (mounted) MmToast.show(context, success, kind: MmBannerKind.success);
    } on CatalogFailure catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _save() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    final repo = ref.read(catalogRepositoryProvider);
    await _run(() async {
      if (_product == null) {
        final id = await repo.createProduct(_draft());
        if (mounted) context.pushReplacement(AdminProductEditorPage.routeFor(id));
      } else {
        await repo.updateProduct(_product!.id, _draft().toRow());
        ref.invalidate(adminProductProvider(_product!.id));
      }
    }, _product == null ? 'Produit créé : ajoutez ses variantes et photos' : 'Produit enregistré');
  }

  Future<void> _setStatus(PublicationStatus next) async {
    if (!(_form.currentState?.validate() ?? false)) return;
    final repo = ref.read(catalogRepositoryProvider);
    await _run(
      () async {
        await repo.updateProduct(_product!.id, {..._draft().toRow(), 'status': next.name});
        ref.invalidate(adminProductProvider(_product!.id));
      },
      switch (next) {
        PublicationStatus.published => 'Produit publié : visible dans la boutique',
        PublicationStatus.draft => 'Produit repassé en brouillon',
        PublicationStatus.archived => 'Produit archivé',
      },
    );
  }

  Future<void> _deleteOrArchive() async {
    final p = _product!;
    final isDraft = p.status == PublicationStatus.draft;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isDraft ? 'Supprimer ce brouillon ?' : 'Archiver ce produit ?'),
        content: Text(
          isDraft
              ? 'Le produit, ses variantes et ses photos seront supprimés définitivement.'
              : 'Il ne sera plus visible des clients. Vous pourrez le restaurer.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: MmColors.error),
            child: Text(isDraft ? 'Supprimer' : 'Archiver'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    if (isDraft) {
      await _run(() async {
        await ref.read(catalogRepositoryProvider).deleteDraftProduct(p.id);
        if (mounted) context.pop();
      }, 'Brouillon supprimé');
    } else {
      await _setStatus(PublicationStatus.archived);
    }
  }

  @override
  Widget build(BuildContext context) {
    final categories = ref.watch(adminCategoriesProvider).value ?? const <CatalogCategory>[];
    final p = _product;
    return Scaffold(
      appBar: AppBar(
        title: Text(p == null ? 'Nouveau produit' : p.name, overflow: TextOverflow.ellipsis),
        actions: [
          if (p != null)
            IconButton(
              tooltip: p.status == PublicationStatus.draft ? 'Supprimer le brouillon' : 'Archiver',
              icon: Icon(p.status == PublicationStatus.draft ? Icons.delete_outline : Icons.archive_outlined),
              onPressed: _saving || p.status == PublicationStatus.archived ? null : _deleteOrArchive,
            ),
        ],
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(MmSizes.pageGutter),
          children: [
            if (p != null) ...[
              Align(
                alignment: Alignment.centerLeft,
                child: StatusBadge(status: p.status),
              ),
              const SizedBox(height: MmSpace.s3),
            ],
            if (_error != null) ...[
              MmBanner(kind: MmBannerKind.error, message: _error!),
              const SizedBox(height: MmSpace.s3),
            ],
            MmTile(
              title: 'Informations',
              icon: Icons.info_outline,
              children: [
                MmTextField(
                  label: 'Nom du produit',
                  hint: 'Ex. T-shirt unisexe',
                  controller: _name,
                  showLabelAbove: true,
                  onChanged: (v) {
                    if (!_slugTouched) _slug.text = slugify(v);
                  },
                  validator: (v) => (v == null || v.trim().isEmpty) ? 'Indiquez le nom du produit.' : null,
                ),
                MmTextField(
                  label: 'Adresse web',
                  controller: _slug,
                  showLabelAbove: true,
                  onChanged: (_) => _slugTouched = true,
                  validator: (v) => RegExp(r'^[a-z0-9]+(-[a-z0-9]+)*$').hasMatch(v ?? '')
                      ? null
                      : 'Lettres minuscules, chiffres et tirets uniquement.',
                ),
                DropdownButtonFormField<String?>(
                  initialValue: categories.any((c) => c.id == _categoryId) ? _categoryId : null,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Catégorie'),
                  items: [
                    const DropdownMenuItem(value: null, child: Text('Sans catégorie')),
                    for (final c in categories)
                      DropdownMenuItem(
                        value: c.id,
                        child: Text(
                          c.status == PublicationStatus.published
                              ? c.name
                              : '${c.name} (${c.status.label.toLowerCase()})',
                        ),
                      ),
                  ],
                  onChanged: (v) => setState(() => _categoryId = v),
                ),
                MmTextField(
                  label: 'Famille (facultatif)',
                  hint: 'Ex. textile, accessoire, objet',
                  controller: _kind,
                  showLabelAbove: true,
                ),
                MmTextField(
                  label: 'Description',
                  hint: 'Matière, coupe, conseils d\'entretien…',
                  controller: _description,
                  showLabelAbove: true,
                  maxLines: 4,
                ),
              ],
            ),
            const SizedBox(height: MmSpace.s4),
            MmTile(
              title: 'Prix et promotion',
              icon: Icons.sell_outlined,
              children: [
                MmTextField(
                  label: 'Prix de vente (FCFA)',
                  hint: 'Ex. 5000 — sans prix, l’article n’est pas en vente',
                  controller: _price,
                  keyboardType: TextInputType.number,
                  showLabelAbove: true,
                  validator: (v) => (v == null || v.trim().isEmpty || parseFcfa(v) != null) ? null : 'Montant en FCFA.',
                ),
                MmTextField(
                  label: 'Prix promotionnel (FCFA, facultatif)',
                  hint: 'L’ancien prix s’affiche barré',
                  controller: _promo,
                  keyboardType: TextInputType.number,
                  showLabelAbove: true,
                  validator: (v) {
                    if (v == null || v.trim().isEmpty) return null;
                    final promo = parseFcfa(v), price = parseFcfa(_price.text);
                    if (promo == null) return 'Montant en FCFA.';
                    if (price != null && promo >= price) return 'Inférieur au prix de vente.';
                    return null;
                  },
                ),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.event_outlined),
                        label: Text(_promoStart == null ? 'Début : immédiat' : 'Début : ${_day(_promoStart!)}'),
                        onPressed: () => _pickDate(start: true),
                      ),
                    ),
                    const SizedBox(width: MmSpace.s2),
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.event_busy_outlined),
                        label: Text(
                          _promoEnd == null
                              ? 'Fin : sans limite'
                              : 'Fin : ${_day(_promoEnd!.subtract(const Duration(days: 1)))}',
                        ),
                        onPressed: () => _pickDate(start: false),
                      ),
                    ),
                  ],
                ),
                if (_promoStart != null || _promoEnd != null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: () => setState(() {
                        _promoStart = null;
                        _promoEnd = null;
                      }),
                      child: const Text('Retirer les dates'),
                    ),
                  ),
                Text(
                  'Une variante peut avoir son propre prix (fiche de la variante).',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: MmColors.inkMuted),
                ),
              ],
            ),
            const SizedBox(height: MmSpace.s4),
            if (p == null)
              const MmTile(
                children: [
                  Text('Enregistrez le produit pour ajouter ses variantes (tailles, couleurs) et ses photos.'),
                ],
              )
            else ...[
              _VariantsTile(product: p, productSlug: _slug.text),
              const SizedBox(height: MmSpace.s4),
              _MediaTile(product: p),
            ],
          ],
        ),
      ),
      bottomNavigationBar: MmActionBar(
        children: [
          MmButton(
            label: p == null ? 'Créer le produit' : 'Enregistrer',
            loading: _saving,
            onPressed: _saving ? null : _save,
          ),
          if (p != null) ...[
            const SizedBox(height: MmSpace.s2),
            MmButton(
              label: switch (p.status) {
                PublicationStatus.published => 'Repasser en brouillon',
                PublicationStatus.draft => 'Publier',
                PublicationStatus.archived => 'Restaurer en brouillon',
              },
              variant: MmButtonVariant.secondary,
              onPressed: _saving
                  ? null
                  : () => _setStatus(
                      p.status == PublicationStatus.draft ? PublicationStatus.published : PublicationStatus.draft,
                    ),
            ),
          ],
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
class _VariantsTile extends ConsumerWidget {
  const _VariantsTile({required this.product, required this.productSlug});

  final ProductDetail product;
  final String productSlug;

  Future<void> _edit(BuildContext context, WidgetRef ref, ProductVariant? v, int count) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: MmColors.tile,
      builder: (_) =>
          _VariantSheet(productId: product.id, productSlug: productSlug, variant: v, nextPosition: count + 1),
    );
    if (saved ?? false) {
      ref
        ..invalidate(adminVariantsProvider(product.id))
        ..invalidate(adminProductsProvider);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final variants = ref.watch(adminVariantsProvider(product.id));
    final repo = ref.read(catalogRepositoryProvider);
    final list = variants.value ?? const <ProductVariant>[];

    Future<void> run(Future<void> Function() action) async {
      try {
        await action();
        ref
          ..invalidate(adminVariantsProvider(product.id))
          ..invalidate(adminProductsProvider);
      } on CatalogFailure catch (e) {
        if (context.mounted) MmToast.show(context, e.message, kind: MmBannerKind.error);
      }
    }

    Future<void> sizes() async {
      final picked = await showModalBottomSheet<({List<String> sizes, String? color})>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        backgroundColor: MmColors.tile,
        builder: (_) => const SizeVariantsSheet(),
      );
      if (picked == null || !context.mounted) return;
      try {
        final n = await ref
            .read(catalogRepositoryProvider)
            .createSizeVariants(product.id, picked.sizes, colorName: picked.color);
        ref
          ..invalidate(adminVariantsProvider(product.id))
          ..invalidate(adminProductsProvider);
        if (context.mounted) {
          MmToast.show(
            context,
            n == 0 ? 'Ces tailles existent déjà.' : '$n variante${n > 1 ? 's' : ''} créée${n > 1 ? 's' : ''}.',
            kind: MmBannerKind.success,
          );
        }
      } on CatalogFailure catch (e) {
        if (context.mounted) MmToast.show(context, e.message, kind: MmBannerKind.error);
      }
    }

    return MmTile(
      title: 'Variantes (${list.length})',
      icon: Icons.style_outlined,
      trailing: TextButton.icon(
        onPressed: () => _edit(context, ref, null, list.length),
        icon: const Icon(Icons.add, size: 18),
        label: const Text('Ajouter'),
      ),
      children: [
        OutlinedButton.icon(
          key: const ValueKey('size-variants'),
          onPressed: sizes,
          icon: const Icon(Icons.auto_awesome),
          label: const Text('Créer les tailles S à XXXXL'),
        ),
        if (variants.isLoading) const LinearProgressIndicator(color: MmColors.primary),
        if (variants.hasError)
          const MmBanner(kind: MmBannerKind.error, message: 'Chargement des variantes impossible.'),
        if (!variants.isLoading && list.isEmpty)
          Text(
            'Aucune variante : ajoutez au moins une taille ou une couleur pour que le produit soit commandable.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        for (final v in list)
          Row(
            children: [
              Container(
                width: 20,
                height: 20,
                decoration: BoxDecoration(
                  color: v.colorHex == null
                      ? MmColors.background
                      : Color(int.parse('FF${v.colorHex!.substring(1)}', radix: 16)),
                  shape: BoxShape.circle,
                  border: Border.all(color: MmColors.border),
                ),
              ),
              const SizedBox(width: MmSpace.s3),
              Expanded(
                child: InkWell(
                  onTap: () => _edit(context, ref, v, list.length),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(v.label.isEmpty ? v.sku : v.label, style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text(
                        [
                          v.sku,
                          if (v.priceFcfa != null) 'prix propre : ${v.priceFcfa} FCFA',
                          if (v.promoPriceFcfa != null) 'promo : ${v.promoPriceFcfa} FCFA',
                        ].join(' · '),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ),
              Switch(
                value: v.available,
                activeThumbColor: MmColors.tile,
                activeTrackColor: MmColors.success,
                onChanged: (on) => run(() => repo.saveVariant(v.withAvailability(on))),
              ),
              IconButton(
                tooltip: 'Retirer la variante',
                icon: const Icon(Icons.remove_circle_outline, color: MmColors.inkMuted),
                onPressed: () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: Text('Retirer ${v.sku} ?'),
                      content: const Text('Elle ne sera plus proposée mais restera dans l\'historique.'),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
                        TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Retirer')),
                      ],
                    ),
                  );
                  if (ok == true) await run(() => repo.archiveVariant(v.id!));
                },
              ),
            ],
          ),
      ],
    );
  }
}

class _VariantSheet extends ConsumerStatefulWidget {
  const _VariantSheet({
    required this.productId,
    required this.productSlug,
    required this.variant,
    required this.nextPosition,
  });

  final String productId;
  final String productSlug;
  final ProductVariant? variant;
  final int nextPosition;

  @override
  ConsumerState<_VariantSheet> createState() => _VariantSheetState();
}

class _VariantSheetState extends ConsumerState<_VariantSheet> {
  final _form = GlobalKey<FormState>();
  late final _size = TextEditingController(text: widget.variant?.size);
  late final _color = TextEditingController(text: widget.variant?.colorName);
  late final _hex = TextEditingController(text: widget.variant?.colorHex);
  late final _material = TextEditingController(text: widget.variant?.material);
  late final _vPrice = TextEditingController(text: widget.variant?.priceFcfa?.toString());
  late final _vPromo = TextEditingController(text: widget.variant?.promoPriceFcfa?.toString());
  late final _sku = TextEditingController(text: widget.variant?.sku ?? suggestSku(widget.productSlug, null, null));
  late bool _skuTouched = widget.variant != null;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_size, _color, _hex, _material, _sku, _vPrice, _vPromo]) {
      c.dispose();
    }
    super.dispose();
  }

  void _refreshSku() {
    if (!_skuTouched) _sku.text = suggestSku(widget.productSlug, _size.text, _color.text);
  }

  String? _nullable(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();

  Future<void> _save() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(catalogRepositoryProvider)
          .saveVariant(
            ProductVariant(
              id: widget.variant?.id,
              productId: widget.productId,
              sku: _sku.text,
              size: _nullable(_size),
              colorName: _nullable(_color),
              colorHex: _hex.text.trim().isEmpty ? null : normalizeHex(_hex.text),
              material: _nullable(_material),
              available: widget.variant?.available ?? true,
              position: widget.variant?.position ?? widget.nextPosition,
              priceFcfa: parseFcfa(_vPrice.text),
              promoPriceFcfa: parseFcfa(_vPromo.text),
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
              Text(
                widget.variant == null ? 'Nouvelle variante' : 'Modifier la variante',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: MmSpace.s4),
              if (_error != null) ...[
                MmBanner(kind: MmBannerKind.error, message: _error!),
                const SizedBox(height: MmSpace.s3),
              ],
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: MmTextField(
                      label: 'Taille',
                      hint: 'Ex. M',
                      controller: _size,
                      showLabelAbove: true,
                      onChanged: (_) => _refreshSku(),
                    ),
                  ),
                  const SizedBox(width: MmSpace.s3),
                  Expanded(
                    child: MmTextField(
                      label: 'Couleur',
                      hint: 'Ex. Blanc',
                      controller: _color,
                      showLabelAbove: true,
                      onChanged: (_) => _refreshSku(),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: MmSpace.s3),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: MmTextField(
                      label: 'Code couleur',
                      hint: '#FFFFFF',
                      controller: _hex,
                      showLabelAbove: true,
                      onChanged: (_) => setState(() {}),
                      validator: (v) =>
                          (v == null || v.trim().isEmpty || normalizeHex(v) != null) ? null : 'Format #RRGGBB',
                    ),
                  ),
                  const SizedBox(width: MmSpace.s3),
                  Expanded(
                    child: MmTextField(
                      label: 'Matière',
                      hint: 'Ex. coton',
                      controller: _material,
                      showLabelAbove: true,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: MmSpace.s3),
              MmTextField(
                label: 'Référence (SKU)',
                controller: _sku,
                showLabelAbove: true,
                onChanged: (v) {
                  _skuTouched = true;
                  final clean = v.toUpperCase().replaceAll(RegExp('[^A-Z0-9-]'), '');
                  if (clean != v) {
                    _sku.value = TextEditingValue(
                      text: clean,
                      selection: TextSelection.collapsed(offset: clean.length),
                    );
                  }
                },
                validator: (v) =>
                    RegExp(r'^[A-Z0-9]+(-[A-Z0-9]+)*$').hasMatch(v ?? '') ? null : 'Majuscules, chiffres et tirets.',
              ),
              const SizedBox(height: MmSpace.s3),
              Row(
                children: [
                  Expanded(
                    child: MmTextField(
                      label: 'Prix propre (facultatif)',
                      hint: 'Sinon celui de l’article',
                      controller: _vPrice,
                      keyboardType: TextInputType.number,
                      showLabelAbove: true,
                      validator: (v) => (v == null || v.trim().isEmpty || parseFcfa(v) != null) ? null : 'FCFA',
                    ),
                  ),
                  const SizedBox(width: MmSpace.s3),
                  Expanded(
                    child: MmTextField(
                      label: 'Promo propre (facultatif)',
                      controller: _vPromo,
                      keyboardType: TextInputType.number,
                      showLabelAbove: true,
                      validator: (v) {
                        if (v == null || v.trim().isEmpty) return null;
                        final promo = parseFcfa(v), price = parseFcfa(_vPrice.text);
                        if (promo == null) return 'FCFA';
                        if (price != null && promo >= price) return 'Inférieur au prix';
                        return null;
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: MmSpace.s4),
              MmButton(label: 'Enregistrer', loading: _saving, onPressed: _saving ? null : _save),
            ],
          ),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
class _MediaTile extends ConsumerStatefulWidget {
  const _MediaTile({required this.product});

  final ProductDetail product;

  @override
  ConsumerState<_MediaTile> createState() => _MediaTileState();
}

class _MediaTileState extends ConsumerState<_MediaTile> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() action, [String? success]) async {
    setState(() => _busy = true);
    try {
      await action();
      ref
        ..invalidate(adminMediaProvider(widget.product.id))
        ..invalidate(adminProductsProvider);
      if (success != null && mounted) MmToast.show(context, success, kind: MmBannerKind.success);
    } on CatalogFailure catch (e) {
      if (mounted) MmToast.show(context, e.message, kind: MmBannerKind.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _add(List<ProductMedia> current) async {
    final choice = await showModalBottomSheet<(ImageSource, MediaKind, String?)>(
      context: context,
      showDragHandle: true,
      backgroundColor: MmColors.tile,
      builder: (_) => _AddMediaSheet(productId: widget.product.id),
    );
    if (choice == null) return;
    final (source, kind, variantId) = choice;
    // Photo réduite à 1600 px (JPEG 85 %) : légère sur les réseaux mobiles.
    final file = await ImagePicker().pickImage(source: source, maxWidth: 1600, maxHeight: 1600, imageQuality: 85);
    if (file == null) return;
    await _run(() async {
      await ref
          .read(catalogRepositoryProvider)
          .uploadMedia(
            productId: widget.product.id,
            bytes: await file.readAsBytes(),
            extension: file.name.contains('.') ? file.name.split('.').last : 'jpg',
            kind: kind,
            variantId: variantId,
            altText: widget.product.name,
            position: (current.isEmpty ? 0 : current.last.position) + 1,
          );
    }, 'Photo ajoutée');
  }

  @override
  Widget build(BuildContext context) {
    final media = ref.watch(adminMediaProvider(widget.product.id));
    final list = media.value ?? const <ProductMedia>[];
    final repo = ref.read(catalogRepositoryProvider);

    return MmTile(
      title: '${personalizationEnabled(ref) ? 'Photos et vues' : 'Photos'} (${list.length})',
      icon: Icons.photo_library_outlined,
      trailing: TextButton.icon(
        onPressed: _busy ? null : () => _add(list),
        icon: const Icon(Icons.add_a_photo_outlined, size: 18),
        label: const Text('Ajouter'),
      ),
      children: [
        if (_busy || media.isLoading) const LinearProgressIndicator(color: MmColors.primary),
        if (list.isEmpty && !media.isLoading)
          Text(
            'Aucune photo. La première photo sert de vignette dans la boutique.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        if (list.isNotEmpty)
          GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: MmSpace.s2,
            crossAxisSpacing: MmSpace.s2,
            children: [
              for (var i = 0; i < list.length; i++)
                _MediaCell(
                  media: list[i],
                  url: repo.publicUrl(list[i].path),
                  isThumb: i == 0,
                  onMakeThumb: i == 0 || _busy
                      ? null
                      : () => _run(() => repo.swapMediaPositions(list[i], list[0]), 'Vignette changée'),
                  onDelete: _busy
                      ? null
                      : () async {
                          final ok = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: const Text('Supprimer cette photo ?'),
                              actions: [
                                TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
                                TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Supprimer')),
                              ],
                            ),
                          );
                          if (ok == true) await _run(() => repo.deleteMedia(list[i]), 'Photo supprimée');
                        },
                ),
            ],
          ),
      ],
    );
  }
}

class _MediaCell extends StatelessWidget {
  const _MediaCell({required this.media, required this.url, required this.isThumb, this.onMakeThumb, this.onDelete});

  final ProductMedia media;
  final String url;
  final bool isThumb;
  final VoidCallback? onMakeThumb;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '${media.kind.label}${isThumb ? ', vignette' : ''}',
      child: PopupMenuButton<String>(
        tooltip: 'Actions sur la photo',
        onSelected: (v) => v == 'thumb' ? onMakeThumb?.call() : onDelete?.call(),
        itemBuilder: (_) => [
          if (onMakeThumb != null) const PopupMenuItem(value: 'thumb', child: Text('Utiliser comme vignette')),
          const PopupMenuItem(value: 'delete', child: Text('Supprimer')),
        ],
        child: Stack(
          fit: StackFit.expand,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(MmRadius.md),
              child: media.kind == MediaKind.model3d
                  ? const ColoredBox(
                      color: MmColors.background,
                      child: Center(child: Text('3D')),
                    )
                  : Image.network(
                      url,
                      fit: BoxFit.cover,
                      cacheWidth: 360,
                      errorBuilder: (_, _, _) => const ColoredBox(color: MmColors.background),
                    ),
            ),
            Positioned(
              left: 4,
              bottom: 4,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: isThumb ? MmColors.primary : MmColors.tile.withValues(alpha: 0.9),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  isThumb ? 'Vignette' : media.kind.label,
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: MmColors.ink),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AddMediaSheet extends ConsumerStatefulWidget {
  const _AddMediaSheet({required this.productId});

  final String productId;

  @override
  ConsumerState<_AddMediaSheet> createState() => _AddMediaSheetState();
}

class _AddMediaSheetState extends ConsumerState<_AddMediaSheet> {
  MediaKind _kind = MediaKind.photo;
  String? _variantId;

  @override
  Widget build(BuildContext context) {
    final variants = ref.watch(adminVariantsProvider(widget.productId)).value ?? const <ProductVariant>[];
    final personalization = personalizationEnabled(ref);
    return Padding(
      padding: const EdgeInsets.fromLTRB(MmSizes.pageGutter, 0, MmSizes.pageGutter, MmSpace.s4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Ajouter une photo', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: MmSpace.s3),
          // Vues par face : utiles à la personnalisation seulement (D20).
          if (personalization) ...[
            DropdownButtonFormField<MediaKind>(
              initialValue: _kind,
              decoration: const InputDecoration(labelText: 'Type de vue'),
              items: [
                for (final k in MediaKind.values.where((k) => k != MediaKind.model3d))
                  DropdownMenuItem(value: k, child: Text(k.label)),
              ],
              onChanged: (v) => setState(() => _kind = v ?? MediaKind.photo),
            ),
            const SizedBox(height: MmSpace.s3),
          ],
          DropdownButtonFormField<String?>(
            initialValue: _variantId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Variante'),
            items: [
              const DropdownMenuItem(value: null, child: Text('Toutes les variantes')),
              for (final v in variants) DropdownMenuItem(value: v.id, child: Text(v.label.isEmpty ? v.sku : v.label)),
            ],
            onChanged: (v) => setState(() => _variantId = v),
          ),
          const SizedBox(height: MmSpace.s4),
          MmButton(
            label: 'Prendre une photo',
            icon: Icons.photo_camera_outlined,
            onPressed: () => Navigator.pop(context, (ImageSource.camera, _kind, _variantId)),
          ),
          const SizedBox(height: MmSpace.s2),
          MmButton(
            label: 'Choisir dans la galerie',
            icon: Icons.photo_library_outlined,
            variant: MmButtonVariant.secondary,
            onPressed: () => Navigator.pop(context, (ImageSource.gallery, _kind, _variantId)),
          ),
          if (personalization) ...[
            const SizedBox(height: MmSpace.s2),
            Text(
              'Les modèles 3D (.glb) s\'ajoutent depuis l\'admin Web.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}

/// Montant en FCFA saisi (espaces et séparateurs ignorés) ; null si vide ou invalide.
int? parseFcfa(String input) {
  final digits = input.replaceAll(RegExp(r'[\s\u202f.,]'), '');
  if (digits.isEmpty || !RegExp(r'^\d{1,9}$').hasMatch(digits)) return null;
  return int.parse(digits);
}

String _day(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

/// Tailles proposées pour la création automatique des variantes.
const autoSizes = ['S', 'M', 'L', 'XL', 'XXL', 'XXXL', 'XXXXL'];

/// Choix des tailles (toutes cochées) et, au besoin, d'une couleur commune.
class SizeVariantsSheet extends StatefulWidget {
  const SizeVariantsSheet({super.key});

  @override
  State<SizeVariantsSheet> createState() => _SizeVariantsSheetState();
}

class _SizeVariantsSheetState extends State<SizeVariantsSheet> {
  final _selected = {...autoSizes};
  final _color = TextEditingController();

  @override
  void dispose() {
    _color.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Text('Créer les tailles', style: Theme.of(context).textTheme.titleLarge),
        const Text('Une variante par taille cochée ; les tailles déjà présentes sont ignorées.'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final s in autoSizes)
              FilterChip(
                key: ValueKey('size-$s'),
                label: Text(s),
                selected: _selected.contains(s),
                selectedColor: MmColors.primary,
                onSelected: (on) => setState(() => on ? _selected.add(s) : _selected.remove(s)),
              ),
          ],
        ),
        TextField(
          controller: _color,
          decoration: const InputDecoration(
            labelText: 'Couleur commune (facultatif)',
            hintText: 'Ex. Noir',
            border: OutlineInputBorder(),
          ),
        ),
        FilledButton(
          key: const ValueKey('size-variants-create'),
          style: FilledButton.styleFrom(
            backgroundColor: MmColors.primary,
            foregroundColor: MmColors.onPrimary,
            minimumSize: const Size.fromHeight(48),
            shape: const StadiumBorder(),
          ),
          onPressed: _selected.isEmpty
              ? null
              : () => Navigator.pop(context, (
                  sizes: [
                    for (final s in autoSizes)
                      if (_selected.contains(s)) s,
                  ],
                  color: _color.text.trim().isEmpty ? null : _color.text.trim(),
                )),
          child: Text('Créer ${_selected.length} variante${_selected.length > 1 ? 's' : ''}'),
        ),
      ],
    ),
  );
}

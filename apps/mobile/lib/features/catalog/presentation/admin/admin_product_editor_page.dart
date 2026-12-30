import 'dart:typed_data';

import '../../../../design_system/components/mm_image_viewer.dart';
import '../../../../design_system/components/mm_rich_text.dart';
import '../../../admin/data/console_settings.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/supabase/providers.dart';
import '../../../../design_system/components/mm_banner.dart';
import '../../../../design_system/components/mm_button.dart';
import '../../../../design_system/components/mm_text_field.dart';
import '../../../../design_system/components/mm_tile.dart';
import '../../../../design_system/components/mm_toast.dart';
import '../../../../design_system/tokens.g.dart';
import '../../data/catalog_repository.dart';
import '../../domain/catalog_helpers.dart';
import 'admin_catalog_page.dart';
import 'brand_field.dart';
import 'catalog_admin_providers.dart';
import 'choices_editor.dart';
import 'category_items.dart';
import 'admin_stock_list.dart' show StockBoxes, StockSheet;
import '../../../purchases/presentation/product_cost_tile.dart';
import '../../../shops/shops.dart';
import '../shop/shop_providers.dart' show shopCatalogProvider;
import '../../../../design_system/components/mm_v2.dart';

/// Fiche produit de l'admin Android (création et modification). Pas de maquette dédiée :
/// composants validés (tuiles UI-01, barre d'actions UI-02), comme la fiche de l'admin Web.
class AdminProductEditorPage extends ConsumerWidget {
  const AdminProductEditorPage({super.key, required this.productId, this.seller = false});

  static const route = '/admin/catalogue/produit/:id';
  static String routeFor(String? id) => '/admin/catalogue/produit/${id ?? 'nouveau'}';

  /// Même fiche dans « Mes articles » : le vendeur modifie ses propres articles (contrôle par la base).
  static const sellerRoute = '/ma-boutique/article/:id';
  static String sellerRouteFor(String? id) => '/ma-boutique/article/${id ?? 'nouveau'}';

  /// null = nouveau produit.
  final String? productId;
  final bool seller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (productId == null) return _Editor(product: null, options: null, seller: seller);
    final product = ref.watch(adminProductProvider(productId!));
    final options = ref.watch(adminOptionsProvider(productId!));
    return switch ((product, options)) {
      (AsyncData(value: final p), AsyncData(value: final o)) => _Editor(
        key: ValueKey(p.id),
        product: p,
        options: o,
        seller: seller,
      ),
      (AsyncError(:final error), _) || (_, AsyncError(:final error)) => Scaffold(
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
  const _Editor({super.key, required this.product, required this.options, required this.seller});

  final ProductDetail? product;
  final ProductOptions? options;
  final bool seller;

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

  /// Lot C3 : catégorie obligatoire pour publier ; un article déjà en ligne sans catégorie la reçoit à sa
  /// prochaine modification.
  bool _publishing = false;
  bool get _categoryRequired => _publishing || _product?.status == PublicationStatus.published;
  late Brand? _brand = widget.product?.brand;
  late bool _slugTouched = widget.product != null;
  bool _saving = false;
  String? _error;

  /// Choix du client, prix par combinaison et caractéristiques selon le type de produit (B72, maquettes V6).
  late final ChoicesController _choices = ChoicesController(widget.options)..addListener(_onChoices);

  /// Type de produit dont le modèle a été appliqué.
  String? _templateFor;

  void _onChoices() {
    if (mounted) setState(() {});
  }

  final _startStock = TextEditingController();
  final _startThreshold = TextEditingController();
  final _scroll = ScrollController();

  /// Photos choisies avant la création, envoyées dès que l'article existe.
  List<NewPhoto> _photos = const [];

  ProductDetail? get _product => widget.product;
  bool get _seller => widget.seller;

  /// Le vendeur tient lui-même le stock de ses articles ; dans la console, c'est la permission « Stock ».
  bool _canStock(Set<String>? permissions) => _seller || (permissions?.contains('stock.manage') ?? false);

  void _refreshLists() {
    ref.invalidate(adminProductsProvider);
    if (_seller) {
      ref.invalidate(myShopProductsProvider);
      // La boutique du client montre l'article publié (ou ne le montre plus) sans attendre.
      ref.read(shopCatalogProvider.notifier).refresh().ignore();
    }
  }

  @override
  void dispose() {
    _choices
      ..removeListener(_onChoices)
      ..dispose();
    _startStock.dispose();
    _startThreshold.dispose();
    _scroll.dispose();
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
    brand: _brand,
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

  /// Contrôle tout le formulaire et montre le premier champ à corriger.
  bool _valid() {
    final wrong = _form.currentState?.validateGranularly() ?? const <FormFieldState<Object?>>{};
    if (wrong.isEmpty) return true;
    Scrollable.ensureVisible(wrong.first.context, alignment: 0.3, duration: const Duration(milliseconds: 250)).ignore();
    return false;
  }

  void _fail(String message) {
    if (!mounted) return;
    setState(() => _error = message);
    if (_scroll.hasClients) {
      _scroll.animateTo(0, duration: const Duration(milliseconds: 250), curve: Curves.easeOut).ignore();
    }
  }

  /// Envoie les photos choisies ; renvoie le nombre de photos qui ne sont pas passées.
  Future<int> _sendPhotos(String id) async {
    final repo = ref.read(catalogRepositoryProvider);
    var failed = 0;
    for (final (i, photo) in _photos.indexed) {
      try {
        await repo.uploadMedia(
          productId: id,
          bytes: photo.bytes,
          extension: photo.extension,
          kind: MediaKind.photo,
          altText: _name.text.trim(),
          position: i + 1,
        );
      } catch (_) {
        failed++;
      }
    }
    return failed;
  }

  Future<void> _run(Future<void> Function() action, String success) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await action();
      _refreshLists();
      if (mounted) MmToast.show(context, success, kind: MmBannerKind.success);
    } on CatalogFailure catch (e) {
      _fail(e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Marque proposée : créée seulement si l'article est enregistré.
  Future<void> _sendBrand() async {
    final b = _brand;
    if (b == null || b.id != null) return;
    final sent = await ref.read(catalogRepositoryProvider).proposeBrand(b.name);
    ref.invalidate(brandChoicesProvider);
    if (mounted) setState(() => _brand = sent);
  }

  Future<void> _save() async {
    _publishing = false;
    if (!_valid()) {
      if (_categoryRequired && _categoryId == null) _fail(noCategoryMessage);
      return;
    }
    final repo = ref.read(catalogRepositoryProvider);
    final missing = _choices.missingRequired;
    if (missing != null) {
      _fail('Indiquez « $missing » : obligatoire pour ce type de produit.');
      return;
    }
    if (_choices.combinationCount > 300) {
      _fail('Trop de combinaisons : 300 au plus. Retirez des valeurs.');
      return;
    }
    final choices = _choices.choicesForSave();
    final prices = _choices.pricesForSave();
    final features = _choices.featuresForSave();
    final canStock = _canStock(ref.read(myPermissionsProvider).value);
    final shop = _seller ? await ref.read(myShopProvider.future).then((s) => s, onError: (_) => null) : null;
    if (_seller && shop == null) {
      _fail('Votre boutique n’a pas pu être lue. Vérifiez votre connexion et réessayez.');
      return;
    }
    await _run(() async {
      await _sendBrand();
      if (_product == null) {
        final id = await repo.createProductFull(
          _draft(),
          choices: choices,
          prices: prices,
          features: features,
          stock: canStock ? int.tryParse(_startStock.text.trim()) ?? 0 : 0,
          threshold: canStock ? int.tryParse(_startThreshold.text.trim()) ?? 0 : 0,
          shopId: shop?.id,
        );
        final failed = await _sendPhotos(id);
        if (mounted) {
          if (failed > 0) {
            MmToast.show(
              context,
              '$failed photo${failed > 1 ? 's' : ''} à renvoyer : la connexion a coupé.',
              kind: MmBannerKind.warning,
            );
          }
          context.pushReplacement(
            _seller ? AdminProductEditorPage.sellerRouteFor(id) : AdminProductEditorPage.routeFor(id),
          );
        }
      } else {
        _seller
            ? await repo.saveShopProduct(_product!.id, _draft())
            : await repo.updateProduct(_product!.id, _draft().toRow());
        await repo.setProductChoices(_product!.id, choices: choices, prices: prices);
        await repo.setProductFeatures(_product!.id, features);
        ref
          ..invalidate(adminProductProvider(_product!.id))
          ..invalidate(adminOptionsProvider(_product!.id))
          ..invalidate(stockOverviewProvider);
      }
    }, _product == null ? '$_word créé en brouillon : vérifiez puis publiez' : '$_word enregistré');
  }

  Future<void> _setStatus(PublicationStatus next) async {
    _publishing = next == PublicationStatus.published;
    if (!_valid()) {
      if (_publishing && _categoryId == null) _fail(noCategoryMessage);
      return;
    }
    final repo = ref.read(catalogRepositoryProvider);
    await _run(
      () async {
        await _sendBrand();
        _seller
            ? await repo.saveShopProduct(_product!.id, _draft(), status: next)
            : await repo.updateProduct(_product!.id, {..._draft().toRow(), 'status': next.name});
        ref.invalidate(adminProductProvider(_product!.id));
      },
      switch (next) {
        PublicationStatus.published =>
          _seller ? 'Article publié : il est en vente' : 'Produit publié : visible dans la boutique',
        PublicationStatus.draft => '$_word repassé en brouillon',
        PublicationStatus.archived => '$_word archivé',
      },
    );
  }

  Future<void> _deleteOrArchive() async {
    final p = _product!;
    final isDraft = p.status == PublicationStatus.draft;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isDraft ? 'Supprimer ce brouillon ?' : 'Archiver cet article ?'),
        content: Text(
          isDraft
              ? 'L’article, ses options et ses photos seront supprimés définitivement.'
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
        final repo = ref.read(catalogRepositoryProvider);
        _seller ? await repo.deleteShopProduct(p.id) : await repo.deleteDraftProduct(p.id);
        if (mounted) context.pop();
      }, 'Brouillon supprimé');
    } else {
      await _setStatus(PublicationStatus.archived);
    }
  }

  String get _word => _seller ? 'Article' : 'Produit';

  Widget _hint(String t) => Text(t, style: const TextStyle(fontSize: 12.5, color: MmColors.inkMuted));

  /// Stock de l'article : en stock, réservé, disponible ; réception, inventaire et seuil (maquette SG-M-Article).
  Widget _stockTile(ProductDetail? p) {
    final canStock = _canStock(ref.watch(myPermissionsProvider).value);
    final o = widget.options;
    if (p == null || o == null) {
      return MmTile(
        title: 'Stock',
        icon: Icons.inventory_2_outlined,
        children: [
          if (canStock)
            Row(
              children: [
                Expanded(
                  child: MmTextField(
                    key: const ValueKey('start-stock'),
                    label: 'Stock de départ',
                    hint: '0',
                    controller: _startStock,
                    keyboardType: TextInputType.number,
                    showLabelAbove: true,
                  ),
                ),
                const SizedBox(width: MmSpace.s2),
                Expanded(
                  child: MmTextField(
                    key: const ValueKey('start-threshold'),
                    label: 'Seuil d’alerte',
                    hint: '0',
                    controller: _startThreshold,
                    keyboardType: TextInputType.number,
                    showLabelAbove: true,
                  ),
                ),
              ],
            )
          else
            _hint('Le stock se saisit dans Stock (permission « Stock »). L’article démarre à 0.'),
          _hint('Un seul stock pour l’article : chaque commande retire sa quantité, quel que soit le choix du client.'),
        ],
      );
    }
    final row = StockRow(
      productId: p.id,
      productName: p.name,
      onHand: o.onHand,
      reserved: o.reserved,
      available: o.available,
      threshold: o.threshold,
      alert: o.available < 0
          ? StockAlert.shortage
          : o.available == 0
          ? StockAlert.out
          : o.available <= o.threshold
          ? StockAlert.reorder
          : StockAlert.ok,
      colors: o.colors.length,
      sizes: o.sizes.length,
    );
    Future<void> open() async {
      final changed = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        backgroundColor: MmColors.tile,
        builder: (_) => StockSheet(row: row, canManage: canStock),
      );
      if (changed ?? false) {
        ref
          ..invalidate(adminOptionsProvider(p.id))
          ..invalidate(stockOverviewProvider);
        if (mounted) MmToast.show(context, 'Stock mis à jour', kind: MmBannerKind.success);
      }
    }

    return MmTile(
      title: 'Stock',
      icon: Icons.inventory_2_outlined,
      children: [
        StockBoxes(onHand: o.onHand, reserved: o.reserved, threshold: o.threshold),
        Text('Seuil d’alerte : ${o.threshold}', style: const TextStyle(fontSize: 13.5, color: MmColors.inkMuted)),
        OutlinedButton.icon(
          key: const ValueKey('editor-stock'),
          onPressed: open,
          icon: Icon(canStock ? Icons.add : Icons.history, size: 18),
          label: Text(canStock ? 'Réception, inventaire, seuil' : 'Historique'),
        ),
        _hint('Un seul stock pour l’article : chaque commande retire sa quantité, quel que soit le choix du client.'),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final categories = ref.watch(adminCategoriesProvider).value ?? const <CatalogCategory>[];
    final p = _product;
    // Modèle du type de produit : choix et caractéristiques proposés (B72).
    final template = _categoryId == null ? TypeTemplate.empty : ref.watch(categoryTemplateProvider(_categoryId!)).value;
    if (template != null && _templateFor != (_categoryId ?? '')) {
      _choices.applyTemplate(template, replace: p == null);
      _templateFor = _categoryId ?? '';
    }
    if (_seller) ref.watch(myShopProvider); // garde la boutique lue pendant la saisie
    return Scaffold(
      appBar: AppBar(
        title: Text(
          p == null ? (_seller ? 'Nouvel article' : 'Nouveau produit') : p.name,
          overflow: TextOverflow.ellipsis,
        ),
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
        // Pas de liste paresseuse : tous les champs sont contrôlés, même hors de l'écran.
        child: SingleChildScrollView(
          controller: _scroll,
          padding: const EdgeInsets.all(MmSizes.pageGutter),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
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
              if (p != null)
                _MediaTile(product: p, colors: [for (final c in widget.options!.colors) c.name])
              else
                _NewPhotosTile(photos: _photos, busy: _saving, onChanged: (list) => setState(() => _photos = list)),
              const SizedBox(height: MmSpace.s4),
              MmTile(
                title: _word,
                icon: Icons.info_outline,
                children: [
                  MmTextField(
                    label: _seller ? 'Nom de l’article' : 'Nom du produit',
                    hint: 'Ex. Robe longue brodée',
                    controller: _name,
                    showLabelAbove: true,
                    onChanged: (v) {
                      if (!_slugTouched) _slug.text = slugify(v);
                    },
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? (_seller ? 'Indiquez le nom de l’article.' : 'Indiquez le nom du produit.')
                        : null,
                  ),
                  MmTextField(
                    label: 'Prix de vente (FCFA)',
                    hint: 'Ex. 5000',
                    controller: _price,
                    keyboardType: TextInputType.number,
                    showLabelAbove: true,
                    onChanged: (_) => setState(() {}),
                    validator: (v) =>
                        (v == null || v.trim().isEmpty || parseFcfa(v) != null) ? null : 'Montant en FCFA.',
                  ),
                  if (parseFcfa(_price.text) == null) _hint('Sans prix, l’article n’est pas mis en vente.'),
                  DropdownButtonFormField<String?>(
                    initialValue: categories.any((c) => c.id == _categoryId) ? _categoryId : null,
                    isExpanded: true,
                    key: const ValueKey('product-category'),
                    decoration: const InputDecoration(labelText: 'Type de produit *'),
                    items: [
                      const DropdownMenuItem(value: null, child: Text('Sans catégorie')),
                      ...categoryItems(categories, status: true),
                    ],
                    validator: (v) => v == null && _categoryRequired ? 'Obligatoire pour publier' : null,
                    onChanged: (v) => setState(() => _categoryId = v),
                  ),
                  _hint('Le type décide des choix et des caractéristiques proposés plus bas.'),
                  BrandField(
                    brand: _brand,
                    canPropose: _seller && (ref.watch(marketplaceInfoProvider).value?.brandProposals ?? false),
                    onChanged: (b) => setState(() => _brand = b),
                  ),
                  if (!_seller)
                    MmTextField(
                      label: 'Adresse web',
                      controller: _slug,
                      showLabelAbove: true,
                      onChanged: (_) => _slugTouched = true,
                      validator: (v) => RegExp(r'^[a-z0-9]+(-[a-z0-9]+)*$').hasMatch(v ?? '')
                          ? null
                          : 'Lettres minuscules, chiffres et tirets uniquement.',
                    ),
                  if (!_seller)
                    MmTextField(
                      label: 'Famille (facultatif)',
                      hint: 'Ex. textile, accessoire, objet',
                      controller: _kind,
                      showLabelAbove: true,
                    ),
                  MmRichTextField(
                    label: 'Description',
                    hint: 'Matière, coupe, conseils d\'entretien…',
                    controller: _description,
                    maxLength: 4000,
                  ),
                ],
              ),
              const SizedBox(height: MmSpace.s4),
              _stockTile(p),
              const SizedBox(height: MmSpace.s4),
              ChoicesTile(
                controller: _choices,
                basePrice: parseFcfa(_price.text),
                palette: consoleSettings(ref).palette,
              ),
              const SizedBox(height: MmSpace.s4),
              FeaturesTile(controller: _choices),
              if (_choices.template.features.isNotEmpty || _choices.extraFeatures.isNotEmpty)
                const SizedBox(height: MmSpace.s4),
              MmTile(
                title: 'Promotion',
                icon: Icons.sell_outlined,
                children: [
                  MmTextField(
                    label: 'Prix promotionnel (FCFA)',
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
                          style: _dateButton,
                          icon: const Icon(Icons.event_outlined, size: 18),
                          label: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(_promoStart == null ? 'Début : immédiat' : 'Début : ${_day(_promoStart!)}'),
                          ),
                          onPressed: () => _pickDate(start: true),
                        ),
                      ),
                      const SizedBox(width: MmSpace.s2),
                      Expanded(
                        child: OutlinedButton.icon(
                          style: _dateButton,
                          icon: const Icon(Icons.event_busy_outlined, size: 18),
                          label: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              _promoEnd == null
                                  ? 'Fin : sans limite'
                                  : 'Fin : ${_day(_promoEnd!.subtract(const Duration(days: 1)))}',
                            ),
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
                ],
              ),
              if (p != null && !_seller) ...[
                const SizedBox(height: MmSpace.s4),
                ProductCostTile(productId: p.id),
                ProductReceiptsTile(productId: p.id),
              ],
            ],
          ),
        ),
      ),
      bottomNavigationBar: MmActionBar(
        children: [
          MmButton(
            label: p == null ? (_seller ? 'Créer l’article' : 'Créer le produit') : 'Enregistrer',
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
/// Photo choisie avant que l'article existe.
typedef NewPhoto = ({Uint8List bytes, String extension});

/// Une photo prise, ou plusieurs choisies à la fois dans la galerie ; vide si annulé.
/// Réduites à 1600 px (JPEG 85 %) : légères sur les réseaux mobiles.
Future<List<NewPhoto>> _pickPhotos(BuildContext context, {required bool camera}) async {
  try {
    final picker = ImagePicker();
    final files = camera
        ? [?await picker.pickImage(source: ImageSource.camera, maxWidth: 1600, maxHeight: 1600, imageQuality: 85)]
        : await picker.pickMultiImage(maxWidth: 1600, maxHeight: 1600, imageQuality: 85);
    return [
      for (final f in files)
        (bytes: await f.readAsBytes(), extension: f.name.contains('.') ? f.name.split('.').last.toLowerCase() : 'jpg'),
    ];
  } catch (_) {
    if (context.mounted) {
      MmToast.show(context, 'Photo illisible. Choisissez-en une autre.', kind: MmBannerKind.error);
    }
    return const [];
  }
}

/// Photos d'un nouvel article : choisies tout de suite, envoyées à la création. La première sert de vignette.
class _NewPhotosTile extends StatelessWidget {
  const _NewPhotosTile({required this.photos, required this.busy, required this.onChanged});

  final List<NewPhoto> photos;
  final bool busy;
  final ValueChanged<List<NewPhoto>> onChanged;

  Future<void> _add(BuildContext context, {required bool camera}) async {
    final added = await _pickPhotos(context, camera: camera);
    if (added.isNotEmpty) onChanged([...photos, ...added]);
  }

  @override
  Widget build(BuildContext context) => MmTile(
    title: 'Photos (${photos.length})',
    icon: Icons.photo_library_outlined,
    children: [
      if (photos.isNotEmpty)
        GridView.count(
          crossAxisCount: 3,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: MmSpace.s2,
          crossAxisSpacing: MmSpace.s2,
          children: [
            for (final (i, photo) in photos.indexed)
              Stack(
                key: ValueKey('new-photo-$i'),
                fit: StackFit.expand,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(MmRadius.md),
                    child: Image.memory(
                      photo.bytes,
                      fit: BoxFit.cover,
                      cacheWidth: 360,
                      semanticLabel: i == 0 ? 'Vignette' : 'Photo ${i + 1}',
                      errorBuilder: (_, _, _) => const ColoredBox(color: MmColors.background),
                    ),
                  ),
                  Positioned(
                    right: 0,
                    top: 0,
                    child: IconButton(
                      tooltip: 'Retirer la photo ${i + 1}',
                      style: IconButton.styleFrom(
                        backgroundColor: MmColors.ink.withValues(alpha: 0.6),
                        foregroundColor: Colors.white,
                        minimumSize: const Size.square(32),
                        padding: EdgeInsets.zero,
                      ),
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: busy ? null : () => onChanged([...photos]..removeAt(i)),
                    ),
                  ),
                  if (i == 0)
                    Positioned(
                      left: 4,
                      bottom: 4,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(color: MmColors.primary, borderRadius: BorderRadius.circular(999)),
                        child: const Text(
                          'Vignette',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: MmColors.onPrimary),
                        ),
                      ),
                    ),
                ],
              ),
          ],
        ),
      Flex(
        direction: mmBigText(context) ? Axis.vertical : Axis.horizontal,
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: mmBigText(context) ? CrossAxisAlignment.stretch : CrossAxisAlignment.center,
        spacing: MmSpace.s2,
        children: [
          Flexible(
            flex: mmBigText(context) ? 0 : 1,
            fit: mmBigText(context) ? FlexFit.loose : FlexFit.tight,
            child: OutlinedButton.icon(
              key: const ValueKey('new-photos-gallery'),
              onPressed: busy ? null : () => _add(context, camera: false),
              icon: const Icon(Icons.photo_library_outlined, size: 18),
              label: const FittedBox(
                fit: BoxFit.scaleDown,
                child: Text('Galerie', maxLines: 1, style: TextStyle(fontSize: 14)),
              ),
            ),
          ),
          Flexible(
            flex: mmBigText(context) ? 0 : 1,
            fit: mmBigText(context) ? FlexFit.loose : FlexFit.tight,
            child: OutlinedButton.icon(
              key: const ValueKey('new-photos-camera'),
              onPressed: busy ? null : () => _add(context, camera: true),
              icon: const Icon(Icons.photo_camera_outlined, size: 18),
              label: const FittedBox(
                fit: BoxFit.scaleDown,
                child: Text('Appareil photo', maxLines: 1, style: TextStyle(fontSize: 14)),
              ),
            ),
          ),
        ],
      ),
      Text(
        photos.isEmpty
            ? 'La première photo sert de vignette dans la boutique.'
            : 'Elles partent quand vous touchez « Créer ».',
        style: const TextStyle(fontSize: 12.5, color: MmColors.inkMuted),
      ),
    ],
  );
}

class _MediaTile extends ConsumerStatefulWidget {
  const _MediaTile({required this.product, required this.colors});

  final ProductDetail product;

  /// Couleurs enregistrées de l'article : chaque photo peut être rattachée à l'une d'elles (D73).
  final List<String> colors;

  @override
  ConsumerState<_MediaTile> createState() => _MediaTileState();
}

class _MediaTileState extends ConsumerState<_MediaTile> {
  /// Photos envoyées et total, pendant un envoi.
  (int, int)? _sending;
  bool _busy = false;
  // Glisser-déposer : ordre affiché pendant le déplacement, enregistré au lâcher.
  List<String>? _order;
  String? _dragging;
  // Sélection de plusieurs photos à supprimer ensemble.
  bool _selecting = false;
  final _selected = <String>{};

  /// La photo lâchée prend la place de celle sous le doigt ; l'ordre complet est enregistré en une fois.
  Future<void> _dropOn(List<ProductMedia> saved, List<ProductMedia> shown, String draggedId, String targetId) async {
    setState(() => _dragging = null);
    final ids = [for (final m in shown) m.id];
    final from = ids.indexOf(draggedId);
    final to = ids.indexOf(targetId);
    if (from < 0 || to < 0 || from == to) return;
    ids.insert(to, ids.removeAt(from));
    setState(() => _order = ids);
    await _run(
      () => ref.read(catalogRepositoryProvider).reorderMedia(widget.product.id, ids),
      to == 0 ? 'Ordre enregistré : nouvelle vignette' : 'Ordre des photos enregistré',
    );
    if (mounted) setState(() => _order = null);
  }

  Future<void> _deleteSelected(List<ProductMedia> list) async {
    final ids = [
      for (final m in list)
        if (_selected.contains(m.id)) m.id,
    ];
    if (ids.isEmpty) return;
    final n = ids.length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Supprimer $n photo${n > 1 ? 's' : ''} ?'),
        content: const Text('Cette action est définitive.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          TextButton(
            key: const ValueKey('media-delete-confirm'),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _run(() async {
      await ref.read(catalogRepositoryProvider).deleteMediaMany(widget.product.id, ids);
    }, '$n photo${n > 1 ? 's' : ''} supprimée${n > 1 ? 's' : ''}');
    if (mounted) {
      setState(() {
        _selected.clear();
        _selecting = false;
      });
    }
  }

  Future<void> _run(Future<void> Function() action, [String? success]) async {
    setState(() => _busy = true);
    try {
      await action();
      ref
        ..invalidate(adminMediaProvider(widget.product.id))
        ..invalidate(adminVariantsProvider(widget.product.id))
        ..invalidate(adminOptionsProvider(widget.product.id))
        ..invalidate(adminProductsProvider);
      if (success != null && mounted) MmToast.show(context, success, kind: MmBannerKind.success);
    } on CatalogFailure catch (e) {
      if (mounted) MmToast.show(context, e.message, kind: MmBannerKind.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _add(List<ProductMedia> current) async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      backgroundColor: MmColors.tile,
      builder: (_) => const _PhotoSourceSheet(),
    );
    if (source == null || !mounted) return;
    final photos = await _pickPhotos(context, camera: source == ImageSource.camera);
    if (photos.isEmpty || !mounted) return;
    // Aperçu et couleur montrée ; sans couleur, une seule photo part tout de suite.
    String? color;
    if (photos.length > 1 || widget.colors.isNotEmpty) {
      final r = await showModalBottomSheet<(String?,)>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        backgroundColor: MmColors.tile,
        builder: (_) => _AddPhotosSheet(photos: photos, colors: widget.colors),
      );
      if (r == null || !mounted) return;
      color = r.$1;
    }
    final variants = await ref.read(adminVariantsProvider(widget.product.id).future);
    final variantId = color == null
        ? null
        : variants.where((v) => (v.colorName ?? '').toLowerCase() == color!.toLowerCase()).firstOrNull?.id;
    if (!mounted) return;
    var sent = 0;
    setState(() => _sending = (0, photos.length));
    await _run(() async {
      for (final p in photos) {
        try {
          await ref
              .read(catalogRepositoryProvider)
              .uploadMedia(
                productId: widget.product.id,
                bytes: p.bytes,
                extension: p.extension,
                kind: MediaKind.photo,
                variantId: variantId,
                altText: color == null ? widget.product.name : '${widget.product.name}, $color',
                position: (current.isEmpty ? 0 : current.last.position) + 1 + sent,
              );
        } on CatalogFailure catch (e) {
          if (sent == 0) rethrow;
          throw CatalogFailure(
            '$sent photo${sent > 1 ? 's' : ''} sur ${photos.length} ajoutée${sent > 1 ? 's' : ''}. ${e.message}',
          );
        }
        sent++;
        if (mounted) setState(() => _sending = (sent, photos.length));
      }
    }, photos.length == 1 ? 'Photo ajoutée' : '${photos.length} photos ajoutées');
    if (mounted) setState(() => _sending = null);
  }

  @override
  Widget build(BuildContext context) {
    final media = ref.watch(adminMediaProvider(widget.product.id));
    final saved = media.value ?? const <ProductMedia>[];
    final list = _order == null ? saved : [for (final id in _order!) ?saved.where((m) => m.id == id).firstOrNull];
    final selectedCount = list.where((m) => _selected.contains(m.id)).length;
    final repo = ref.read(catalogRepositoryProvider);
    final variants = ref.watch(adminVariantsProvider(widget.product.id)).value ?? const <ProductVariant>[];
    final colorById = {for (final v in variants) v.id: v.colorName};
    String? colorOf(ProductMedia m) => m.variantId == null ? null : colorById[m.variantId];

    return MmTile(
      title: 'Photos (${list.length})',
      icon: Icons.photo_library_outlined,
      trailing: _selecting
          ? null
          : TextButton.icon(
              onPressed: _busy ? null : () => _add(list),
              icon: const Icon(Icons.add_a_photo_outlined, size: 18),
              label: const Text('Ajouter'),
            ),
      children: [
        if (_sending case (final done, final all) when all > 1)
          Text('Envoi des photos : $done sur $all', style: const TextStyle(fontWeight: FontWeight.w600)),
        if (_busy || media.isLoading)
          LinearProgressIndicator(
            color: MmColors.primary,
            value: switch (_sending) {
              (final done, final all) when all > 1 && done > 0 => done / all,
              _ => null,
            },
          ),
        if (list.length > 1)
          _selecting
              ? Wrap(
                  key: const ValueKey('media-select-bar'),
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 4,
                  children: [
                    Text(
                      selectedCount == 0
                          ? 'Touchez les photos à supprimer'
                          : '$selectedCount sélectionnée${selectedCount > 1 ? 's' : ''}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    if (selectedCount < list.length)
                      TextButton(
                        onPressed: () => setState(() => _selected.addAll([for (final m in list) m.id])),
                        child: const Text('Tout'),
                      ),
                    TextButton.icon(
                      key: const ValueKey('media-delete-selected'),
                      style: TextButton.styleFrom(foregroundColor: MmColors.error),
                      onPressed: selectedCount == 0 || _busy ? null : () => _deleteSelected(list),
                      icon: const Icon(Icons.delete_outline, size: 18),
                      label: const Text('Supprimer'),
                    ),
                    TextButton(
                      onPressed: () => setState(() {
                        _selecting = false;
                        _selected.clear();
                      }),
                      child: const Text('Annuler'),
                    ),
                  ],
                )
              : Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Appui long puis glisser pour changer l’ordre.',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(color: MmColors.inkMuted),
                      ),
                    ),
                    TextButton.icon(
                      key: const ValueKey('media-select'),
                      onPressed: _busy ? null : () => setState(() => _selecting = true),
                      icon: const Icon(Icons.checklist, size: 18),
                      label: const Text('Sélectionner'),
                    ),
                  ],
                ),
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
                if (_selecting)
                  GestureDetector(
                    key: ValueKey('media-${list[i].id}'),
                    onTap: () => setState(
                      () => _selected.contains(list[i].id) ? _selected.remove(list[i].id) : _selected.add(list[i].id),
                    ),
                    child: _MediaCell(
                      media: list[i],
                      url: repo.publicUrl(list[i].path),
                      isThumb: i == 0,
                      color: colorOf(list[i]),
                      selected: _selected.contains(list[i].id),
                      selecting: true,
                    ),
                  )
                else
                  _DraggableMedia(
                    key: ValueKey('media-${list[i].id}'),
                    id: list[i].id,
                    enabled: !_busy,
                    dragging: _dragging == list[i].id,
                    onStart: () => setState(() => _dragging = list[i].id),
                    onEnd: () => setState(() => _dragging = null),
                    onDropped: (dragged) => _dropOn(saved, list, dragged, list[i].id),
                    child: _MediaCell(
                      media: list[i],
                      url: repo.publicUrl(list[i].path),
                      isThumb: i == 0,
                      color: colorOf(list[i]),
                      colors: widget.colors,
                      onColor: _busy
                          ? null
                          : (c) => _run(() => repo.setMediaColor(list[i].id, c), 'Couleur de la photo changée'),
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
                                    TextButton(
                                      onPressed: () => Navigator.pop(ctx, false),
                                      child: const Text('Annuler'),
                                    ),
                                    TextButton(
                                      onPressed: () => Navigator.pop(ctx, true),
                                      child: const Text('Supprimer'),
                                    ),
                                  ],
                                ),
                              );
                              if (ok == true) await _run(() => repo.deleteMedia(list[i]), 'Photo supprimée');
                            },
                    ),
                  ),
            ],
          ),
      ],
    );
  }
}

class _MediaCell extends StatelessWidget {
  const _MediaCell({
    required this.media,
    required this.url,
    required this.isThumb,
    this.color,
    this.colors = const [],
    this.onColor,
    this.onMakeThumb,
    this.onDelete,
    this.selected = false,
    this.selecting = false,
  });

  /// Mode sélection : coche à la place du menu d'actions.
  final bool selected;
  final bool selecting;

  final ProductMedia media;
  final String url;
  final bool isThumb;

  /// Couleur de la photo ; null = toutes couleurs.
  final String? color;
  final List<String> colors;
  final void Function(String? color)? onColor;
  final VoidCallback? onMakeThumb;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final picture = _picture();
    if (selecting) {
      return Semantics(
        label: '${media.kind.label}${isThumb ? ', vignette' : ''}${selected ? ', sélectionnée' : ''}',
        selected: selected,
        child: Stack(
          fit: StackFit.expand,
          children: [
            AnimatedOpacity(opacity: selected ? 0.7 : 1, duration: const Duration(milliseconds: 120), child: picture),
            if (selected)
              DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(color: MmColors.primary, width: 3),
                  borderRadius: BorderRadius.circular(MmRadius.md),
                ),
              ),
            Positioned(
              right: 6,
              top: 6,
              child: Icon(
                selected ? Icons.check_circle : Icons.radio_button_unchecked,
                color: selected ? MmColors.primary : Colors.white,
                shadows: const [Shadow(blurRadius: 4, color: Colors.black45)],
              ),
            ),
          ],
        ),
      );
    }
    return Semantics(
      label: '${media.kind.label}${isThumb ? ', vignette' : ''}, ${color ?? 'toutes couleurs'}',
      child: PopupMenuButton<String>(
        // Pas d'info-bulle : elle prendrait l'appui long qui sert à déplacer la photo (libellé dans Semantics).
        tooltip: '',
        onSelected: (v) {
          if (v == 'zoom') {
            showMmImageViewer(context, url: url, title: 'Photo de l’article');
            return;
          }
          if (v == 'thumb') return onMakeThumb?.call();
          if (v == 'delete') return onDelete?.call();
          if (v == '*') return onColor?.call(null);
          if (v.startsWith('c:')) onColor?.call(v.substring(2));
        },
        itemBuilder: (_) => [
          if (media.kind != MediaKind.model3d) const PopupMenuItem(value: 'zoom', child: Text('Agrandir')),
          if (onMakeThumb != null) const PopupMenuItem(value: 'thumb', child: Text('Utiliser comme vignette')),
          if (onColor != null && colors.isNotEmpty) ...[
            const PopupMenuDivider(),
            CheckedPopupMenuItem(value: '*', checked: color == null, child: const Text('Toutes couleurs')),
            for (final c in colors)
              CheckedPopupMenuItem(
                value: 'c:$c',
                checked: (color ?? '').toLowerCase() == c.toLowerCase(),
                child: Text(c),
              ),
            const PopupMenuDivider(),
          ],
          const PopupMenuItem(value: 'delete', child: Text('Supprimer')),
        ],
        child: picture,
      ),
    );
  }

  Widget _picture() => Stack(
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
      if (color != null || colors.isNotEmpty)
        Positioned(
          left: 4,
          top: 4,
          right: 4,
          child: Align(
            alignment: Alignment.centerLeft,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: MmColors.ink.withValues(alpha: 0.75),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                color ?? 'Toutes',
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.white),
              ),
            ),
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
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: isThumb ? MmColors.onPrimary : MmColors.ink,
            ),
          ),
        ),
      ),
    ],
  );
}

/// Photo déplaçable : appui long, glisser, lâcher sur une autre photo pour prendre sa place (cible entourée).
class _DraggableMedia extends StatelessWidget {
  const _DraggableMedia({
    super.key,
    required this.id,
    required this.enabled,
    required this.dragging,
    required this.onStart,
    required this.onEnd,
    required this.onDropped,
    required this.child,
  });

  final String id;
  final bool enabled;
  final bool dragging;
  final VoidCallback onStart;
  final VoidCallback onEnd;
  final ValueChanged<String> onDropped;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => DragTarget<String>(
      onWillAcceptWithDetails: (d) => d.data != id,
      onAcceptWithDetails: (d) => onDropped(d.data),
      builder: (context, candidates, _) => LongPressDraggable<String>(
        data: id,
        maxSimultaneousDrags: enabled ? 1 : 0,
        hapticFeedbackOnStart: true,
        onDragStarted: onStart,
        onDraggableCanceled: (_, _) => onEnd(),
        feedback: Material(
          color: Colors.transparent,
          elevation: 6,
          borderRadius: BorderRadius.circular(MmRadius.md),
          child: SizedBox(
            width: box.maxWidth,
            height: box.maxHeight,
            child: Opacity(opacity: 0.9, child: child),
          ),
        ),
        childWhenDragging: Opacity(opacity: 0.3, child: child),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Opacity(opacity: dragging ? 0.3 : 1, child: child),
            if (candidates.isNotEmpty)
              IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(color: MmColors.primary, width: 3),
                    borderRadius: BorderRadius.circular(MmRadius.md),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

class _PhotoSourceSheet extends StatelessWidget {
  const _PhotoSourceSheet();

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(MmSizes.pageGutter, 0, MmSizes.pageGutter, MmSpace.s4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Ajouter des photos', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: MmSpace.s3),
          MmButton(
            label: 'Choisir dans la galerie',
            icon: Icons.photo_library_outlined,
            onPressed: () => Navigator.pop(context, ImageSource.gallery),
          ),
          const SizedBox(height: MmSpace.s2),
          MmButton(
            label: 'Prendre une photo',
            icon: Icons.photo_camera_outlined,
            variant: MmButtonVariant.secondary,
            onPressed: () => Navigator.pop(context, ImageSource.camera),
          ),
        ],
      ),
    ),
  );
}

/// Photos choisies, dans l'ordre, et la couleur qu'elles montrent (maquette L1-3, B98). Rend (couleur ou null,).
class _AddPhotosSheet extends StatefulWidget {
  const _AddPhotosSheet({required this.photos, required this.colors});

  final List<NewPhoto> photos;
  final List<String> colors;

  @override
  State<_AddPhotosSheet> createState() => _AddPhotosSheetState();
}

class _AddPhotosSheetState extends State<_AddPhotosSheet> {
  String? _color;

  @override
  Widget build(BuildContext context) {
    final n = widget.photos.length;
    final label = n == 1 ? 'Ajouter la photo' : 'Ajouter les $n photos';
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(MmSizes.pageGutter, 0, MmSizes.pageGutter, MmSpace.s4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(n == 1 ? 'Ajouter 1 photo' : 'Ajouter $n photos', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: MmSpace.s3),
            GridView.count(
              crossAxisCount: 4,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: MmSpace.s2,
              crossAxisSpacing: MmSpace.s2,
              children: [
                for (final (i, p) in widget.photos.indexed)
                  Stack(
                    fit: StackFit.expand,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(MmRadius.md),
                        child: Image.memory(
                          p.bytes,
                          fit: BoxFit.cover,
                          cacheWidth: 240,
                          semanticLabel: 'Photo ${i + 1}',
                          errorBuilder: (_, _, _) => const ColoredBox(color: MmColors.background),
                        ),
                      ),
                      Positioned(
                        top: 4,
                        right: 4,
                        child: CircleAvatar(
                          radius: 12,
                          backgroundColor: MmColors.primary,
                          child: Text(
                            '${i + 1}',
                            style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
            if (widget.colors.isNotEmpty) ...[
              const SizedBox(height: MmSpace.s4),
              const Text('Pour quelle couleur ?', style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: MmSpace.s2),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final c in [null, ...widget.colors])
                    ChoiceChip(
                      key: ValueKey('photos-color-${c ?? 'all'}'),
                      label: Text(c ?? 'Toutes'),
                      selected: _color == c,
                      onSelected: (_) => setState(() => _color = c),
                    ),
                ],
              ),
            ],
            const SizedBox(height: MmSpace.s4),
            MmButton(
              key: const ValueKey('photos-add'),
              label: label,
              onPressed: () => Navigator.pop(context, (_color,)),
            ),
          ],
        ),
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

/// Message quand un article est publié sans catégorie (le même que celui du serveur, lot C3).
const noCategoryMessage = 'Choisissez une catégorie (type de produit) pour publier cet article.';

/// Début et fin de promotion : même petite taille pour les deux, sur une ligne.
final _dateButton = OutlinedButton.styleFrom(
  padding: const EdgeInsets.symmetric(horizontal: 10),
  textStyle: const TextStyle(fontFamily: MmFonts.heading, fontSize: 13, fontWeight: FontWeight.w600),
);

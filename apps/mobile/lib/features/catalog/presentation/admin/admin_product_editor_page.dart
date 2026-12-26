import 'dart:typed_data';

import '../../../../design_system/components/mm_image_viewer.dart';
import '../../../../design_system/components/mm_rich_text.dart';
import '../../../admin/data/console_settings.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/features.dart';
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
  late Brand? _brand = widget.product?.brand;
  late bool _slugTouched = widget.product != null;
  bool _saving = false;
  String? _error;

  /// Couleurs (nom, teinte, nom enregistré pour suivre un renommage), tailles, prix par taille (D73).
  late final List<_ColorRow> _colors = [
    for (final c in widget.options?.colors ?? const <ColorOption>[])
      _ColorRow(TextEditingController(text: c.name), c.hex ?? '#111827', c.name, c.photos),
  ];
  late final List<String> _sizes = [...?widget.options?.sizes];
  late final Map<String, TextEditingController> _sizePrices = {
    for (final e in (widget.options?.sizePrices ?? const <String, int>{}).entries)
      e.key: TextEditingController(text: '${e.value}'),
  };
  final _customSize = TextEditingController();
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
    for (final c in _colors) {
      c.name.dispose();
    }
    for (final c in _sizePrices.values) {
      c.dispose();
    }
    _customSize.dispose();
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
    if (!_valid()) return;
    final repo = ref.read(catalogRepositoryProvider);
    final named = [
      for (final c in _colors)
        if (c.name.text.trim().isNotEmpty) c,
    ];
    if ({for (final c in named) c.name.text.trim().toLowerCase()}.length != named.length) {
      _fail('Deux couleurs portent le même nom.');
      return;
    }
    final colors = [
      for (final c in named) ColorOption(name: c.name.text.trim(), hex: normalizeHex(c.hex), from: c.saved),
    ];
    final prices = <String, int>{
      for (final s in _sizes)
        if (parseFcfa(_sizePrices[s]?.text ?? '') != null) s: parseFcfa(_sizePrices[s]!.text)!,
    };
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
          colors: colors,
          sizes: _sizes,
          sizePrices: prices,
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
        await repo.setProductOptions(_product!.id, colors: colors, sizes: _sizes, sizePrices: prices);
        setState(() {
          for (final c in named) {
            c.saved = c.name.text.trim();
          }
        });
        ref
          ..invalidate(adminProductProvider(_product!.id))
          ..invalidate(adminOptionsProvider(_product!.id))
          ..invalidate(stockOverviewProvider);
      }
    }, _product == null ? '$_word créé en brouillon : vérifiez puis publiez' : '$_word enregistré');
  }

  Future<void> _setStatus(PublicationStatus next) async {
    if (!_valid()) return;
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
          _hint(
            'Un seul stock pour l’article : chaque commande retire sa quantité, quelle que soit la couleur ou '
            'la taille choisie par le client.',
          ),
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
        _hint(
          'Un seul stock pour l’article : chaque commande retire sa quantité, quelle que soit la couleur ou la '
          'taille choisie par le client.',
        ),
      ],
    );
  }

  Widget _colorsTile() {
    final named = _colors.where((c) => c.name.text.trim().isNotEmpty).length;
    return MmTile(
      title: 'Couleurs ($named)',
      icon: Icons.palette_outlined,
      trailing: TextButton.icon(
        key: const ValueKey('add-color'),
        onPressed: () => setState(() => _colors.add(_ColorRow(TextEditingController(), '#FFFFFF', null, 0))),
        icon: const Icon(Icons.add, size: 18),
        label: const FittedBox(fit: BoxFit.scaleDown, child: Text('Ajouter', maxLines: 1)),
      ),
      children: [
        if (_colors.isEmpty) _hint('Aucune couleur : article d’une seule couleur.'),
        for (var i = 0; i < _colors.length; i++)
          Row(
            children: [
              Semantics(
                button: true,
                label: 'Teinte de la couleur ${i + 1}',
                child: InkWell(
                  key: ValueKey('color-hex-$i'),
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => _pickHex(_colors[i]),
                  child: Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: _hexColor(_colors[i].hex),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: MmColors.border),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: MmSpace.s2),
              Expanded(
                child: TextField(
                  key: ValueKey('color-name-$i'),
                  controller: _colors[i].name,
                  maxLength: 40,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(hintText: 'Nom (ex. Noir)', counterText: '', isDense: true),
                ),
              ),
              if (_colors[i].photos > 0)
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: _hint('${_colors[i].photos} photo${_colors[i].photos > 1 ? 's' : ''}'),
                ),
              IconButton(
                tooltip: 'Retirer la couleur',
                onPressed: () => setState(() => _colors.removeAt(i).name.dispose()),
                icon: const Icon(Icons.delete_outline),
              ),
            ],
          ),
      ],
    );
  }

  Widget _sizesTile() {
    // Tailles proposées : Paramètres › Catalogue et clients (lot F2).
    final offered = consoleSettings(ref).sizes;
    final all = [...offered, ..._sizes.where((x) => !offered.contains(x))];
    void addCustom() {
      final v = _customSize.text.trim().toUpperCase();
      if (v.isNotEmpty && v.length <= 20 && !_sizes.contains(v)) setState(() => _sizes.add(v));
      _customSize.clear();
    }

    return MmTile(
      title: 'Tailles (${_sizes.length})',
      icon: Icons.straighten,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final z in all)
              FilterChip(
                key: ValueKey('size-$z'),
                label: Text(z),
                selected: _sizes.contains(z),
                onSelected: (_) => setState(() {
                  if (_sizes.contains(z)) {
                    _sizes.remove(z);
                  } else {
                    _sizes.add(z);
                    _sizes.sort((a, b) => all.indexOf(a).compareTo(all.indexOf(b)));
                  }
                }),
              ),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('custom-size'),
                controller: _customSize,
                maxLength: 20,
                decoration: const InputDecoration(hintText: 'Autre taille (ex. 38)', counterText: '', isDense: true),
                onSubmitted: (_) => addCustom(),
              ),
            ),
            TextButton(onPressed: addCustom, child: const Text('Ajouter')),
          ],
        ),
        _hint('Aucune taille cochée : article sans taille (sac, accessoire…).'),
      ],
    );
  }

  Widget _sizePricesBlock() {
    final base = parseFcfa(_price.text);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(),
        const Text('Prix par taille', style: TextStyle(fontWeight: FontWeight.w700)),
        _hint('Laissé vide : prix de l’article.'),
        if (_sizes.isEmpty) _hint('Cochez des tailles pour leur donner un prix propre.'),
        for (final z in _sizes)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              children: [
                SizedBox(
                  width: 64,
                  child: Text(z, style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
                Expanded(
                  child: TextField(
                    key: ValueKey('size-price-$z'),
                    controller: _sizePrices.putIfAbsent(z, TextEditingController.new),
                    keyboardType: TextInputType.number,
                    textAlign: TextAlign.right,
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: base == null ? 'Prix de l’article' : '$base F (prix de l’article)',
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Future<void> _pickHex(_ColorRow row) async {
    final hex = TextEditingController(text: row.hex);
    final picked = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Teinte de la couleur'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final h in consoleSettings(ref).palette)
                  InkWell(
                    onTap: () => Navigator.pop(ctx, h),
                    customBorder: const CircleBorder(),
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: _hexColor(h),
                        shape: BoxShape.circle,
                        border: Border.all(color: MmColors.border),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: hex,
              decoration: const InputDecoration(labelText: 'Code #RRGGBB'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
          TextButton(onPressed: () => Navigator.pop(ctx, normalizeHex(hex.text)), child: const Text('Choisir')),
        ],
      ),
    );
    hex.dispose();
    if (picked != null) setState(() => row.hex = picked);
  }

  @override
  Widget build(BuildContext context) {
    final categories = ref.watch(adminCategoriesProvider).value ?? const <CatalogCategory>[];
    final p = _product;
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
                    decoration: const InputDecoration(labelText: 'Catégorie'),
                    items: [
                      const DropdownMenuItem(value: null, child: Text('Sans catégorie')),
                      ...categoryItems(categories, status: true),
                    ],
                    onChanged: (v) => setState(() => _categoryId = v),
                  ),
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
              _sizesTile(),
              const SizedBox(height: MmSpace.s4),
              _colorsTile(),
              const SizedBox(height: MmSpace.s4),
              MmTile(
                title: 'Promotion et prix par taille',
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
                          icon: const Icon(Icons.event_outlined),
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
                  _sizePricesBlock(),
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

/// Photos d'un nouvel article : choisies tout de suite, envoyées à la création. La première sert de vignette.
class _NewPhotosTile extends StatelessWidget {
  const _NewPhotosTile({required this.photos, required this.busy, required this.onChanged});

  final List<NewPhoto> photos;
  final bool busy;
  final ValueChanged<List<NewPhoto>> onChanged;

  Future<void> _add(BuildContext context, {required bool camera}) async {
    try {
      final picker = ImagePicker();
      // Photo réduite à 1600 px (JPEG 85 %) : légère sur les réseaux mobiles.
      final files = camera
          ? [?await picker.pickImage(source: ImageSource.camera, maxWidth: 1600, maxHeight: 1600, imageQuality: 85)]
          : await picker.pickMultiImage(maxWidth: 1600, maxHeight: 1600, imageQuality: 85);
      final added = [
        for (final f in files)
          (
            bytes: await f.readAsBytes(),
            extension: f.name.contains('.') ? f.name.split('.').last.toLowerCase() : 'jpg',
          ),
      ];
      if (added.isNotEmpty) onChanged([...photos, ...added]);
    } catch (_) {
      if (context.mounted) {
        MmToast.show(context, 'Photo illisible. Choisissez-en une autre.', kind: MmBannerKind.error);
      }
    }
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
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: MmColors.onPrimary),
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
    final choice = await showModalBottomSheet<(ImageSource, MediaKind, String?)>(
      context: context,
      showDragHandle: true,
      backgroundColor: MmColors.tile,
      builder: (_) => _AddMediaSheet(colors: widget.colors),
    );
    if (choice == null) return;
    final (source, kind, color) = choice;
    final variants = await ref.read(adminVariantsProvider(widget.product.id).future);
    final variantId = color == null
        ? null
        : variants.where((v) => (v.colorName ?? '').toLowerCase() == color.toLowerCase()).firstOrNull?.id;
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
            altText: color == null ? widget.product.name : '${widget.product.name}, $color',
            position: (current.isEmpty ? 0 : current.last.position) + 1,
          );
    }, 'Photo ajoutée');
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
      title: '${personalizationEnabled(ref) ? 'Photos et vues' : 'Photos'} (${list.length})',
      icon: Icons.photo_library_outlined,
      trailing: _selecting
          ? null
          : TextButton.icon(
              onPressed: _busy ? null : () => _add(list),
              icon: const Icon(Icons.add_a_photo_outlined, size: 18),
              label: const Text('Ajouter'),
            ),
      children: [
        if (_busy || media.isLoading) const LinearProgressIndicator(color: MmColors.primary),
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
                style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: Colors.white),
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
              fontSize: 11,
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

class _AddMediaSheet extends ConsumerStatefulWidget {
  const _AddMediaSheet({required this.colors});

  final List<String> colors;

  @override
  ConsumerState<_AddMediaSheet> createState() => _AddMediaSheetState();
}

class _AddMediaSheetState extends ConsumerState<_AddMediaSheet> {
  MediaKind _kind = MediaKind.photo;
  String? _color;

  @override
  Widget build(BuildContext context) {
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
          if (widget.colors.isNotEmpty)
            DropdownButtonFormField<String?>(
              key: const ValueKey('media-color'),
              initialValue: _color,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Couleur montrée'),
              items: [
                const DropdownMenuItem(value: null, child: Text('Toutes couleurs')),
                for (final c in widget.colors) DropdownMenuItem(value: c, child: Text(c)),
              ],
              onChanged: (v) => setState(() => _color = v),
            ),
          const SizedBox(height: MmSpace.s4),
          MmButton(
            label: 'Prendre une photo',
            icon: Icons.photo_camera_outlined,
            onPressed: () => Navigator.pop(context, (ImageSource.camera, _kind, _color)),
          ),
          const SizedBox(height: MmSpace.s2),
          MmButton(
            label: 'Choisir dans la galerie',
            icon: Icons.photo_library_outlined,
            variant: MmButtonVariant.secondary,
            onPressed: () => Navigator.pop(context, (ImageSource.gallery, _kind, _color)),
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

/// Couleur en cours d'édition : nom, teinte, nom enregistré (null = nouvelle), photos rattachées.
class _ColorRow {
  _ColorRow(this.name, this.hex, this.saved, this.photos);

  final TextEditingController name;
  String hex;
  String? saved;
  final int photos;
}

Color _hexColor(String hex) {
  final h = normalizeHex(hex);
  return h == null ? MmColors.background : Color(int.parse('FF${h.substring(1)}', radix: 16));
}

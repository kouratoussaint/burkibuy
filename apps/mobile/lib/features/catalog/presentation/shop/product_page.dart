import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/features.dart';
import '../../../cart/presentation/cart_page.dart';
import '../../../orders/presentation/checkout_page.dart';
import '../../../pricing/presentation/quote_widgets.dart' show QuantityStepper;
import '../../../reviews/presentation/product_reviews_section.dart';
import '../../../reviews/presentation/review_widgets.dart';
import '../../data/catalog_repository.dart' show CatalogFailure;
import '../../../../design_system/components/mm_banner.dart';
import '../../../../design_system/components/mm_button.dart';
import '../../../../design_system/components/mm_tile.dart';
import '../../../../design_system/components/mm_toast.dart';
import '../../../../design_system/tokens.g.dart';
import '../../../personalization/data/templates_repository.dart';
import '../../../personalization/presentation/creation_thumbnail.dart';
import '../../../personalization/presentation/editor/design_editor_page.dart';
import '../../../personalization/presentation/templates_providers.dart';
import '../../domain/shop_models.dart';
import 'shop_providers.dart';
import 'shop_widgets.dart';

/// Fiche produit client (maquette planche 01, écran « Fiche produit ») : photos à faire
/// défiler avec points, nom, description, couleurs, tailles, bouton « Personnaliser ».
/// Le prix « À partir de » sera affiché avec la Tarification (jalon 6) ; « Personnaliser »
/// ouvre l'atelier de création 2D (lot 4.3) sur la variante choisie.
///
/// Ouverte depuis un modèle ([templateId], lot 4.6), elle présente le modèle et applique la
/// décision D12 : « Commander » + « Personnaliser » si le modèle est personnalisable,
/// « Commander » seul sinon.
class ProductPage extends ConsumerStatefulWidget {
  const ProductPage({super.key, required this.productId, this.templateId});

  static const route = '/boutique/produit/:id';
  static String routeFor(String id, {String? templateId}) =>
      Uri(path: '/boutique/produit/$id', queryParameters: {'modele': ?templateId}).toString();

  final String productId;
  final String? templateId;

  @override
  ConsumerState<ProductPage> createState() => _ProductPageState();
}

class _ProductPageState extends ConsumerState<ProductPage> {
  final _pages = PageController();
  int _page = 0;
  String? _color;
  String? _size;
  int _quantity = 1;
  bool _buying = false;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final catalog = ref.watch(shopCatalogProvider);
    final product = catalog.value?.productById(widget.productId);

    if (product == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Padding(
          padding: const EdgeInsets.all(MmSizes.pageGutter),
          child: catalog.isLoading
              ? const Center(child: CircularProgressIndicator(color: MmColors.primary))
              : const MmBanner(kind: MmBannerKind.info, message: 'Ce produit n\'est plus disponible.'),
        ),
      );
    }

    final colors = product.colors;
    final sizes = product.sizes;
    // Première couleur proposée par défaut : la fiche montre tout de suite ses photos.
    final color = _color ?? (colors.isEmpty ? null : colors.first.name);
    final variant = product.variantFor(color: color, size: _size);
    final images = product.imagesFor(variant?.id);
    final selectedComplete = (sizes.isEmpty || _size != null) && (colors.isEmpty || color != null);
    final selectedVariant = selectedComplete ? product.variantFor(color: color, size: _size) : null;
    final text = Theme.of(context).textTheme;
    final templates = widget.templateId == null ? null : ref.watch(templateCatalogProvider);
    final template = templates?.value?.byId(widget.templateId!);

    /// Variante choisie, prête à personnaliser ou commander ; sinon message et null.
    ShopVariant? chosenVariant() {
      if (sizes.isNotEmpty && _size == null) {
        MmToast.show(context, 'Choisissez une taille.', kind: MmBannerKind.warning);
        return null;
      }
      final chosen = selectedVariant ?? variant;
      if (chosen == null) {
        MmToast.show(context, 'Ce produit n\'a pas encore de variante disponible.');
        return null;
      }
      if (!chosen.available) {
        MmToast.show(context, 'Cette combinaison est indisponible.', kind: MmBannerKind.warning);
        return null;
      }
      return chosen;
    }

    final canAct = product.hasAvailableVariant || product.variants.isEmpty;
    void customize() {
      final chosen = chosenVariant();
      if (chosen == null) return;
      context.push(
        DesignEditorPage.routeFor(product.id, chosen.id, productName: product.name, templateId: template?.id),
      );
    }

    // D12 : un modèle se commande aussi tel quel. La commande arrive au jalon 6.
    // D12 « Commander » : le modèle tel quel, dans la variante choisie, ajouté au panier (lot 6.3).
    Future<void> order() async {
      final v = chosenVariant();
      final version = template?.current;
      if (v == null || version == null) return;
      try {
        await ref
            .read(cartRepositoryProvider)
            .addTemplate(productId: product.id, templateVersionId: version.id, lines: [(variantId: v.id, quantity: 1)]);
        ref.invalidate(cartProvider);
        if (!context.mounted) return;
        MmToast.show(context, 'Ajouté au panier.', kind: MmBannerKind.success);
        unawaited(context.push(CartPage.route));
      } on CatalogFailure catch (e) {
        if (context.mounted) MmToast.show(context, e.message, kind: MmBannerKind.error);
      }
    }

    // Boutique (D20) : l'article lui-même, à son prix, dans la variante choisie.
    final personalization = personalizationEnabled(ref);
    final now = DateTime.now();
    final shownVariant = selectedVariant ?? (sizes.isEmpty ? variant : null);
    final shownPrice = shownVariant == null ? product.fromPrice(now) : product.priceOf(shownVariant, now);
    final forSale = template == null && product.isForSale;
    Future<void> buy({required bool checkout}) async {
      final v = chosenVariant();
      if (v == null) return;
      if (product.priceOf(v, now) == null) {
        MmToast.show(context, 'Cette variante n\'a pas encore de prix.', kind: MmBannerKind.warning);
        return;
      }
      setState(() => _buying = true);
      try {
        await ref
            .read(cartRepositoryProvider)
            .addArticle(productId: product.id, lines: [(variantId: v.id, quantity: _quantity)]);
        ref.invalidate(cartProvider);
        if (!context.mounted) return;
        if (checkout) {
          unawaited(context.push(CheckoutPage.route));
        } else {
          MmToast.show(context, 'Ajouté au panier.', kind: MmBannerKind.success);
        }
      } on CatalogFailure catch (e) {
        if (context.mounted) MmToast.show(context, e.message, kind: MmBannerKind.error);
      } finally {
        if (mounted) setState(() => _buying = false);
      }
    }

    return Scaffold(
      appBar: AppBar(
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: MmSpace.s2),
            child: FavoriteButton(product: product, onTile: false),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(MmSizes.pageGutter, 0, MmSizes.pageGutter, MmSpace.s6),
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(MmRadius.tile),
              child: images.isEmpty
                  ? const CatalogImage(path: null)
                  : PageView.builder(
                      key: ValueKey(variant?.id),
                      controller: _pages,
                      itemCount: images.length,
                      onPageChanged: (i) => setState(() => _page = i),
                      itemBuilder: (_, i) => Semantics(
                        image: true,
                        label: images[i].altText ?? product.name,
                        child: CatalogImage(path: images[i].path, decodeWidth: 1000),
                      ),
                    ),
            ),
          ),
          if (images.length > 1) ...[
            const SizedBox(height: MmSpace.s2),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < images.length; i++)
                  AnimatedContainer(
                    duration: MmMotion.feedback,
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    width: i == _page ? 18 : 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: i == _page ? MmColors.primary : MmColors.border,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: MmSpace.s4),
          Text(product.name, style: text.headlineSmall),
          if (template == null) ...[
            const SizedBox(height: MmSpace.s2),
            ShopPriceText(
              key: const ValueKey('product-price'),
              price: shownPrice,
              fromPrefix: shownVariant == null && product.hasVariablePrice,
              large: true,
            ),
          ],
          if (ref.watch(ratingSummariesProvider).value?[product.id] case final rating?) ...[
            const SizedBox(height: MmSpace.s1),
            RatingBadge(summary: rating, large: true),
          ],
          if (product.description != null && product.description!.isNotEmpty) ...[
            const SizedBox(height: MmSpace.s2),
            Text(product.description!, style: text.bodyMedium?.copyWith(color: MmColors.inkMuted)),
          ],
          if (forSale) ...[
            const SizedBox(height: MmSpace.s3),
            Wrap(
              spacing: MmSpace.s3,
              runSpacing: MmSpace.s1,
              children: [
                for (final (icon, label) in const [
                  (Icons.payments_outlined, 'Paiement à la réception'),
                  (Icons.local_shipping_outlined, 'Livraison ou retrait'),
                ])
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, size: 16, color: MmColors.inkMuted),
                      const SizedBox(width: 4),
                      Text(label, style: text.bodySmall?.copyWith(color: MmColors.inkMuted)),
                    ],
                  ),
              ],
            ),
          ],
          if (widget.templateId != null) ...[
            const SizedBox(height: MmSpace.s4),
            if (template == null)
              MmBanner(
                kind: templates!.isLoading ? MmBannerKind.info : MmBannerKind.warning,
                message: templates.isLoading ? 'Chargement du modèle…' : 'Ce modèle n\'est plus disponible.',
              )
            else
              _TemplateTile(template: template),
          ],
          const SizedBox(height: MmSpace.s4),
          MmTile(
            children: [
              if (colors.isNotEmpty) ...[
                Text(color == null ? 'Couleur' : 'Couleur : $color', style: text.titleSmall),
                Wrap(
                  spacing: MmSpace.s3,
                  runSpacing: MmSpace.s2,
                  children: [
                    for (final c in colors)
                      Semantics(
                        button: true,
                        selected: c.name == color,
                        label: c.name,
                        excludeSemantics: true,
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () => setState(() {
                            _color = c.name;
                            _page = 0;
                            if (_size != null && !product.isSizeAvailable(_size!, color: c.name)) _size = null;
                          }),
                          child: Container(
                            padding: const EdgeInsets.all(3),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: c.name == color ? MmColors.primary : Colors.transparent,
                                width: 2,
                              ),
                            ),
                            child: ColorDot(hex: c.hex, size: 30),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
              if (sizes.isNotEmpty) ...[
                Text('Taille', style: text.titleSmall),
                Wrap(
                  spacing: MmSpace.s2,
                  runSpacing: MmSpace.s2,
                  children: [
                    for (final s in sizes)
                      _SizeChip(
                        label: s,
                        selected: _size == s,
                        available: product.isSizeAvailable(s, color: color),
                        onTap: () => setState(() => _size = _size == s ? null : s),
                      ),
                  ],
                ),
              ],
              if (variant?.material != null) Text('Matière : ${variant!.material}', style: text.bodySmall),
              if (selectedVariant != null && !selectedVariant.available)
                const MmBanner(
                  kind: MmBannerKind.warning,
                  message: 'Cette combinaison est momentanément indisponible.',
                ),
              if (!product.hasAvailableVariant && product.variants.isNotEmpty)
                const MmBanner(kind: MmBannerKind.warning, message: 'Ce produit est momentanément indisponible.'),
              if (forSale) ...[
                Row(
                  children: [
                    Expanded(child: Text('Quantité', style: text.titleSmall)),
                    QuantityStepper(value: _quantity, onChanged: (q) => setState(() => _quantity = q), max: 999),
                  ],
                ),
              ],
            ],
          ),
          if (template == null) ...[const SizedBox(height: MmSpace.s4), ProductReviewsSection(productId: product.id)],
        ],
      ),
      bottomNavigationBar: MmActionBar(
        children: [
          if (template == null) ...[
            if (forSale || !personalization)
              Row(
                children: [
                  Expanded(
                    child: MmButton(
                      label: 'Ajouter au panier',
                      variant: MmButtonVariant.secondary,
                      onPressed: canAct && forSale && !_buying ? () => buy(checkout: false) : null,
                    ),
                  ),
                  const SizedBox(width: MmSpace.s3),
                  Expanded(
                    child: MmButton(
                      label: 'Commander',
                      loading: _buying,
                      onPressed: canAct && forSale && !_buying ? () => buy(checkout: true) : null,
                    ),
                  ),
                ],
              ),
            if (personalization) ...[
              if (forSale) const SizedBox(height: MmSpace.s2),
              MmButton(
                label: 'Personnaliser',
                icon: Icons.arrow_forward,
                variant: forSale ? MmButtonVariant.text : MmButtonVariant.primary,
                onPressed: canAct && widget.templateId == null ? customize : null,
              ),
            ],
          ] else if (template.customizable)
            Row(
              children: [
                Expanded(
                  child: MmButton(
                    label: 'Commander',
                    variant: MmButtonVariant.secondary,
                    onPressed: canAct ? order : null,
                  ),
                ),
                const SizedBox(width: MmSpace.s3),
                Expanded(
                  child: MmButton(label: 'Personnaliser', onPressed: canAct ? customize : null),
                ),
              ],
            )
          else
            MmButton(label: 'Commander', icon: Icons.arrow_forward, onPressed: canAct ? order : null),
        ],
      ),
    );
  }
}

/// Modèle choisi : aperçu de la version publiée, nom, réglage D12.
class _TemplateTile extends StatelessWidget {
  const _TemplateTile({required this.template});
  final DesignTemplate template;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return MmTile(
      children: [
        Row(
          children: [
            SizedBox(width: 72, height: 88, child: DocumentThumbnail(document: template.current!.document)),
            const SizedBox(width: MmSpace.s3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Modèle', style: text.labelSmall?.copyWith(color: MmColors.inkMuted)),
                  Text(template.name, style: text.titleSmall),
                  if (template.description != null)
                    Text(template.description!, style: text.bodySmall, maxLines: 3, overflow: TextOverflow.ellipsis),
                  const SizedBox(height: MmSpace.s1),
                  Text(
                    template.customizable
                        ? 'Personnalisable : textes et couleurs modifiables, éléments du modèle conservés.'
                        : 'Se commande tel quel.',
                    style: text.bodySmall?.copyWith(color: MmColors.inkMuted),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _SizeChip extends StatelessWidget {
  const _SizeChip({required this.label, required this.selected, required this.available, required this.onTap});

  final String label;
  final bool selected;
  final bool available;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      enabled: available,
      label: available ? 'Taille $label' : 'Taille $label, indisponible',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(MmRadius.md),
        onTap: available ? onTap : null,
        child: Container(
          constraints: const BoxConstraints(minWidth: MmSizes.touchTarget, minHeight: MmSizes.touchTarget - 8),
          padding: const EdgeInsets.symmetric(horizontal: MmSpace.s3),
          decoration: BoxDecoration(
            color: selected ? MmColors.primary : MmColors.tile,
            borderRadius: BorderRadius.circular(MmRadius.md),
            border: Border.all(color: selected ? MmColors.primary : MmColors.border),
          ),
          // Center à facteurs 1 : la pastille garde la taille de son texte (pas toute la largeur).
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: MmSpace.s2),
              child: Text(
                label,
                style: TextStyle(
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: available ? MmColors.ink : MmColors.disabled,
                  decoration: available ? null : TextDecoration.lineThrough,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Favoris du client (menu Profil → Favoris).
class FavoritesPage extends ConsumerWidget {
  const FavoritesPage({super.key});

  static const route = '/favoris';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalog = ref.watch(shopCatalogProvider).value;
    final favorites = ref.watch(favoritesProvider).value ?? const <String>{};
    final products = catalog?.products.where((p) => favorites.contains(p.id)).toList() ?? const <ShopProduct>[];

    return Scaffold(
      appBar: AppBar(title: const Text('Favoris')),
      body: products.isEmpty
          ? Padding(
              padding: const EdgeInsets.all(MmSpace.s6),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.favorite_border, size: 40, color: MmColors.disabled),
                  const SizedBox(height: MmSpace.s3),
                  Text(
                    'Touchez le cœur d\'un produit pour le retrouver ici.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ],
              ),
            )
          : CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.all(MmSizes.pageGutter),
                  sliver: ProductGrid(products: products, onOpen: (p) => context.push(ProductPage.routeFor(p.id))),
                ),
              ],
            ),
    );
  }
}

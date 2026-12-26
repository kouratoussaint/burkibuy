import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/feedback/feedback.dart';
import '../../../../design_system/components/mm_motion.dart';

import '../../../../core/features.dart';
import '../../../cart/presentation/cart_page.dart';
import '../../../orders/presentation/checkout_page.dart';
import '../../../orders/presentation/order_detail_page.dart' show externalLinkLauncherProvider, supportWhatsappProvider;
import '../../../pricing/presentation/quote_widgets.dart' show QuantityStepper;
import '../../../reviews/presentation/product_reviews_section.dart';
import '../../../reviews/presentation/review_widgets.dart';
import '../../data/catalog_repository.dart' show CatalogFailure;
import '../../../../design_system/components/mm_banner.dart';
import '../../../../design_system/components/mm_button.dart';
import '../../../../design_system/components/mm_tile.dart';
import '../../../../design_system/components/mm_toast.dart';
import '../../../../design_system/tokens.g.dart';
import '../../../../core/supabase/providers.dart' show myPermissionsProvider;
import '../../../personalization/data/templates_repository.dart';
import '../../../personalization/presentation/creation_thumbnail.dart';
import '../../../personalization/presentation/editor/design_editor_page.dart';
import '../../../personalization/presentation/templates_providers.dart';
import '../../domain/shop_models.dart';
import '../admin/admin_product_editor_page.dart';
import '../../../shops/presentation/public_shop_page.dart';
import '../../../shops/presentation/report_page.dart';
import '../../../shops/presentation/shop_widgets.dart';
import '../../../shops/shops.dart';
import 'shop_providers.dart';
import 'shop_widgets.dart';
import '../../../../design_system/components/mm_rich_text.dart';
import '../../../../design_system/components/mm_v2.dart';
import 'product_share.dart';
import 'product_v2_widgets.dart';
import '../../../home/presentation/home_shell_page.dart';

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
  @override
  void initState() {
    super.initState();
    // Articles vus récemment (accueil, lot 10.3), gardés sur le téléphone.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        await ref.read(shopRepositoryProvider).addRecentlyViewed(widget.productId);
        ref.invalidate(recentlyViewedProvider);
      } catch (_) {}
    });
  }

  final _pages = PageController();

  /// Points de départ et d'arrivée de la vignette qui vole vers le panier (D109).
  final _addKey = GlobalKey();
  final _cartKey = GlobalKey();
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
              ? const MmListSkeleton(rows: 3, padding: EdgeInsets.zero)
              : MmEmptyState(
                  icon: Icons.inventory_2_outlined,
                  title: 'Article indisponible',
                  message: 'Cet article n\'est plus en vente.',
                  actionLabel: 'Retour',
                  onAction: () => Navigator.of(context).maybePop(),
                ),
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
    final display = shopDisplay(ref);
    // Quantité plafonnée au stock disponible (si la boutique l'a choisi) et au maximum par article (lot F1).
    final available = forSale && display.limitToStock ? ref.watch(availableStockProvider(product.id)).value : null;
    final maxQty = display.maxQuantity(available);
    final soldOut = available != null && available <= 0;
    final quantity = _quantity.clamp(1, maxQty < 1 ? 1 : maxQty);
    final atMax = forSale && maxQty < 999 && quantity >= maxQty && !soldOut;
    final sold = display.soldShown(soldOf(ref, product.id), product: true);
    final discount = shownPrice == null ? null : display.discountLabel(shownPrice.current, shownPrice.regular);
    final unavailableSizes = [
      if (color != null)
        for (final s in sizes)
          if (!product.isSizeAvailable(s, color: color)) s,
    ];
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
            .addArticle(productId: product.id, lines: [(variantId: v.id, quantity: quantity)]);
        ref.invalidate(cartProvider);
        if (!context.mounted) return;
        if (checkout) {
          unawaited(context.push(CheckoutPage.route));
        } else {
          ref.read(feedbackProvider).fire(MmSound.add, MmHaptic.medium);
          if (mmAnimate(context, ref)) {
            final photo = product.thumbPath;
            unawaited(
              mmFlyTo(
                context,
                from: _addKey,
                to: _cartKey,
                child: ClipOval(
                  child: SizedBox.square(
                    dimension: 44,
                    child: photo == null
                        ? const ColoredBox(color: MmColors.primary)
                        : CatalogImage(path: photo, decodeWidth: 120),
                  ),
                ),
              ),
            );
          }
          if (context.mounted) MmToast.show(context, 'Ajouté au panier.', kind: MmBannerKind.success);
        }
      } on CatalogFailure catch (e) {
        if (context.mounted) MmToast.show(context, e.message, kind: MmBannerKind.error);
      } finally {
        if (mounted) setState(() => _buying = false);
      }
    }

    final ratings = ref.watch(ratingSummariesProvider).value;
    final rating = ratings?[product.id];
    // « Modifier » : le vendeur sur ses articles, l'équipe du catalogue sur ceux de la boutique BurkiBuy.
    final seller = product.seller;
    final editRoute = seller == null || template != null
        ? null
        : ref.watch(myShopProvider).value?.id == seller.id
        ? AdminProductEditorPage.sellerRouteFor(product.id)
        : seller.isPlatform && (ref.watch(myPermissionsProvider).value?.contains('catalog.manage') ?? false)
        ? AdminProductEditorPage.routeFor(product.id)
        : null;
    final cartCount = ref.watch(cartProvider).value?.items.length ?? 0;
    final whatsapp = ref.watch(supportWhatsappProvider).value;
    Widget section(List<Widget> children, {Key? key}) => Container(
      key: key,
      margin: const EdgeInsets.only(top: MmSpace.s2),
      padding: const EdgeInsets.all(14),
      color: MmColors.tile,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: MmSpace.s3, children: children),
    );

    // Design A (D21) : grande photo pleine largeur avec boutons ronds, prix d'abord, choix sur carte blanche,
    // informations de livraison et de paiement, avis ; barre d'achat fixe en bas.
    return Scaffold(
      backgroundColor: MmColors.surfaceMuted,
      body: ListView(
        padding: const EdgeInsets.only(bottom: MmSpace.s6),
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(
                  color: MmColors.surfaceMuted,
                  child: images.isEmpty
                      ? const CatalogImage(path: null)
                      : PageView.builder(
                          key: ValueKey(variant?.id),
                          controller: _pages,
                          itemCount: images.length,
                          onPageChanged: (i) => setState(() => _page = i),
                          itemBuilder: (_, i) => GestureDetector(
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => FullScreenGallery(
                                  paths: [for (final m in images) m.path],
                                  initial: i,
                                  title: product.name,
                                ),
                              ),
                            ),
                            child: Semantics(
                              image: true,
                              label: '${images[i].altText ?? product.name}, toucher pour agrandir',
                              child: CatalogImage(path: images[i].path, decodeWidth: 1000),
                            ),
                          ),
                        ),
                ),
                Positioned(
                  top: MediaQuery.paddingOf(context).top + MmSpace.s2,
                  left: MmSpace.s2,
                  right: MmSpace.s2,
                  child: Row(
                    children: [
                      _RoundButton(
                        icon: Icons.arrow_back,
                        tooltip: 'Retour',
                        onPressed: () => context.canPop() ? context.pop() : context.go('/'),
                      ),
                      const Spacer(),
                      _RoundButton(
                        icon: Icons.share_outlined,
                        tooltip: 'Partager',
                        onPressed: () {
                          final photo = images.isEmpty
                              ? product.thumbPath
                              : images[_page.clamp(0, images.length - 1)].path;
                          unawaited(
                            ref.read(productSharerProvider)(
                              subject: product.name,
                              imageUrl: photo == null ? null : ref.read(shopRepositoryProvider).publicUrl(photo),
                              text: display.shareText(
                                name: product.name,
                                price: shownPrice == null ? '' : '${mmAmount(shownPrice.current)} FCFA',
                                oldPrice: shownPrice != null && shownPrice.onPromo
                                    ? '${mmAmount(shownPrice.regular)} FCFA'
                                    : null,
                              ),
                            ),
                          );
                        },
                      ),
                      const SizedBox(width: MmSpace.s2),
                      _RoundButton(
                        key: _cartKey,
                        icon: Icons.shopping_cart_outlined,
                        tooltip: cartCount > 0 ? 'Panier, $cartCount article${cartCount > 1 ? 's' : ''}' : 'Panier',
                        badge: cartCount,
                        onPressed: () => context.push(CartPage.route),
                      ),
                    ],
                  ),
                ),
                if (images.length > 1)
                  Positioned(
                    left: MmSpace.s3,
                    bottom: MmSpace.s3,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                      decoration: BoxDecoration(
                        color: MmColors.ink.withValues(alpha: 0.75),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '${_page + 1} / ${images.length}',
                        style: text.bodySmall?.copyWith(color: Colors.white),
                      ),
                    ),
                  ),
                // Favori en bas à droite de la photo (maquette FP-M-Fiche).
                Positioned(
                  right: MmSpace.s2,
                  bottom: MmSpace.s2,
                  child: FavoriteButton(product: product),
                ),
              ],
            ),
          ),
          GalleryThumbnails(
            paths: [for (final m in images) m.path],
            current: _page,
            onTap: (i) => _pages.animateToPage(i, duration: MmMotion.transition, curve: Curves.easeOut),
          ),
          if (template == null && shownPrice != null && shownPrice.onPromo && product.promoEndsAt != null)
            PromoCountdownStrip(endsAt: product.promoEndsAt!),
          section([
            if (template == null)
              ShopPriceText(
                key: const ValueKey('product-price'),
                price: shownPrice,
                fromPrefix: shownVariant == null && product.hasVariablePrice,
                large: true,
                discount: discount,
              ),
            if (product.brand case final brand?)
              Text(
                brand,
                key: const ValueKey('product-brand'),
                style: text.bodyMedium?.copyWith(color: MmColors.inkMuted, fontWeight: FontWeight.w600),
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: Text(product.name, style: text.titleLarge?.copyWith(height: 1.3))),
                if (editRoute != null) ...[
                  const SizedBox(width: MmSpace.s2),
                  IconButton.filled(
                    key: const ValueKey('edit-product'),
                    tooltip: 'Modifier cet article',
                    style: IconButton.styleFrom(
                      backgroundColor: MmColors.primary,
                      foregroundColor: MmColors.highlight,
                      minimumSize: const Size.square(MmSizes.touchTarget),
                    ),
                    icon: const Icon(Icons.edit_outlined, size: 22),
                    onPressed: () => context.push(editRoute),
                  ),
                ],
              ],
            ),
            if (template == null && (ratings != null || sold != null))
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (ratings != null)
                    RatingBadge(key: const ValueKey('product-rating'), summary: rating ?? noRating, large: true),
                  if (sold != null)
                    Text(
                      '${ratings != null ? ' · ' : ''}${mmSold(sold)}',
                      key: const ValueKey('product-sold'),
                      style: text.bodyMedium?.copyWith(color: MmColors.ink, fontWeight: FontWeight.w700),
                    ),
                ],
              ),
          ]),
          if (template == null && product.seller != null) _SellerRow(product: product),
          if (widget.templateId != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, MmSpace.s2, 12, 0),
              child: template == null
                  ? MmBanner(
                      kind: templates!.isLoading ? MmBannerKind.info : MmBannerKind.warning,
                      message: templates.isLoading ? 'Chargement du modèle…' : 'Ce modèle n\'est plus disponible.',
                    )
                  : _TemplateTile(template: template),
            ),
          section([
            if (colors.isNotEmpty) ...[
              Text.rich(
                TextSpan(
                  children: [
                    const TextSpan(
                      text: 'Couleur',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    if (color != null) TextSpan(text: ' : $color'),
                  ],
                ),
                style: text.bodyMedium,
              ),
              Wrap(
                spacing: MmSpace.s2,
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
                          width: 48,
                          height: 48,
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: c.name == color ? MmColors.primary : MmColors.border,
                              width: c.name == color ? 2 : 1,
                            ),
                          ),
                          child: ColorDot(hex: c.hex, size: 36),
                        ),
                      ),
                    ),
                ],
              ),
            ],
            if (sizes.isNotEmpty) ...[
              Row(
                children: [
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          const TextSpan(
                            text: 'Taille',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                          if (_size != null) TextSpan(text: ' : $_size'),
                        ],
                      ),
                      style: text.bodyMedium,
                    ),
                  ),
                  if (catalog.value != null) SizeGuideLink(product: product, catalog: catalog.value!),
                ],
              ),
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
              if (unavailableSizes.isNotEmpty && unavailableSizes.length < sizes.length)
                Text(
                  '${_joinFr(unavailableSizes)} indisponible${unavailableSizes.length > 1 ? 's' : ''} en $color',
                  style: text.bodySmall?.copyWith(color: MmColors.inkMuted),
                ),
            ],
            if (forSale && display.lowStockNote && !atMax)
              LowStockNote(productId: product.id, variantId: selectedVariant?.id),
            if (variant?.material != null) Text('Matière : ${variant!.material}', style: text.bodySmall),
            if (selectedVariant != null && !selectedVariant.available)
              const MmBanner(kind: MmBannerKind.warning, message: 'Cette combinaison est momentanément indisponible.'),
            if ((!product.hasAvailableVariant || soldOut) && product.variants.isNotEmpty)
              const MmBanner(kind: MmBannerKind.warning, message: 'Ce produit est momentanément indisponible.'),
            if (forSale)
              Row(
                children: [
                  Expanded(
                    child: Text('Quantité', style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w700)),
                  ),
                  QuantityStepper(
                    value: quantity,
                    onChanged: soldOut ? null : (q) => setState(() => _quantity = q),
                    max: maxQty < 1 ? 1 : maxQty,
                  ),
                ],
              ),
            if (atMax)
              Container(
                key: const ValueKey('qty-max'),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(color: const Color(0xFFFFF7ED), borderRadius: BorderRadius.circular(10)),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.info_outline, size: 18, color: MmColors.discount),
                    const SizedBox(width: MmSpace.s2),
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          children: available != null && maxQty == available
                              ? [
                                  TextSpan(
                                    text: 'Plus que $available en stock',
                                    style: const TextStyle(fontWeight: FontWeight.w700),
                                  ),
                                  const TextSpan(text: ' : vous avez atteint la quantité disponible.'),
                                ]
                              : [TextSpan(text: '$maxQty au plus par commande pour cet article.')],
                        ),
                        style: text.bodySmall?.copyWith(color: MmColors.ink),
                      ),
                    ),
                  ],
                ),
              ),
          ]),
          // Description juste après la quantité (demande du 26/12/2026).
          if (product.description != null && product.description!.isNotEmpty)
            section([
              Text('Description', style: text.titleMedium),
              MmRichText(
                product.description!,
                style: text.bodyMedium?.copyWith(color: MmColors.inkMuted, height: 1.45),
                onLink: (u) => ref.read(externalLinkLauncherProvider)(u),
              ),
            ]),
          if (forSale)
            section([
              DeliveryEstimateRow(seller: product.seller),
              const PurchaseProtectionRows(),
              if (whatsapp != null)
                InkWell(
                  onTap: () async {
                    final uri = Uri.https('wa.me', '/${whatsapp.replaceAll('+', '')}', {
                      'text': 'Bonjour BurkiBuy, j’ai une question sur l’article « ${product.name} ».',
                    });
                    final opened = await ref.read(externalLinkLauncherProvider)(uri);
                    if (!opened && context.mounted) {
                      MmToast.show(
                        context,
                        'WhatsApp n’a pas pu s’ouvrir. Numéro de BurkiBuy : $whatsapp',
                        kind: MmBannerKind.warning,
                      );
                    }
                  },
                  child: const _InfoRow(
                    icon: Icons.chat_outlined,
                    title: 'Une question ?',
                    subtitle: 'Écrivez à BurkiBuy sur WhatsApp',
                    trailing: Icon(Icons.chevron_right, color: MmColors.inkMuted),
                  ),
                ),
            ]),
          if (template == null)
            Padding(
              padding: const EdgeInsets.only(top: MmSpace.s2),
              child: ProductReviewsSection(
                productId: product.id,
                canReply:
                    seller != null &&
                    ref.watch(myShopProvider).value?.id == seller.id &&
                    (ref.watch(marketplaceInfoProvider).value?.reviewReplies ?? false),
              ),
            ),
          if (catalog.value != null)
            SimilarProductsStrip(
              products: similarProducts(
                product,
                const ShopFilter().apply(catalog.value!, forSaleOnly: !personalization),
              ),
              onOpen: (p) => context.push(ProductPage.routeFor(p.id)),
            ),
        ],
      ),
      bottomNavigationBar: MmActionBar(
        children: [
          if (template == null && forSale && (!canAct || soldOut) && product.variants.isNotEmpty)
            BackInStockButton(product: product, variantId: selectedVariant?.id)
          else if (template == null) ...[
            if (forSale || !personalization)
              Row(
                children: [
                  Expanded(
                    child: PillButton(
                      key: _addKey,
                      label: 'Ajouter au panier',
                      outlined: true,
                      onPressed: canAct && forSale && !_buying ? () => buy(checkout: false) : null,
                    ),
                  ),
                  const SizedBox(width: MmSpace.s2),
                  Expanded(
                    child: PillButton(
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

/// « Vendu par Awa Mode » : ouvre la boutique ; un article de vendeur peut être signalé.
class _SellerRow extends ConsumerWidget {
  const _SellerRow({required this.product});

  final ShopProduct product;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = product.seller!;
    final mine = ref.watch(myShopProvider).value?.id == s.id;
    final reports = ref.watch(marketplaceInfoProvider).value?.reportsEnabled ?? true;
    return Padding(
      padding: const EdgeInsets.only(top: MmSpace.s2),
      child: Material(
        color: MmColors.tile,
        child: ListTile(
          key: const ValueKey('product-seller'),
          leading: ShopLogo(name: s.name, path: s.logoPath, size: 40),
          title: Row(
            children: [
              Flexible(
                child: Text(
                  'Vendu par ${s.name}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5),
                ),
              ),
              if (s.verified) ...[const SizedBox(width: 6), const VerifiedMark(label: false)],
            ],
          ),
          subtitle: Text(s.city, style: const TextStyle(fontSize: 13, color: MmColors.inkMuted)),
          trailing: s.isPlatform || mine || !reports
              ? const Icon(Icons.chevron_right, color: MmColors.inkMuted)
              : TextButton(
                  key: const ValueKey('report-product'),
                  style: TextButton.styleFrom(foregroundColor: MmColors.inkMuted),
                  onPressed: () => openReport(context, ref, s.id, productId: product.id),
                  child: const Text('Signaler'),
                ),
          onTap: () => context.push(PublicShopPage.routeFor(s.id)),
        ),
      ),
    );
  }
}

/// « XL », « XL et XXL », « L, XL et XXL ».
String _joinFr(List<String> items) =>
    items.length < 2 ? items.join() : '${items.sublist(0, items.length - 1).join(', ')} et ${items.last}';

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
          // Indisponible : grisée, sans rayure (maquette FP-M-Fiche).
          decoration: BoxDecoration(
            color: selected ? MmColors.ink : (available ? MmColors.tile : MmColors.surfaceMuted),
            borderRadius: BorderRadius.circular(MmRadius.md),
            border: Border.all(color: selected ? MmColors.ink : (available ? MmColors.border : MmColors.surfaceMuted)),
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
                  color: selected ? Colors.white : (available ? MmColors.ink : MmColors.disabled),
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
          ? Center(
              child: SingleChildScrollView(
                child: MmEmptyState(
                  icon: Icons.favorite_border,
                  title: 'Aucun favori pour le moment',
                  message: 'Touchez le cœur d’un article pour le retrouver ici.',
                  actionLabel: 'Voir les produits',
                  onAction: () => openProducts(context, ref),
                ),
              ),
            )
          : CustomScrollView(
              slivers: [
                SliverToBoxAdapter(child: PriceAlertsSwitch(productIds: [for (final p in products) p.id])),
                SliverPadding(
                  padding: const EdgeInsets.all(MmSizes.pageGutter),
                  sliver: ProductGrid(
                    products: products,
                    showFavorite: true,
                    onOpen: (p) => context.push(ProductPage.routeFor(p.id)),
                  ),
                ),
              ],
            ),
    );
  }
}

/// Bouton rond blanc posé sur la photo (design A).
class _RoundButton extends StatelessWidget {
  const _RoundButton({super.key, required this.icon, required this.tooltip, required this.onPressed, this.badge = 0});

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final int badge;

  @override
  Widget build(BuildContext context) {
    final i = Icon(icon, color: MmColors.ink);
    return Material(
      color: Colors.white.withValues(alpha: 0.92),
      shape: const CircleBorder(),
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        icon: badge > 0
            ? Badge(
                label: MmBounce(
                  value: badge,
                  child: Text('$badge', style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
                backgroundColor: MmColors.brandYellow,
                textColor: MmColors.ink,
                child: i,
              )
            : i,
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.icon, required this.title, required this.subtitle, this.trailing});

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Icon(icon, color: MmColors.ink),
          const SizedBox(width: MmSpace.s3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                Text(subtitle, style: text.bodySmall?.copyWith(color: MmColors.inkMuted)),
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

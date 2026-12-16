import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/rendering.dart' show SliverConstraints, SliverGridLayout, SliverGridRegularTileLayout;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../design_system/components/mm_banner.dart';
import '../../../../design_system/components/mm_toast.dart';
import '../../../../design_system/components/mm_v2.dart';
import '../../../../design_system/tokens.g.dart';
import '../../data/catalog_repository.dart';
import '../../domain/shop_models.dart';
import '../../../reviews/presentation/review_widgets.dart';
import 'shop_providers.dart';
import '../../../auth/presentation/guest_widgets.dart' show requireAccount;

/// Chargement des images réseau (remplaçable dans les tests, sans accès disque).
typedef CatalogImageLoader = Widget Function(
  String url, {
  required BoxFit fit,
  required int decodeWidth,
  required Widget placeholder,
});

final catalogImageLoaderProvider = Provider<CatalogImageLoader>(
  (ref) =>
      (url, {required fit, required decodeWidth, required placeholder}) => CachedNetworkImage(
        imageUrl: url,
        fit: fit,
        memCacheWidth: decodeWidth,
        fadeInDuration: MmMotion.feedback,
        placeholder: (_, _) => placeholder,
        errorWidget: (_, _, _) => placeholder,
      ),
);

/// Image du catalogue mise en cache sur le téléphone (consultation hors connexion,
/// moins de données sur réseau lent). Taille décodée limitée pour les téléphones modestes.
class CatalogImage extends ConsumerWidget {
  const CatalogImage({super.key, required this.path, this.fit = BoxFit.cover, this.decodeWidth = 600});

  final String? path;
  final BoxFit fit;
  final int decodeWidth;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const placeholder = ColoredBox(
      color: MmColors.background,
      child: Center(child: Icon(Icons.image_outlined, color: MmColors.disabled, size: 32)),
    );
    if (path == null) return placeholder;
    return ref.watch(catalogImageLoaderProvider)(
      ref.read(shopRepositoryProvider).publicUrl(path!),
      fit: fit,
      decodeWidth: decodeWidth,
      placeholder: placeholder,
    );
  }
}

/// Cœur des favoris (mise à jour optimiste ; toast d'erreur si hors connexion).
class FavoriteButton extends ConsumerWidget {
  const FavoriteButton({super.key, required this.product, this.onTile = true});

  final ShopProduct product;
  final bool onTile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isFavorite = ref.watch(favoritesProvider).value?.contains(product.id) ?? false;
    final icon = Icon(
      isFavorite ? Icons.favorite : Icons.favorite_border,
      color: isFavorite ? MmColors.primary : MmColors.ink,
      size: 20,
    );
    return Semantics(
      button: true,
      toggled: isFavorite,
      label: isFavorite ? 'Retirer ${product.name} des favoris' : 'Ajouter ${product.name} aux favoris',
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: onTile ? MmColors.tile : Colors.transparent,
          shape: BoxShape.circle,
          boxShadow: onTile ? MmShadows.light : null,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: () async {
              if (!await requireAccount(context, ref, 'Créez un compte pour garder vos favoris.')) return;
              try {
                await ref.read(favoritesProvider.notifier).toggle(product.id);
              } on CatalogFailure catch (e) {
                if (context.mounted) MmToast.show(context, e.message, kind: MmBannerKind.error);
              }
            },
            child: SizedBox.square(dimension: MmSizes.touchTarget - 8, child: icon),
          ),
        ),
      ),
    );
  }
}

/// Ratio hauteur/largeur de la photo des cartes v2 (maquette V2-Accueil).
const productCardImageRatio = 0.86;

/// Hauteur d'une carte v2 pour une largeur donnée, à la taille de texte du téléphone : toutes les cartes d'une
/// grille ont la même hauteur, et rien n'est coupé même en caractères agrandis (audit UX du 15/12).
double productCardExtent(TextScaler scaler, double width) {
  double line(double size, [double h = 1.3]) => scaler.scale(size) * h;
  return width * productCardImageRatio +
      8 + // marge haute
      line(13) * 2 + // nom, deux lignes réservées
      4 +
      line(16, 1.2) +
      line(12) + // prix et ancien prix
      4 +
      line(12) + // note et ventes
      12; // marge basse (et arrondis des polices)
}

/// Carte article v2 (D27) : photo, cœur, remise, nom sur deux lignes, prix jamais tronqué, note et ventes.
/// La mention de livraison de la maquette viendra avec les délais par ville (lot 10.4, donnée à fournir).
class ProductCard extends ConsumerWidget {
  const ProductCard({super.key, required this.product, required this.onTap, this.showPrice = true, this.flat = false});

  final ShopProduct product;
  final VoidCallback onTap;

  /// Prix, ancien prix barré et réduction (boutique, lot 7.2).
  final bool showPrice;

  /// Carte posée sur une section blanche : bordure fine, sans ombre.
  final bool flat;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final price = showPrice ? product.fromPrice(DateTime.now()) : null;
    final rating = ref.watch(ratingSummariesProvider).value?[product.id];
    final sold = ref.watch(salesCountsProvider).value?[product.id];
    final scaler = MediaQuery.textScalerOf(context);
    final radius = BorderRadius.circular(12);
    return Semantics(
      button: true,
      label: product.name,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: MmColors.tile,
          borderRadius: radius,
          boxShadow: flat ? null : MmShadows.light,
          border: flat ? Border.all(color: MmColors.border) : null,
        ),
        child: Material(
          type: MaterialType.transparency,
          borderRadius: radius,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: LayoutBuilder(
              builder: (context, c) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: c.maxWidth * productCardImageRatio,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        ColoredBox(
                          color: MmColors.surfaceMuted,
                          child: CatalogImage(path: product.thumbPath, decodeWidth: 400),
                        ),
                        Positioned(top: 2, right: 2, child: FavoriteButton(product: product)),
                        if (price != null && price.onPromo)
                          Positioned(top: 8, left: 8, child: DiscountBadge(percent: price.discountPercent)),
                        if (!product.hasAvailableVariant && product.variants.isNotEmpty)
                          const Positioned(
                            left: 6,
                            bottom: 6,
                            child: MmStatusPill(label: 'Indisponible', kind: MmPillKind.mute),
                          ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            height: scaler.scale(13) * 1.3 * 2,
                            child: Text(
                              product.name,
                              style: const TextStyle(fontSize: 13, height: 1.3, color: MmColors.ink),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(height: 4),
                          if (showPrice)
                            price == null
                                ? SizedBox(
                                    height: MmPrice.extent(context),
                                    child: const Text(
                                      'Prix bientôt disponible',
                                      style: TextStyle(fontSize: 12, color: MmColors.inkMuted),
                                    ),
                                  )
                                : MmPrice(
                                    current: price.current,
                                    regular: price.regular,
                                    fromPrefix: product.hasVariablePrice,
                                  ),
                          const SizedBox(height: 4),
                          MmRatingLine(average: rating?.average, sold: sold),
                        ],
                      ),
                    ),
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

/// Squelette d'une carte v2, de la même hauteur (chargement des grilles).
class ProductCardSkeleton extends StatelessWidget {
  const ProductCardSkeleton({super.key});

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(color: MmColors.tile, borderRadius: BorderRadius.circular(12)),
    child: LayoutBuilder(
      builder: (context, c) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MmSkeleton(width: c.maxWidth, height: c.maxWidth * productCardImageRatio, radius: 12),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                MmSkeleton(width: c.maxWidth * .8),
                MmSkeleton(width: c.maxWidth * .5),
                MmSkeleton(width: c.maxWidth * .4, height: 16),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// Grille de chargement : cartes squelettes de la même taille que les vraies (pas de saut à l'affichage).
class ProductGridSkeleton extends StatelessWidget {
  const ProductGridSkeleton({super.key, this.count = 4, this.sliver = false});

  final int count;
  final bool sliver;

  @override
  Widget build(BuildContext context) {
    final delegate = ProductGridDelegate(scaler: MediaQuery.textScalerOf(context));
    if (sliver) {
      return SliverGrid(
        gridDelegate: delegate,
        delegate: SliverChildBuilderDelegate((_, _) => const ProductCardSkeleton(), childCount: count),
      );
    }
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      gridDelegate: delegate,
      itemCount: count,
      itemBuilder: (_, _) => const ProductCardSkeleton(),
    );
  }
}

/// Grille v2 : deux colonnes de cartes de même hauteur, calculée avec la taille de texte.
class ProductGridDelegate extends SliverGridDelegate {
  const ProductGridDelegate({required this.scaler, this.spacing = MmSpace.s2, this.columns = 2});

  final TextScaler scaler;
  final double spacing;
  final int columns;

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) {
    final width = (constraints.crossAxisExtent - spacing * (columns - 1)) / columns;
    final extent = productCardExtent(scaler, width);
    return SliverGridRegularTileLayout(
      crossAxisCount: columns,
      mainAxisStride: extent + spacing,
      crossAxisStride: width + spacing,
      childMainAxisExtent: extent,
      childCrossAxisExtent: width,
      reverseCrossAxis: axisDirectionIsReversed(constraints.crossAxisDirection),
    );
  }

  @override
  bool shouldRelayout(ProductGridDelegate oldDelegate) =>
      oldDelegate.scaler != scaler || oldDelegate.spacing != spacing || oldDelegate.columns != columns;
}

/// Pastille orange « −20 % » (texte #111827 sur orange, D2).
class DiscountBadge extends StatelessWidget {
  const DiscountBadge({super.key, required this.percent});

  final int percent;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(color: MmColors.primary, borderRadius: BorderRadius.circular(6)),
    child: Text(
      '−$percent %',
      style: Theme.of(context).textTheme.labelSmall?.copyWith(color: MmColors.onPrimary, fontWeight: FontWeight.w700),
    ),
  );
}

/// Hauteur de la petite carte des ventes flash pour une largeur donnée.
double flashCardExtent(TextScaler scaler, double width) =>
    width + 6 + scaler.scale(12) * 1.3 + scaler.scale(14) * 1.2 + scaler.scale(12) * 1.3 + 2;

/// Petite carte des ventes flash v2 : photo carrée avec réduction, nom, prix sur sa ligne, ancien prix dessous.
class FlashProductCard extends StatelessWidget {
  const FlashProductCard({super.key, required this.product, required this.onTap});

  final ShopProduct product;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final price = product.fromPrice(DateTime.now());
    return Semantics(
      button: true,
      label: product.name,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 1,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ColoredBox(
                      color: MmColors.surfaceMuted,
                      child: CatalogImage(path: product.thumbPath, decodeWidth: 300),
                    ),
                    if (price != null && price.onPromo)
                      Positioned(top: 6, left: 6, child: DiscountBadge(percent: price.discountPercent)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              product.name,
              style: const TextStyle(fontSize: 12, height: 1.3, color: MmColors.ink),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            if (price != null)
              MmPrice(
                current: price.current,
                regular: price.regular,
                fromPrefix: product.hasVariablePrice,
                size: MmPriceSize.small,
              ),
          ],
        ),
      ),
    );
  }
}

class ColorDot extends StatelessWidget {
  const ColorDot({super.key, required this.hex, this.size = 16});

  final String? hex;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = hex == null ? MmColors.background : Color(int.parse('FF${hex!.substring(1)}', radix: 16));
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: MmColors.border),
      ),
    );
  }
}

/// Grille 2 colonnes de produits (cartes v2 de même hauteur).
class ProductGrid extends StatelessWidget {
  const ProductGrid({super.key, required this.products, required this.onOpen});

  final List<ShopProduct> products;
  final ValueChanged<ShopProduct> onOpen;

  @override
  Widget build(BuildContext context) => SliverGrid(
    gridDelegate: ProductGridDelegate(scaler: MediaQuery.textScalerOf(context)),
    delegate: SliverChildBuilderDelegate(
      (_, i) => ProductCard(product: products[i], onTap: () => onOpen(products[i])),
      childCount: products.length,
    ),
  );
}

/// Bandeau « hors connexion » (catalogue conservé sur le téléphone).
class OfflineBanner extends StatelessWidget {
  const OfflineBanner({super.key, required this.catalog});

  final ShopCatalog catalog;

  @override
  Widget build(BuildContext context) {
    final d = catalog.fetchedAt.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return MmBanner(
      kind: MmBannerKind.warning,
      message: 'Hors connexion : catalogue du ${two(d.day)}/${two(d.month)} à ${two(d.hour)} h ${two(d.minute)}.',
    );
  }
}

/// Icône d'une catégorie d'après son nom (aucune image de catégorie fournie pour l'instant).
IconData categoryIcon(ShopCategory c) {
  final s = c.slug;
  bool has(List<String> words) => words.any(s.contains);
  if (has(['t-shirt', 'tshirt', 'tee', 'polo', 'sweat', 'vetement', 'textile', 'pull'])) return Icons.checkroom;
  if (has(['casquette', 'chapeau', 'bob'])) return Icons.face_retouching_natural_outlined;
  if (has(['mug', 'tasse'])) return Icons.local_cafe_outlined;
  if (has(['gourde', 'bouteille'])) return Icons.water_drop_outlined;
  if (has(['coque', 'telephone', 'phone'])) return Icons.phone_android;
  if (has(['sac', 'tote'])) return Icons.shopping_bag_outlined;
  if (has(['gadget', 'objet', 'promo'])) return Icons.devices_other_outlined;
  return Icons.category_outlined;
}

/// Prix affiché (lot 7.1) : prix actuel, ancien prix barré et réduction pendant une promotion.
class ShopPriceText extends StatelessWidget {
  const ShopPriceText({
    super.key,
    required this.price,
    this.fromPrefix = false,
    this.large = false,
    this.compact = false,
  });

  final ShopPrice? price;

  /// « À partir de » quand le prix dépend de la variante.
  final bool fromPrefix;
  final bool large;

  /// Carte : une ligne, sans pastille de réduction (affichée sur la photo).
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final p = price;
    if (p == null) {
      return Text(
        'Prix bientôt disponible',
        style: Theme.of(context).textTheme.bodySmall?.copyWith(color: MmColors.inkMuted),
      );
    }
    // Prix v2 : le montant n'est jamais coupé ; ancien prix et remise à côté (fiche) ou dessous (carte).
    final value = MmPrice(
      current: p.current,
      regular: p.regular,
      size: large ? MmPriceSize.hero : MmPriceSize.card,
      inline: !compact,
      reserveSecondLine: compact,
    );
    if (!fromPrefix || compact) {
      return compact ? MmPrice(current: p.current, regular: p.regular, fromPrefix: fromPrefix) : value;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text('À partir de', style: TextStyle(fontSize: 12, color: MmColors.inkMuted)),
        value,
      ],
    );
  }
}

/// Bouton « pilule » du design A : orange plein (texte #111827, D2) ou contour orange.
class PillButton extends StatelessWidget {
  const PillButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.outlined = false,
    this.loading = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool outlined;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !loading;
    final style = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size.fromHeight(48)),
      padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 14)),
      shape: const WidgetStatePropertyAll(StadiumBorder()),
      textStyle: const WidgetStatePropertyAll(
        TextStyle(fontFamily: MmFonts.heading, fontWeight: FontWeight.w600, fontSize: 15),
      ),
      foregroundColor: WidgetStatePropertyAll(enabled ? MmColors.ink : MmColors.disabled),
      backgroundColor: WidgetStatePropertyAll(
        outlined ? MmColors.tile : (enabled || loading ? MmColors.primary : MmColors.border),
      ),
      side: outlined
          ? WidgetStatePropertyAll(BorderSide(color: enabled ? MmColors.primary : MmColors.border, width: 2))
          : null,
      overlayColor: WidgetStatePropertyAll(MmColors.ink.withValues(alpha: 0.06)),
    );
    final child = loading
        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: MmColors.ink))
        : Text(label, maxLines: 1, overflow: TextOverflow.ellipsis);
    return outlined
        ? OutlinedButton(style: style, onPressed: enabled ? onPressed : null, child: child)
        : FilledButton(style: style, onPressed: enabled ? onPressed : null, child: child);
  }
}

/// Bandeau orange « Vente flash · Fin dans hh:mm:ss » de la fiche article (promotion datée).
class PromoCountdownStrip extends StatefulWidget {
  const PromoCountdownStrip({super.key, required this.endsAt});

  final DateTime endsAt;

  @override
  State<PromoCountdownStrip> createState() => _PromoCountdownStripState();
}

class _PromoCountdownStripState extends State<PromoCountdownStrip> {
  Timer? _timer;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _now = DateTime.now());
      if (!widget.endsAt.isAfter(_now)) _timer?.cancel();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final left = widget.endsAt.difference(_now);
    if (left.isNegative) return const SizedBox.shrink();
    String two(int v) => v.toString().padLeft(2, '0');
    final clock = '${two(left.inHours % 24)}:${two(left.inMinutes % 60)}:${two(left.inSeconds % 60)}';
    final style = Theme.of(context).textTheme.bodyMedium
        ?.copyWith(color: MmColors.onPrimary, fontWeight: FontWeight.w700);
    return Container(
      color: MmColors.primary,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          const Icon(Icons.timer_outlined, size: 18, color: MmColors.onPrimary),
          const SizedBox(width: MmSpace.s2),
          Text('Vente flash', style: style),
          const Spacer(),
          Text(
            left.inDays >= 1 ? 'Fin dans ${left.inDays} j $clock' : 'Fin dans $clock',
            style: style?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
          ),
        ],
      ),
    );
  }
}

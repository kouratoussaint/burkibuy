import '../../../admin/presentation/peek.dart';

import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/rendering.dart' show SliverConstraints, SliverGridLayout, SliverGridRegularTileLayout;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../design_system/components/mm_image_viewer.dart';

import '../../../../core/feedback/feedback.dart';
import '../../../../design_system/components/mm_motion.dart';

import '../../../../design_system/components/mm_banner.dart';
import '../../../../design_system/components/mm_blink.dart';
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
  const CatalogImage({super.key, required this.path, this.fit = BoxFit.cover, this.decodeWidth = 600, this.zoomTitle});

  final String? path;
  final BoxFit fit;
  final int decodeWidth;

  /// Agrandissable (correction du 19/12/2026 : « partout où il y a une photo, on peut l'afficher en grand ») :
  /// un toucher l'ouvre dans le lecteur plein écran, avec ce titre. Laissé vide là où la photo ouvre autre chose
  /// (carte d'article, bannière).
  final String? zoomTitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const placeholder = ColoredBox(
      color: MmColors.background,
      child: Center(child: Icon(Icons.image_outlined, color: MmColors.disabled, size: 32)),
    );
    if (path == null) return placeholder;
    final url = ref.read(shopRepositoryProvider).publicUrl(path!);
    final image = ref.watch(catalogImageLoaderProvider)(
      url,
      fit: fit,
      decodeWidth: decodeWidth,
      placeholder: placeholder,
    );
    final title = zoomTitle;
    if (title == null) return image;
    return Semantics(
      button: true,
      label: 'Agrandir la photo : $title',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => showMmImageViewer(context, url: url, title: title),
        child: image,
      ),
    );
  }
}

/// Cœur des favoris (mise à jour optimiste ; toast d'erreur si hors connexion).
class FavoriteButton extends ConsumerStatefulWidget {
  const FavoriteButton({super.key, required this.product, this.onTile = true});

  final ShopProduct product;
  final bool onTile;

  @override
  ConsumerState<FavoriteButton> createState() => _FavoriteButtonState();
}

class _FavoriteButtonState extends ConsumerState<FavoriteButton> {
  /// Nombre de « j'aime » donnés ici : chaque nouveau lance les étincelles (D109).
  int _likes = 0;

  @override
  Widget build(BuildContext context) {
    final product = widget.product;
    final onTile = widget.onTile;
    final isFavorite = ref.watch(favoritesProvider).value?.contains(product.id) ?? false;
    final icon = Icon(
      isFavorite ? Icons.favorite : Icons.favorite_border,
      color: isFavorite ? MmColors.primary : MmColors.ink,
      size: 20,
    );
    return Semantics(
      container: true,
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
              final liking = !isFavorite;
              if (liking) {
                ref.read(feedbackProvider).fire(MmSound.like, MmHaptic.light);
                if (context.mounted && mmAnimate(context, ref)) setState(() => _likes++);
              }
              try {
                await ref.read(favoritesProvider.notifier).toggle(product.id);
              } on CatalogFailure catch (e) {
                if (context.mounted) MmToast.show(context, e.message, kind: MmBannerKind.error);
              }
            },
            child: SizedBox.square(
              dimension: MmSizes.touchTarget - 8,
              child: MmLikeBurst(trigger: _likes, child: icon),
            ),
          ),
        ),
      ),
    );
  }
}

/// Ratio hauteur/largeur de la photo des cartes : carte peu haute (demande du 25/12/2026 à 22:19).
const productCardImageRatio = 0.7;

/// Hauteur d'une carte pour une largeur donnée, à la taille de texte du téléphone : toutes les cartes d'une
/// grille ont la même hauteur, et rien n'est coupé même en caractères agrandis (audit UX du 15/12).
double productCardExtent(TextScaler scaler, double width) {
  double line(double size, [double h = 1.3]) => scaler.scale(size) * h;
  return width * productCardImageRatio +
      6 + // marge haute
      line(13, 1.25) * 2 + // nom, deux lignes réservées
      2 +
      line(16, 1.2) + // prix et ancien prix, sur une ligne
      2 +
      line(12) + // note et ventes
      8; // marge basse (et arrondis des polices)
}

/// Carte article, peu haute : photo entière avec la remise dessus (« −1 000 F » ou « −20 % », réglage de la
/// boutique), nom sur deux lignes, prix et ancien prix sur une ligne, note et ventes (seuil réglable).
/// Le cœur n'est plus sur les cartes (16/12/2026) ; il reste sur la page Favoris pour retirer un article.
class ProductCard extends ConsumerWidget {
  const ProductCard({
    super.key,
    required this.product,
    required this.onTap,
    this.showPrice = true,
    this.flat = false,
    this.showFavorite = false,
  });

  final ShopProduct product;
  final VoidCallback onTap;

  /// Prix, ancien prix barré et réduction (boutique, lot 7.2).
  final bool showPrice;

  /// Carte posée sur une section blanche : bordure fine, sans ombre.
  final bool flat;

  /// Cœur sur la photo (page Favoris seulement).
  final bool showFavorite;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final price = showPrice ? product.fromPrice(DateTime.now()) : null;
    final ratings = ref.watch(ratingSummariesProvider).value;
    final rating = ratings?[product.id];
    final display = shopDisplay(ref);
    final sold = display.soldShown(soldOf(ref, product.id), product: false);
    final discount = price == null ? null : display.discountLabel(price.current, price.regular);
    // Arrivée dans la ville du client : livraison rapide sur la photo, sinon sur la dernière ligne si elle est libre.
    final city = ref.watch(deliveryCityProvider);
    final lead = city == null ? null : ref.watch(deliveryLeadProvider).value;
    final hours = lead == null || !product.hasAvailableVariant ? null : leadHoursFor(lead, city, product.seller?.city);
    final fast = hours != null && hours < lead!.fallback;
    final arrival = hours == null || (!fast && sold != null) ? null : arrivalDay(hours, DateTime.now());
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
            onTap: () {
              MmOpenFrom.capture(context);
              onTap();
            },
            // Appui long : aperçu sans quitter la liste (B88).
            onLongPress: () => showPeek(context, PeekType.product, product.id),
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
                          color: flat ? MmColors.surfaceMuted : MmColors.tile,
                          // Photo entière : une robe ou un pagne en hauteur n'est pas coupé.
                          child: CatalogImage(path: product.thumbPath, decodeWidth: 400, fit: BoxFit.contain),
                        ),
                        if (discount != null)
                          Positioned(
                            top: 6,
                            left: 6,
                            child: MmDiscountChip(label: discount, color: MmColors.discount),
                          ),
                        if (showFavorite) Positioned(top: 2, right: 2, child: FavoriteButton(product: product)),
                        if (!product.hasAvailableVariant && product.variants.isNotEmpty)
                          const Positioned(
                            left: 6,
                            bottom: 6,
                            child: MmStatusPill(label: 'Indisponible', kind: MmPillKind.mute),
                          )
                        else if (fast && arrival != null)
                          Positioned(left: 6, bottom: 6, child: _FastPill(label: arrival)),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            height: scaler.scale(13) * 1.25 * 2,
                            child: Text.rich(
                              TextSpan(
                                children: [
                                  if (product.brand case final b?)
                                    TextSpan(
                                      text: '$b ',
                                      style: const TextStyle(fontWeight: FontWeight.w700),
                                    ),
                                  TextSpan(text: product.name),
                                ],
                              ),
                              style: const TextStyle(fontSize: 13, height: 1.25, color: MmColors.ink),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              semanticsLabel: discount == null ? null : '${product.name}, remise $discount',
                            ),
                          ),
                          const SizedBox(height: 2),
                          if (showPrice)
                            SizedBox(
                              height: scaler.scale(16) * 1.2,
                              child: price == null
                                  ? const Text(
                                      'Prix bientôt disponible',
                                      style: TextStyle(fontSize: 12, color: MmColors.inkMuted),
                                    )
                                  : FittedBox(
                                      fit: BoxFit.scaleDown,
                                      alignment: Alignment.centerLeft,
                                      child: MmPrice(
                                        current: price.current,
                                        regular: price.regular,
                                        fromPrefix: product.hasVariablePrice,
                                        inline: true,
                                        short: true,
                                      ),
                                    ),
                            ),
                          const SizedBox(height: 2),
                          Row(
                            children: [
                              Expanded(
                                child: MmRatingLine(average: rating?.average, sold: sold, stars: ratings != null),
                              ),
                              if (arrival != null && !fast) ...[
                                const Icon(Icons.local_shipping_outlined, size: 13, color: MmColors.inkMuted),
                                const SizedBox(width: 3),
                                Text(
                                  arrival,
                                  style: const TextStyle(fontSize: 11.5, height: 1.3, color: MmColors.inkMuted),
                                ),
                              ],
                            ],
                          ),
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

/// Ligne d'article du concept C (maquette KC-Articles, retenue pour « Tous les articles » le 27/12/2026) : photo à
/// gauche, boutique en vert, nom, prix et ancien prix, note et ventes.
class ProductListTile extends ConsumerWidget {
  const ProductListTile({super.key, required this.product, required this.onTap});

  final ShopProduct product;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final price = product.fromPrice(DateTime.now());
    final ratings = ref.watch(ratingSummariesProvider).value;
    final rating = ratings?[product.id];
    final display = shopDisplay(ref);
    final sold = display.soldShown(soldOf(ref, product.id), product: false);
    final discount = price == null ? null : display.discountLabel(price.current, price.regular);
    final city = ref.watch(deliveryCityProvider);
    final lead = city == null ? null : ref.watch(deliveryLeadProvider).value;
    final hours = lead == null || !product.hasAvailableVariant ? null : leadHoursFor(lead, city, product.seller?.city);
    final fast = hours != null && hours < lead!.fallback;
    final arrival = fast ? arrivalDay(hours, DateTime.now()) : null;
    final unavailable = !product.hasAvailableVariant && product.variants.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Semantics(
        button: true,
        label: discount == null ? product.name : '${product.name}, remise $discount',
        excludeSemantics: true,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: MmColors.tile,
            borderRadius: BorderRadius.circular(14),
            boxShadow: MmShadows.light,
          ),
          child: Material(
            type: MaterialType.transparency,
            borderRadius: BorderRadius.circular(14),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: ValueKey('article-${product.id}'),
              onTap: () {
                MmOpenFrom.capture(context);
                onTap();
              },
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: SizedBox.square(
                        dimension: 92,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            ColoredBox(
                              color: MmColors.surfaceMuted,
                              child: CatalogImage(path: product.thumbPath, decodeWidth: 280, fit: BoxFit.contain),
                            ),
                            if (discount != null)
                              Positioned(
                                top: 4,
                                left: 4,
                                child: MmDiscountChip(label: discount, color: MmColors.discount),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 3,
                        children: [
                          if (product.seller?.name case final shop? when shop.isNotEmpty)
                            Text(
                              shop,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: MmColors.primary,
                              ),
                            ),
                          Text.rich(
                            TextSpan(
                              children: [
                                if (product.brand case final b?)
                                  TextSpan(
                                    text: '$b ',
                                    style: const TextStyle(fontWeight: FontWeight.w700),
                                  ),
                                TextSpan(text: product.name),
                              ],
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w600, height: 1.3, color: MmColors.ink),
                          ),
                          if (price == null)
                            const Text(
                              'Prix bientôt disponible',
                              style: TextStyle(fontSize: 12, color: MmColors.inkMuted),
                            )
                          else
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: MmPrice(
                                current: price.current,
                                regular: price.regular,
                                fromPrefix: product.hasVariablePrice,
                                inline: true,
                              ),
                            ),
                          MmRatingLine(average: rating?.average, sold: sold, stars: ratings != null),
                          if (unavailable)
                            const MmStatusPill(label: 'Indisponible', kind: MmPillKind.mute)
                          else if (arrival != null)
                            _FastPill(label: arrival),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Liste d'articles du concept C (une ligne par article).
class ProductList extends StatelessWidget {
  const ProductList({super.key, required this.products, required this.onOpen});

  final List<ShopProduct> products;
  final ValueChanged<ShopProduct> onOpen;

  @override
  Widget build(BuildContext context) => SliverList.builder(
    itemCount: products.length,
    itemBuilder: (_, i) => ProductListTile(product: products[i], onTap: () => onOpen(products[i])),
  );
}

/// Chargement de la liste du concept C : lignes squelettes de la même hauteur.
class ProductListSkeleton extends StatelessWidget {
  const ProductListSkeleton({super.key, this.count = 5});

  final int count;

  @override
  Widget build(BuildContext context) => SliverList.builder(
    itemCount: count,
    itemBuilder: (_, _) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: DecoratedBox(
        decoration: BoxDecoration(color: MmColors.tile, borderRadius: BorderRadius.circular(14)),
        child: const Padding(
          padding: EdgeInsets.all(10),
          child: Row(
            children: [
              MmSkeleton(width: 92, height: 92, radius: 12),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 8,
                  children: [MmSkeleton(width: 80), MmSkeleton(width: 170), MmSkeleton(width: 100, height: 16)],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Livraison rapide, sur la photo : la dernière ligne de la carte reste à la note et aux ventes.
class _FastPill extends StatelessWidget {
  const _FastPill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(color: Colors.white.withValues(alpha: .94), borderRadius: BorderRadius.circular(999)),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.local_shipping_outlined, size: 13, color: MmColors.successInk),
        const SizedBox(width: 3),
        Text(
          label,
          style: const TextStyle(fontSize: 11, height: 1.3, fontWeight: FontWeight.w600, color: MmColors.successInk),
        ),
      ],
    ),
  );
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
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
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
  const ProductGrid({super.key, required this.products, required this.onOpen, this.showFavorite = false});

  final List<ShopProduct> products;
  final ValueChanged<ShopProduct> onOpen;

  /// Cœur sur les cartes (page Favoris).
  final bool showFavorite;

  @override
  Widget build(BuildContext context) => SliverGrid(
    gridDelegate: ProductGridDelegate(scaler: MediaQuery.textScalerOf(context)),
    delegate: SliverChildBuilderDelegate(
      (_, i) => ProductCard(product: products[i], onTap: () => onOpen(products[i]), showFavorite: showFavorite),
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

/// Icône d'une catégorie ou d'un type de produits, d'après son adresse. Le premier mot trouvé l'emporte.
IconData categoryIcon(ShopCategory c) {
  for (final (words, icon) in _categoryIcons) {
    if (words.any(c.slug.contains)) return icon;
  }
  return Icons.category_outlined;
}

const _categoryIcons = <(List<String>, IconData)>[
  // Catégories principales.
  (['telephone-electronique'], Icons.phone_android),
  (['mode-accessoires'], Icons.checkroom),
  (['beaute-sante'], Icons.spa_outlined),
  (['maison-electromenager'], Icons.chair_outlined),
  (['alimentation-boisson'], Icons.local_grocery_store_outlined),
  (['solaire', 'onduleur'], Icons.solar_power_outlined),
  (['bebe', 'couche', 'poussette'], Icons.child_friendly_outlined),
  (['auto-moto', 'moto'], Icons.two_wheeler_outlined),
  (['ecole-bureau', 'ecole'], Icons.backpack_outlined),
  // Types de produits.
  (['smartphone', 'telephone', 'coque'], Icons.phone_android),
  (['tablette'], Icons.tablet_android),
  (['ordinateur'], Icons.laptop),
  (['television'], Icons.tv),
  (['casques-ecouteurs', 'casques', 'enceinte'], Icons.headphones_outlined),
  (['montre'], Icons.watch_outlined),
  (['chargeur', 'batterie'], Icons.battery_charging_full),
  (['photo', 'camera'], Icons.photo_camera_outlined),
  (['chaussure'], Icons.directions_walk),
  (['sac', 'tote'], Icons.shopping_bag_outlined),
  (['vetement', 'pagne', 'shirt', 'polo', 'robe', 'textile', 'casquette', 'chapeau'], Icons.checkroom),
  (['cheveux', 'rasage'], Icons.content_cut),
  (['soin', 'maquillage', 'parfum', 'hygiene', 'karite'], Icons.spa_outlined),
  (['cuisine', 'vaisselle', 'mug'], Icons.restaurant_outlined),
  (['electromenager', 'refrigerateur'], Icons.kitchen_outlined),
  (['ventilateur', 'climatiseur'], Icons.air),
  (['literie'], Icons.bed_outlined),
  (['meuble', 'decoration'], Icons.chair_outlined),
  (['nettoyage'], Icons.cleaning_services_outlined),
  (['bricolage', 'piece'], Icons.handyman_outlined),
  (['pneu', 'accessoires-auto', 'entretien'], Icons.directions_car_outlined),
  (['riz', 'condiment', 'fruit', 'viande', 'miel', 'epicerie', 'biscuit'], Icons.local_grocery_store_outlined),
  (['boisson', 'gourde'], Icons.local_drink_outlined),
  (['velo'], Icons.pedal_bike),
  (['fitness'], Icons.fitness_center),
  (['camping'], Icons.park_outlined),
  (['musique'], Icons.music_note_outlined),
  (['sport', 'football'], Icons.sports_soccer),
  (['jeux', 'jouet'], Icons.toys_outlined),
  (['cahier', 'livre'], Icons.menu_book_outlined),
  (['calculatrice'], Icons.calculate_outlined),
  (['imprimante'], Icons.print_outlined),
  (['fourniture', 'bureau'], Icons.edit_outlined),
];

/// Prix affiché (lot 7.1) : prix actuel, ancien prix barré et réduction pendant une promotion.
class ShopPriceText extends StatelessWidget {
  const ShopPriceText({
    super.key,
    required this.price,
    this.fromPrefix = false,
    this.large = false,
    this.compact = false,
    this.discount,
  });

  final ShopPrice? price;

  /// Remise affichée (réglage de la boutique) ; null : aucune.
  final String? discount;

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
      discount: discount,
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

/// Deux boutons côte à côte sur la fiche : vert plein, ou contour vert.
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
      shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(MmRadius.md))),
      textStyle: const WidgetStatePropertyAll(
        TextStyle(fontFamily: MmFonts.heading, fontWeight: FontWeight.w600, fontSize: 15),
      ),
      foregroundColor: WidgetStatePropertyAll(
        enabled ? (outlined ? MmColors.ink : MmColors.onPrimary) : (outlined ? MmColors.disabled : MmColors.inkMuted),
      ),
      backgroundColor: WidgetStatePropertyAll(
        outlined ? MmColors.tile : (enabled || loading ? MmColors.primary : MmColors.border),
      ),
      side: outlined
          ? WidgetStatePropertyAll(BorderSide(color: enabled ? MmColors.primary : MmColors.border, width: 2))
          : null,
      overlayColor: WidgetStatePropertyAll(MmColors.ink.withValues(alpha: 0.06)),
    );
    final child = loading
        ? SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(strokeWidth: 2.4, color: outlined ? MmColors.ink : MmColors.onPrimary),
          )
        : FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1));
    return outlined
        ? OutlinedButton(style: style, onPressed: enabled ? onPressed : null, child: child)
        : FilledButton(style: style, onPressed: enabled ? onPressed : null, child: child);
  }
}

/// « Promo » et son éclair ; clignote selon le réglage de la console et celui du téléphone (maquette L1-4, B98).
class PromoLabel extends ConsumerWidget {
  const PromoLabel({super.key, this.size = 17});

  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) => MmBlink(
    enabled: shopDisplay(ref).promoBlink && mmAnimate(context, ref),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.bolt, color: MmColors.highlight, size: size + 5),
        const SizedBox(width: 4),
        Text(
          'Promo',
          maxLines: 1,
          style: TextStyle(
            fontFamily: MmFonts.heading,
            fontWeight: FontWeight.w700,
            fontSize: size,
            color: MmColors.highlight,
          ),
        ),
      ],
    ),
  );
}

/// Bandeau « Promo, Fin dans hh:mm:ss » de la fiche article (promotion datée).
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
      color: MmColors.discount,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: MmSpace.s3,
        children: [
          const PromoLabel(size: 15),
          Text(
            left.inDays >= 1 ? 'Fin dans ${left.inDays} j $clock' : 'Fin dans $clock',
            style: style?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
          ),
        ],
      ),
    );
  }
}

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/features.dart';
import '../../../notifications/presentation/notifications_page.dart';
import '../../../../design_system/components/mm_button.dart';
import '../../../../design_system/components/mm_logo.dart';
import '../../../../design_system/tokens.g.dart';
import '../../../personalization/presentation/collections_page.dart';
import '../../domain/shop_models.dart';
import 'product_page.dart';
import 'shop_providers.dart';
import 'shop_widgets.dart';
import '../../../../design_system/components/mm_v2.dart';
import 'home_v2_widgets.dart';
import '../../../shops/presentation/sell_card.dart';
import '../../../loyalty/presentation/home_points_banner.dart';

/// Accueil client, design A « Marché » retenu (D21) : en-tête blanc (logo, favoris, notifications), recherche,
/// raccourcis ronds (promotions, nouveautés, catégories), bannière « Ventes flash » avec compte à rebours,
/// sections Ventes flash, Nouveautés, Meilleures ventes sur cartes blanches, puis « Recommandé pour vous ».
class HomeTab extends ConsumerWidget {
  const HomeTab({super.key, required this.onOpenShop, required this.onCreate, this.onOpenShopFilter, this.onSearch});

  /// Ouvre la Boutique, filtrée sur une catégorie (null = toutes).
  final ValueChanged<String?> onOpenShop;

  /// Personnalisation (si active, D20).
  final VoidCallback onCreate;

  /// Ouvre la Boutique avec un filtre ou un tri (promotions, nouveautés).
  final ValueChanged<ShopFilter>? onOpenShopFilter;

  /// Ouvre la Boutique, curseur dans la recherche (sinon : Boutique sans filtre).
  final VoidCallback? onSearch;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalog = ref.watch(shopCatalogProvider);
    final personalization = personalizationEnabled(ref);
    final bestIds = ref.watch(bestSellersProvider).value ?? const <String>[];
    void openFilter(ShopFilter f) => onOpenShopFilter == null ? onOpenShop(null) : onOpenShopFilter!(f);

    return ColoredBox(
      color: MmColors.surfaceMuted,
      child: RefreshIndicator(
        color: MmColors.primary,
        onRefresh: () => ref.read(shopCatalogProvider.notifier).refresh(),
        child: ListView(
          padding: const EdgeInsets.only(bottom: MmSpace.s6),
          children: [
            _Header(
              onSearch: onSearch ?? () => openFilter(const ShopFilter()),
              shortcuts: [
                (
                  icon: Icons.local_offer_outlined,
                  label: 'Promos',
                  onTap: () => openFilter(const ShopFilter(promoOnly: true)),
                ),
                (
                  icon: Icons.auto_awesome_outlined,
                  label: 'Nouveautés',
                  onTap: () => openFilter(const ShopFilter(sort: ShopSort.newest)),
                ),
                (icon: Icons.grid_view_rounded, label: 'Tout voir', onTap: () => onOpenShop(null)),
                if (personalization) (icon: Icons.brush_outlined, label: 'Créer', onTap: onCreate),
              ],
            ),
            const HomePointsBanner(),
            ...switch (catalog) {
              AsyncData(:final value) => [
                if (value.fromCache)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                    child: OfflineBanner(catalog: value),
                  ),
                if (personalization) const HomeCollectionsSection(),
                ..._sections(context, ref, value, personalization, bestIds, openFilter),
              ],
              AsyncError(:final error) => [
                MmErrorState(
                  message: mmErrorMessage(error, 'Catalogue indisponible.'),
                  offline: mmIsOffline(error),
                  onRetry: () => ref.invalidate(shopCatalogProvider),
                ),
              ],
              _ => [const SizedBox(height: MmSpace.s4), const ProductGridSkeleton(count: 6)],
            },
          ],
        ),
      ),
    );
  }

  List<Widget> _sections(
    BuildContext context,
    WidgetRef ref,
    ShopCatalog catalog,
    bool personalization,
    List<String> bestIds,
    ValueChanged<ShopFilter> openFilter,
  ) {
    final now = DateTime.now();
    final text = Theme.of(context).textTheme;
    final all = const ShopFilter().apply(catalog, now: now, forSaleOnly: !personalization);
    void openBanner(HomeBanner b) {
      switch (b.linkKind) {
        case 'category':
          onOpenShop(b.linkValue);
        case 'product' when b.linkValue != null:
          context.push(ProductPage.routeFor(b.linkValue!));
        case 'promo':
          openFilter(const ShopFilter(promoOnly: true));
        case 'newest':
          openFilter(const ShopFilter(sort: ShopSort.newest));
      }
    }

    if (all.isEmpty) {
      return [
        HomeBannerCarousel(onOpen: openBanner),
        const GuaranteesStrip(),
        if (catalog.categories.isNotEmpty)
          _WhiteSection(
            title: 'Catégories',
            child: IllustratedCategories(catalog: catalog, onOpen: onOpenShop),
          ),
        const SellCard(),
        const MmEmptyState(
          icon: Icons.storefront_outlined,
          title: 'Les premiers articles arrivent',
          message: 'Vous vendez ? Ouvrez votre boutique et soyez parmi les premiers.',
        ),
      ];
    }
    final promos = all.where((p) => p.onPromo(now)).take(10).toList();
    final newest = const ShopFilter(sort: ShopSort.newest).apply(catalog, now: now, forSaleOnly: !personalization);
    final byId = {for (final p in all) p.id: p};
    final best = [for (final id in bestIds) ?byId[id]].take(10).toList();
    void open(ShopProduct p) => context.push(ProductPage.routeFor(p.id));
    final viewed = recentlyViewedProducts(ref, catalog).where((p) => all.any((a) => a.id == p.id)).toList();
    return [
      HomeBannerCarousel(onOpen: openBanner),
      const GuaranteesStrip(),
      if (catalog.usedCategories.isNotEmpty)
        _WhiteSection(
          title: 'Catégories',
          onSeeAll: () => onOpenShop(null),
          child: IllustratedCategories(catalog: catalog, onOpen: onOpenShop),
        ),
      if (promos.isNotEmpty) ...[
        FlashBanner(
          promos: promos,
          now: now,
          discountAsAmount: shopDisplay(ref).discountAsAmount,
          onTap: () => openFilter(const ShopFilter(promoOnly: true)),
        ),
        _WhiteSection(
          title: 'Ventes flash',
          onSeeAll: () => openFilter(const ShopFilter(promoOnly: true)),
          child: _Strip(key: const ValueKey('strip-promos'), products: promos, onOpen: open, compact: true),
        ),
      ],
      _WhiteSection(
        title: 'Nouveautés',
        onSeeAll: () => openFilter(const ShopFilter(sort: ShopSort.newest)),
        child: _Strip(key: const ValueKey('strip-newest'), products: newest.take(10).toList(), onOpen: open),
      ),
      if (best.isNotEmpty)
        _WhiteSection(
          title: 'Meilleures ventes',
          child: _Strip(key: const ValueKey('strip-best'), products: best, onOpen: open),
        ),
      if (viewed.isNotEmpty)
        _WhiteSection(
          title: 'Vus récemment',
          child: _Strip(key: const ValueKey('strip-viewed'), products: viewed, onOpen: open),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(14, MmSpace.s4, 14, MmSpace.s2),
        child: Text('Recommandé pour vous', style: text.titleMedium),
      ),
      GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        gridDelegate: ProductGridDelegate(scaler: MediaQuery.textScalerOf(context)),
        itemCount: all.take(20).length,
        itemBuilder: (_, i) => ProductCard(product: all[i], onTap: () => open(all[i])),
      ),
      if (all.length > 20)
        Padding(
          padding: const EdgeInsets.fromLTRB(12, MmSpace.s3, 12, 0),
          child: MmButton(
            label: 'Voir tous les produits',
            variant: MmButtonVariant.secondary,
            onPressed: () => openFilter(const ShopFilter()),
          ),
        ),
    ];
  }
}

typedef _Shortcut = ({IconData icon, String label, VoidCallback onTap});

/// En-tête blanc : logo, favoris, notifications, recherche (bordure orange), raccourcis ronds.
class _Header extends StatelessWidget {
  const _Header({required this.onSearch, required this.shortcuts});

  final VoidCallback onSearch;
  final List<_Shortcut> shortcuts;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return ColoredBox(
      color: MmColors.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, MmSpace.s2, 4, 0),
            child: Row(
              children: [
                const MmLogo(height: 44),
                const Spacer(),
                IconButton(
                  tooltip: 'Mes favoris',
                  icon: const Icon(Icons.favorite_border, color: MmColors.ink),
                  onPressed: () => context.push(FavoritesPage.route),
                ),
                const NotificationBell(),
              ],
            ),
          ),
          const DeliveryAddressChip(),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, MmSpace.s2, 12, MmSpace.s3),
            child: Semantics(
              button: true,
              label: 'Rechercher un article',
              excludeSemantics: true,
              child: InkWell(
                key: const ValueKey('home-search'),
                onTap: onSearch,
                borderRadius: BorderRadius.circular(999),
                child: Container(
                  height: 46,
                  padding: const EdgeInsets.only(left: 14, right: 4),
                  decoration: BoxDecoration(
                    border: Border.all(color: MmColors.primary, width: 2),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.search, color: MmColors.inkMuted, size: 20),
                      const SizedBox(width: MmSpace.s2),
                      Expanded(
                        child: Text(
                          'Article ou marque',
                          style: text.bodyMedium?.copyWith(color: MmColors.inkMuted),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Container(
                        height: 36,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: MmColors.primary, borderRadius: BorderRadius.circular(999)),
                        child: Text(
                          'Rechercher',
                          style: text.labelLarge?.copyWith(color: MmColors.onPrimary, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            height: 96,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              itemCount: shortcuts.length,
              separatorBuilder: (_, _) => const SizedBox(width: 4),
              itemBuilder: (_, i) {
                final s = shortcuts[i];
                return InkWell(
                  borderRadius: BorderRadius.circular(MmRadius.lg),
                  onTap: s.onTap,
                  child: SizedBox(
                    width: 76,
                    child: Column(
                      children: [
                        const SizedBox(height: 4),
                        Container(
                          width: 52,
                          height: 52,
                          decoration: const BoxDecoration(color: MmColors.iconTint, shape: BoxShape.circle),
                          child: Icon(s.icon, color: MmColors.ink),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          s.label,
                          style: text.bodySmall?.copyWith(color: MmColors.ink, fontWeight: FontWeight.w500),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Bannière verte « Ventes flash » : plus forte réduction en cours et, si une promotion a une date de fin,
/// compte à rebours jusqu'à la plus proche (texte blanc sur vert).
class FlashBanner extends StatefulWidget {
  const FlashBanner({
    super.key,
    required this.promos,
    required this.now,
    required this.onTap,
    this.discountAsAmount = true,
  });

  final List<ShopProduct> promos;

  /// Remise annoncée en montant (« −1 000 F ») ou en pourcentage (réglage de la boutique).
  final bool discountAsAmount;
  final DateTime now;
  final VoidCallback onTap;

  @override
  State<FlashBanner> createState() => _FlashBannerState();
}

class _FlashBannerState extends State<FlashBanner> {
  Timer? _timer;
  late DateTime _now = widget.now;

  DateTime? get _endsAt {
    DateTime? first;
    for (final p in widget.promos) {
      final e = p.promoEndsAt;
      if (e != null && e.isAfter(_now) && (first == null || e.isBefore(first))) first = e;
    }
    return first;
  }

  @override
  void initState() {
    super.initState();
    if (_endsAt != null) {
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() => _now = DateTime.now());
        if (_endsAt == null) _timer?.cancel();
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    // Plus forte remise de la sélection, en montant ou en pourcentage selon le réglage de la boutique.
    final asAmount = widget.discountAsAmount;
    var maxOff = 0;
    for (final p in widget.promos) {
      for (final price in [p.fromPrice(_now), for (final v in p.variants) p.priceOf(v, _now)]) {
        if (price == null || !price.onPromo) continue;
        final off = asAmount ? price.regular - price.current : price.discountPercent;
        if (off > maxOff) maxOff = off;
      }
    }
    final ends = _endsAt;
    final left = ends?.difference(_now);
    String two(int v) => v.toString().padLeft(2, '0');
    Widget chip(String v) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(color: MmColors.ink, borderRadius: BorderRadius.circular(6)),
      child: Text(
        v,
        style: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w700,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      child: Material(
        color: MmColors.primary,
        borderRadius: BorderRadius.circular(MmRadius.tile),
        child: InkWell(
          key: const ValueKey('flash-banner'),
          borderRadius: BorderRadius.circular(MmRadius.tile),
          onTap: widget.onTap,
          child: Padding(
            padding: const EdgeInsets.all(MmSpace.s4),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'VENTES FLASH',
                        style: text.labelMedium?.copyWith(
                          color: MmColors.highlight,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        maxOff > 0
                            ? 'Jusqu’à −${asAmount ? '${mmAmount(maxOff)} F' : '$maxOff %'} sur une sélection'
                            : 'Promotions en cours',
                        style: text.headlineSmall?.copyWith(
                          color: MmColors.onPrimary,
                          fontWeight: FontWeight.w700,
                          height: 1.2,
                        ),
                      ),
                      if (left != null && !left.isNegative) ...[
                        const SizedBox(height: MmSpace.s2),
                        Wrap(
                          spacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              left.inDays >= 1 ? 'Fin dans ${left.inDays} j' : 'Fin dans',
                              style: text.bodySmall?.copyWith(color: MmColors.onPrimary, fontWeight: FontWeight.w600),
                            ),
                            chip(two(left.inHours % 24)),
                            const Text(
                              ':',
                              style: TextStyle(fontWeight: FontWeight.w700, color: MmColors.onPrimary),
                            ),
                            chip(two(left.inMinutes % 60)),
                            const Text(
                              ':',
                              style: TextStyle(fontWeight: FontWeight.w700, color: MmColors.onPrimary),
                            ),
                            chip(two(left.inSeconds % 60)),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const Icon(Icons.local_fire_department_outlined, size: 56, color: MmColors.highlight),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Section sur carte blanche (règle UI-01), titre et « Tout voir ».
class _WhiteSection extends StatelessWidget {
  const _WhiteSection({required this.title, required this.child, this.onSeeAll});

  final String title;
  final Widget child;
  final VoidCallback? onSeeAll;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      padding: const EdgeInsets.fromLTRB(14, 4, 0, 14),
      decoration: BoxDecoration(color: MmColors.tile, borderRadius: BorderRadius.circular(MmRadius.tile)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
              if (onSeeAll != null)
                TextButton(
                  key: ValueKey('see-all-$title'),
                  onPressed: onSeeAll,
                  style: TextButton.styleFrom(foregroundColor: MmColors.ink),
                  child: const Text('Tout voir ›'),
                ),
              if (onSeeAll == null) const SizedBox(height: 48),
            ],
          ),
          child,
        ],
      ),
    );
  }
}

/// Rangée horizontale : petites cartes « ventes flash » (photo, réduction, prix) ou cartes d'article.
class _Strip extends StatelessWidget {
  const _Strip({super.key, required this.products, required this.onOpen, this.compact = false});

  final List<ShopProduct> products;
  final ValueChanged<ShopProduct> onOpen;
  final bool compact;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: compact
        ? flashCardExtent(MediaQuery.textScalerOf(context), 112)
        : productCardExtent(MediaQuery.textScalerOf(context), 150),
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.only(right: 14),
      itemCount: products.length,
      separatorBuilder: (_, _) => const SizedBox(width: 10),
      itemBuilder: (_, i) => SizedBox(
        width: compact ? 112 : 150,
        child: compact
            ? FlashProductCard(product: products[i], onTap: () => onOpen(products[i]))
            : ProductCard(product: products[i], onTap: () => onOpen(products[i]), flat: true),
      ),
    ),
  );
}

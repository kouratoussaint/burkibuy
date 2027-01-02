import '../../../admin/presentation/peek.dart';

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/rules/app_rules.dart';
import '../../../../core/format/date_time.dart';
import '../../../../design_system/components/mm_button.dart';
import '../../../../design_system/components/mm_logo.dart';
import '../../../../design_system/components/mm_v2.dart';
import '../../../../design_system/tokens.g.dart';
import '../../../cart/presentation/cart_page.dart' show CartButton;
import '../../../home/presentation/home_bubbles.dart';
import '../../../home/presentation/home_shell_page.dart' show homeShopsTab, homeTabRequestProvider;
import '../../../home/presentation/notice_strip.dart';
import '../../../notifications/presentation/blocked_notice.dart';
import '../../../loyalty/data/loyalty_repository.dart' show myLoyaltyProvider;
import '../../../loyalty/presentation/home_points_banner.dart';
import '../../../loyalty/presentation/my_points_page.dart';
import '../../../notifications/presentation/notifications_page.dart';
import '../../../orders/presentation/order_detail_page.dart' show OrderDetailPage;
import '../../../shops/presentation/my_shop_page.dart';
import '../../../shops/presentation/public_shop_page.dart';
import '../../../shops/presentation/sell_card.dart';
import '../../../shops/presentation/shop_form_page.dart';
import '../../../shops/presentation/shop_widgets.dart' show ShopLogo;
import '../../../shops/shops.dart' show marketplaceInfoProvider, myShopProvider;
import '../../domain/shop_models.dart';
import 'home_v2_widgets.dart';
import 'market_pages.dart';
import 'product_page.dart';
import 'shop_providers.dart';
import 'shop_widgets.dart';
import '../../../offers/offers.dart';
import '../../../taste/taste.dart';
import '../../../offers/offers_pages.dart' show HomeOffers;

/// Accueil de l'application (maquette APP-Accueil validée le 25/12/2026, différent de celui du site) : bandeau vert
/// avec la ville et la recherche, commande en cours, huit raccourcis, bannières, promo, catégories, déjà
/// achetés, boutiques proches, marques, puis « Pour vous ». Les sections et leur ordre se règlent dans la console.
/// Ni cœur ni panier sur les articles (B59).
class HomeTab extends ConsumerWidget {
  const HomeTab({
    super.key,
    required this.onOpenShop,
    this.onOpenShopFilter,
    this.onSearch,
    this.onOpenCategories,
    this.onOpenOrders,
  });

  /// Ouvre la Boutique, filtrée sur une catégorie (null = toutes).
  final ValueChanged<String?> onOpenShop;

  /// Ouvre la Boutique avec un filtre ou un tri.
  final ValueChanged<ShopFilter>? onOpenShopFilter;

  /// Ouvre la recherche (sinon : Boutique sans filtre).
  final VoidCallback? onSearch;

  /// Onglets Catégories et Commandes.
  final VoidCallback? onOpenCategories;
  final VoidCallback? onOpenOrders;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalog = ref.watch(shopCatalogProvider);
    final sections = shopDisplay(ref).homeSections;
    final order = sections.contains('order') ? ref.watch(homeInfoProvider).value?.order : null;
    void openFilter(ShopFilter f) => onOpenShopFilter == null ? onOpenShop(null) : onOpenShopFilter!(f);
    final open = _Openers(
      shop: onOpenShop,
      filter: openFilter,
      categories: onOpenCategories ?? () => onOpenShop(null),
      orders: onOpenOrders ?? () {},
    );
    return ColoredBox(
      color: MmColors.surfaceMuted,
      child: Stack(
        children: [
          RefreshIndicator(
            color: MmColors.primary,
            onRefresh: () {
              ref
                ..invalidate(homeInfoProvider)
                ..invalidate(seasonNowProvider)
                ..invalidate(myOffersProvider)
                ..invalidate(appRulesProvider)
                ..invalidate(shopsListProvider);
              unawaited(ref.read(feedProvider.notifier).refresh());
              return ref.read(shopCatalogProvider.notifier).refresh();
            },
            child: ListView(
              padding: const EdgeInsets.only(bottom: MmSpace.s6),
              children: [
                _Header(onSearch: onSearch ?? () => openFilter(const ShopFilter()), order: order),
                NoticeStrip(
                  gap: order == null ? 0 : 12,
                  onOpen: (link) => switch (link) {
                    'promo' => openFilter(const ShopFilter(promoOnly: true)),
                    'newest' => openFilter(const ShopFilter(sort: ShopSort.newest)),
                    'shops' => ref.read(homeTabRequestProvider.notifier).open(homeShopsTab),
                    _ => context.push('/aide'),
                  },
                ),
                const HomeOffers(),
                const BlockedNotice(closable: true, margin: EdgeInsets.fromLTRB(12, 12, 12, 0)),
                ...switch (catalog) {
                  AsyncData(:final value) => [
                    if (value.fromCache)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                        child: OfflineBanner(catalog: value),
                      ),
                    ..._sections(context, ref, value, sections, open),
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
          // Bande verte sous l'heure et les icônes du téléphone, blanches : elles restent lisibles quand l'accueil défile.
          Positioned(
            key: const ValueKey('home-status-band'),
            top: 0,
            left: 0,
            right: 0,
            height: MediaQuery.paddingOf(context).top,
            child: const IgnorePointer(child: ColoredBox(color: MmColors.primary)),
          ),
        ],
      ),
    );
  }

  List<Widget> _sections(
    BuildContext context,
    WidgetRef ref,
    ShopCatalog catalog,
    List<String> sections,
    _Openers open,
  ) {
    final now = DateTime.now();
    final all = const ShopFilter().apply(catalog, now: now, forSaleOnly: true);
    final byId = {for (final p in all) p.id: p};
    // « Pour vous » : selon les goûts de la personne.
    final forYou = orderByFeed(all, ref.watch(feedProvider));
    void openProduct(ShopProduct p) => context.push(ProductPage.routeFor(p.id));
    void openBanner(HomeBanner b) {
      switch (b.linkKind) {
        case 'category':
          open.shop(b.linkValue);
        case 'product' when b.linkValue != null:
          context.push(ProductPage.routeFor(b.linkValue!));
        case 'promo':
          open.filter(const ShopFilter(promoOnly: true));
        case 'newest':
          open.filter(const ShopFilter(sort: ShopSort.newest));
        case 'shop' when b.linkValue != null:
          context.push(PublicShopPage.routeFor(b.linkValue!));
        case 'shops':
          ref.read(homeTabRequestProvider.notifier).open(homeShopsTab);
      }
    }

    List<Widget> strip(String title, String key, List<ShopProduct> items, {VoidCallback? onSeeAll}) => [
      if (items.isNotEmpty) ...[
        _Title(title, onSeeAll: onSeeAll),
        _Strip(key: ValueKey(key), products: items, onOpen: openProduct),
      ],
    ];
    // Celles qui finissent bientôt d'abord ; sans date de fin, après.
    final promos = (all.where((p) => p.onPromo(now)).toList()..sort(byPromoEnd)).take(10).toList();

    List<Widget> section(String id) => switch (id) {
      'shortcuts' => [_Shortcuts(catalog: catalog, promos: promos.isNotEmpty, open: open)],
      'points' => const [HomePointsBanner()],
      'banners' => [HomeBannerCarousel(onOpen: openBanner)],
      'guarantees' => const [GuaranteesStrip()],
      'flash' when promos.isNotEmpty => [
        FlashStrip(
          promos: promos,
          now: now,
          onSeeAll: () => open.filter(const ShopFilter(promoOnly: true)),
          child: _Strip(key: const ValueKey('strip-promos'), products: promos, onOpen: openProduct),
        ),
      ],
      'categories' when catalog.categories.isNotEmpty => [
        _Title('Catégories', more: 'Toutes', onSeeAll: open.categories),
        IllustratedCategories(catalog: catalog, onOpen: open.shop),
      ],
      'again' => switch ([for (final id in ref.watch(homeInfoProvider).value?.again ?? const <String>[]) ?byId[id]]) {
        final items when items.isNotEmpty => [
          _Title('Acheter de nouveau', more: 'Mes achats', onSeeAll: onOpenOrders),
          _Again(products: items, onOpen: openProduct),
        ],
        _ => const [],
      },
      'shops' => const [_NearShops()],
      'brands' when catalog.brands().isNotEmpty => [
        _Title('Marques', more: 'Toutes', onSeeAll: () => context.push(BrandsPage.route)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: BrandWrap(
            brands: popularBrands(catalog.brands()),
            onOpen: (b) => open.filter(ShopFilter(brand: b.name)),
          ),
        ),
      ],
      'newest' => strip(
        'Nouveautés',
        'strip-newest',
        const ShopFilter(sort: ShopSort.newest).apply(catalog, now: now, forSaleOnly: true).take(10).toList(),
        onSeeAll: () => open.filter(const ShopFilter(sort: ShopSort.newest)),
      ),
      'best' => strip(
        'Meilleures ventes',
        'strip-best',
        [for (final id in ref.watch(bestSellersProvider).value ?? const <String>[]) ?byId[id]].take(10).toList(),
        onSeeAll: () => open.filter(const ShopFilter(sort: ShopSort.popular)),
      ),
      'viewed' => strip('Vus récemment', 'strip-viewed', [
        for (final p in recentlyViewedProducts(ref, catalog)) ?byId[p.id],
      ]),
      'reco' when all.isNotEmpty => [
        const _Title('Pour vous'),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          gridDelegate: ProductGridDelegate(scaler: MediaQuery.textScalerOf(context)),
          itemCount: forYou.take(20).length,
          itemBuilder: (_, i) => ProductCard(product: forYou[i], onTap: () => openProduct(forYou[i])),
        ),
        if (all.length > 20)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, MmSpace.s3, 12, 0),
            child: MmButton(
              label: 'Voir tous les produits',
              variant: MmButtonVariant.secondary,
              onPressed: () => open.filter(const ShopFilter()),
            ),
          ),
      ],
      _ => const [],
    };

    return [
      for (final id in sections) ...section(id),
      if (all.isEmpty) ...[
        const SizedBox(height: 12),
        const SellCard(),
        const MmEmptyState(
          icon: Icons.storefront_outlined,
          title: 'Les premiers articles arrivent',
          message: 'Vous vendez ? Ouvrez votre boutique et soyez parmi les premiers.',
        ),
      ],
    ];
  }
}

class _Openers {
  const _Openers({required this.shop, required this.filter, required this.categories, required this.orders});

  final ValueChanged<String?> shop;
  final ValueChanged<ShopFilter> filter;
  final VoidCallback categories;
  final VoidCallback orders;
}

/// Bandeau vert : logo, ville, favoris, notifications, panier, recherche ; la commande en cours le chevauche.
class _Header extends StatelessWidget {
  const _Header({required this.onSearch, this.order});

  final VoidCallback onSearch;
  final CurrentOrder? order;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned(
        left: 0,
        right: 0,
        top: 0,
        bottom: order == null ? 0 : 54,
        child: const DecoratedBox(
          decoration: BoxDecoration(
            color: MmColors.primary,
            borderRadius: BorderRadius.vertical(bottom: Radius.circular(24)),
          ),
        ),
      ),
      Padding(
        padding: EdgeInsets.fromLTRB(12, 8 + MediaQuery.paddingOf(context).top, 4, order == null ? 16 : 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: MmColors.tile, borderRadius: BorderRadius.circular(10)),
                  child: const MmLogo(height: 36),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Align(alignment: Alignment.centerLeft, child: DeliveryAddressChip()),
                ),
                IconTheme.merge(
                  data: const IconThemeData(color: MmColors.onPrimary),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: 'Mes favoris',
                        icon: const Icon(Icons.favorite_border, color: MmColors.onPrimary),
                        onPressed: () => context.push(FavoritesPage.route),
                      ),
                      const NotificationBell(color: MmColors.onPrimary),
                      const GuideTarget(spot: GuideSpot.cart, child: CartButton()),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: GuideTarget(
                spot: GuideSpot.search,
                child: MarketSearchField(key: const ValueKey('home-search'), onTap: onSearch),
              ),
            ),
            if (order case final o?)
              Padding(
                padding: const EdgeInsets.fromLTRB(0, 12, 8, 0),
                child: _CurrentOrder(order: o),
              ),
          ],
        ),
      ),
    ],
  );
}

/// « En route vers vous » : la commande la plus proche d'arriver ; un appui ouvre son suivi.
class _CurrentOrder extends StatelessWidget {
  const _CurrentOrder({required this.order});

  final CurrentOrder order;

  @override
  Widget build(BuildContext context) {
    final o = order;
    final (title, step) = switch (o.status) {
      'received' => ('Commande envoyée', 1),
      'ready' => ('Commande prête', 2),
      'ready_for_pickup' => ('Prête, à retirer', 3),
      'out_for_delivery' => ('En route vers vous', 3),
      'delivery_failed' => ('Livraison à reprogrammer', 3),
      _ => ('Commande en préparation', 2),
    };
    final eta = o.estimatedAt;
    final now = DateTime.now();
    final when = eta == null || eta.isBefore(now)
        ? null
        : DateUtils.isSameDay(eta.toLocal(), now)
        ? 'avant ${mmTime(eta)}'
        : DateUtils.isSameDay(eta.toLocal(), now.add(const Duration(days: 1)))
        ? 'demain avant ${mmTime(eta)}'
        : 'le ${mmDate(eta).substring(0, 5)}';
    return Material(
      color: MmColors.tile,
      elevation: 3,
      shadowColor: const Color(0x33111827),
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: const ValueKey('home-order'),
        onTap: () => context.push(OrderDetailPage.routeFor(o.id)),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox.square(
                      dimension: 52,
                      child: CatalogImage(path: o.thumb, decodeWidth: 200, fit: BoxFit.contain),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            fontFamily: MmFonts.heading,
                            fontWeight: FontWeight.w600,
                            fontSize: 16,
                            color: MmColors.ink,
                          ),
                        ),
                        Text(
                          [o.shop, ?when].join(', '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13, color: MmColors.ink),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right, color: MmColors.ink),
                ],
              ),
              const SizedBox(height: 10),
              Semantics(
                label: 'Étape $step sur 4',
                child: Row(
                  spacing: 6,
                  children: [
                    for (var i = 1; i <= 4; i++)
                      Expanded(
                        child: Container(
                          height: 6,
                          decoration: BoxDecoration(
                            color: i <= step ? MmColors.brandYellow : MmColors.border,
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Huit raccourcis, quatre par ligne ; ceux qui n'ont rien à montrer sont remplacés.
class _Shortcuts extends ConsumerWidget {
  const _Shortcuts({required this.catalog, required this.promos, required this.open});

  final ShopCatalog catalog;
  final bool promos;
  final _Openers open;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final display = shopDisplay(ref);
    final city = ref.watch(deliveryCityProvider);
    final lead = ref.watch(deliveryLeadProvider).value;
    final fast = lead == null || city == null ? null : leadHoursFor(lead, city, city);
    final mine = ref.watch(myShopProvider).value;
    final canSell = mine != null || (ref.watch(marketplaceInfoProvider).value?.openEnabled ?? false);
    final points = ref.watch(myLoyaltyProvider).value?.enabled ?? false;
    const green = (MmColors.iconTint, MmColors.primary);
    final items = <(String, IconData, (Color, Color), VoidCallback)>[
      if (promos)
        (
          'Promo',
          Icons.bolt_outlined,
          (const Color(0xFFFDE2E2), MmColors.brandRed),
          () => open.filter(const ShopFilter(promoOnly: true)),
        ),
      if (fast != null && fast < lead!.fallback)
        ('Livré en $fast\u00A0h', Icons.local_shipping_outlined, green, () => open.filter(ShopFilter(city: city))),
      (
        'Boutiques',
        Icons.storefront_outlined,
        green,
        () => ref.read(homeTabRequestProvider.notifier).open(homeShopsTab),
      ),
      if (catalog.brands().isNotEmpty) ('Marques', Icons.sell_outlined, green, () => context.push(BrandsPage.route)),
      ('Meilleures ventes', Icons.trending_up, green, () => open.filter(const ShopFilter(sort: ShopSort.popular))),
      (
        'Moins de ${mmAmount(display.budgetPrice)} F',
        Icons.account_balance_wallet_outlined,
        green,
        () => open.filter(ShopFilter(maxPrice: display.budgetPrice)),
      ),
      if (points)
        (
          'Mes points',
          Icons.star_border,
          (const Color(0xFFFEF3C7), const Color(0xFF92400E)),
          () => context.push(MyPointsPage.route),
        ),
    ];
    final spare = <(String, IconData, (Color, Color), VoidCallback)>[
      ('Nouveautés', Icons.auto_awesome_outlined, green, () => open.filter(const ShopFilter(sort: ShopSort.newest))),
      ('Tout voir', Icons.grid_view_rounded, green, () => open.shop(null)),
      ('Favoris', Icons.favorite_border, green, () => context.push(FavoritesPage.route)),
      ('Commandes', Icons.inventory_2_outlined, green, open.orders),
    ];
    final wanted = canSell ? 7 : 8;
    items.addAll(spare.take((wanted - items.length).clamp(0, spare.length)));
    if (canSell) {
      items.add((
        mine == null ? 'Vendre' : 'Ma boutique',
        mine == null ? Icons.add : Icons.storefront,
        (MmColors.brandYellow, MmColors.ink),
        () => context.push(mine == null ? ShopFormPage.route : MyShopPage.route),
      ));
    }
    // Libellés courts sous les icônes : peu agrandis, jamais coupés au milieu d'un mot.
    final label = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1).scale(12) * 1.25 * 2;
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1,
      child: Container(
        key: const ValueKey('home-shortcuts'),
        margin: const EdgeInsets.fromLTRB(12, 14, 12, 0),
        padding: const EdgeInsets.fromLTRB(4, 12, 4, 6),
        decoration: BoxDecoration(color: MmColors.tile, borderRadius: BorderRadius.circular(16)),
        child: Column(
          children: [
            for (var i = 0; i < items.length; i += 4)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var k = i; k < i + 4; k++)
                    Expanded(
                      child: k >= items.length
                          ? const SizedBox.shrink()
                          : InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: items[k].$4,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 4),
                                child: Column(
                                  children: [
                                    Container(
                                      width: 54,
                                      height: 54,
                                      decoration: BoxDecoration(
                                        color: items[k].$3.$1,
                                        borderRadius: BorderRadius.circular(16),
                                      ),
                                      child: Icon(items[k].$2, color: items[k].$3.$2, size: 27),
                                    ),
                                    const SizedBox(height: 6),
                                    SizedBox(
                                      height: label,
                                      child: Text(
                                        items[k].$1,
                                        textAlign: TextAlign.center,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 12,
                                          height: 1.25,
                                          letterSpacing: 0,
                                          fontWeight: FontWeight.w600,
                                          color: MmColors.ink,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// Bande rouge des promotions, avec le compte à rebours de la promotion qui finit la première.
class FlashStrip extends StatefulWidget {
  const FlashStrip({super.key, required this.promos, required this.now, required this.onSeeAll, required this.child});

  final List<ShopProduct> promos;
  final DateTime now;
  final VoidCallback onSeeAll;
  final Widget child;

  @override
  State<FlashStrip> createState() => _FlashStripState();
}

class _FlashStripState extends State<FlashStrip> {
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
    final left = _endsAt?.difference(_now);
    String two(int v) => v.toString().padLeft(2, '0');
    Widget chip(String v) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      decoration: BoxDecoration(color: MmColors.ink, borderRadius: BorderRadius.circular(5)),
      child: Text(
        v,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      ),
    );
    const white = TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600);
    return Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.fromLTRB(0, 4, 0, 14),
      color: MmColors.brandRed,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 12),
            child: Row(
              children: [
                Flexible(
                  flex: mmBigText(context) ? 2 : 1,
                  child: const FittedBox(fit: BoxFit.scaleDown, child: PromoLabel()),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: left == null || left.isNegative
                      ? const SizedBox.shrink()
                      : Wrap(
                          spacing: 3,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: left.inDays >= 1
                              ? [
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      'Fin dans ${left.inDays}\u00A0j',
                                      textScaler: TextScaler.noScaling,
                                      maxLines: 1,
                                      style: white,
                                    ),
                                  ),
                                ]
                              : [
                                  chip(two(left.inHours % 24)),
                                  chip(two(left.inMinutes % 60)),
                                  chip(two(left.inSeconds % 60)),
                                ],
                        ),
                ),
                TextButton(
                  key: const ValueKey('see-all-promo'),
                  onPressed: widget.onSeeAll,
                  style: TextButton.styleFrom(foregroundColor: Colors.white),
                  child: Text(
                    'Tout voir',
                    textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
          widget.child,
        ],
      ),
    );
  }
}

/// Titre d'une section, avec son lien à droite.
class _Title extends StatelessWidget {
  const _Title(this.title, {this.onSeeAll, this.more = 'Tout voir'});

  final String title;
  final String more;
  final VoidCallback? onSeeAll;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 8, 0, 0),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                fontFamily: MmFonts.heading,
                fontWeight: FontWeight.w600,
                fontSize: 17,
                color: MmColors.ink,
              ),
            ),
          ),
          if (onSeeAll != null)
            TextButton(
              key: ValueKey('see-all-$title'),
              onPressed: onSeeAll,
              style: TextButton.styleFrom(foregroundColor: MmColors.primary),
              child: Text(more, style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
        ],
      ),
    ),
  );
}

/// Rangée horizontale de cartes d'article.
class _Strip extends StatelessWidget {
  const _Strip({super.key, required this.products, required this.onOpen});

  final List<ShopProduct> products;
  final ValueChanged<ShopProduct> onOpen;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: productCardExtent(MediaQuery.textScalerOf(context), 156),
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      itemCount: products.length,
      separatorBuilder: (_, _) => const SizedBox(width: 8),
      itemBuilder: (_, i) => SizedBox(
        width: 156,
        child: ProductCard(product: products[i], onTap: () => onOpen(products[i])),
      ),
    ),
  );
}

/// « Acheter de nouveau » : articles des commandes livrées.
class _Again extends StatelessWidget {
  const _Again({required this.products, required this.onOpen});

  final List<ShopProduct> products;
  final ValueChanged<ShopProduct> onOpen;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 76 + (MediaQuery.textScalerOf(context).scale(13) - 13) * 3,
    child: ListView.separated(
      key: const ValueKey('strip-again'),
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      itemCount: products.length,
      separatorBuilder: (_, _) => const SizedBox(width: 8),
      itemBuilder: (_, i) {
        final p = products[i];
        final price = p.fromPrice(DateTime.now());
        return SizedBox(
          width: 224,
          child: Material(
            color: MmColors.tile,
            borderRadius: BorderRadius.circular(12),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => onOpen(p),
              onLongPress: () => showPeek(context, PeekType.product, p.id),
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: SizedBox.square(
                        dimension: 60,
                        child: CatalogImage(path: p.thumbPath, decodeWidth: 200, fit: BoxFit.contain),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            p.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13, height: 1.25, color: MmColors.ink),
                          ),
                          if (price != null)
                            Text(
                              '${mmAmount(price.current)} F',
                              style: const TextStyle(fontWeight: FontWeight.w700, color: MmColors.ink),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}

/// « Boutiques près de vous » : celles de la ville du client d'abord ; rien hors connexion.
class _NearShops extends ConsumerWidget {
  const _NearShops();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(shopsListProvider).value ?? const <ShopCardInfo>[];
    if (list.isEmpty) return const SizedBox.shrink();
    final city = ref.watch(deliveryCityProvider);
    final shops = [...list.where((s) => sameCity(s.city, city)), ...list.where((s) => !sameCity(s.city, city))];
    final scale = MediaQuery.textScalerOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Title(
          city == null ? 'Boutiques' : 'Boutiques près de vous',
          more: 'Toutes',
          onSeeAll: () => ref.read(homeTabRequestProvider.notifier).open(homeShopsTab),
        ),
        SizedBox(
          height: 132 + (scale.scale(14) - 14) * 3,
          child: ListView.separated(
            key: const ValueKey('strip-shops'),
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            itemCount: shops.take(10).length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (_, i) {
              final s = shops[i];
              return SizedBox(
                width: 214,
                child: Material(
                  color: MmColors.tile,
                  borderRadius: BorderRadius.circular(16),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => context.push(PublicShopPage.routeFor(s.id)),
                    onLongPress: () => showPeek(context, PeekType.shop, s.id),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              ShopLogo(name: s.name, path: s.logoPath, size: 42),
                              const SizedBox(width: 10),
                              Expanded(
                                child: ShopNameLine(shop: s, detail: s.city),
                              ),
                            ],
                          ),
                          const Spacer(),
                          ShopThumbs(paths: s.thumbs, height: 54),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

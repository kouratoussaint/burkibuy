import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/components/mm_v2.dart';
import '../../../design_system/tokens.g.dart';
import '../../catalog/data/catalog_repository.dart' show CatalogFailure;
import '../../catalog/domain/shop_models.dart';
import '../../catalog/presentation/shop/product_page.dart';
import '../../catalog/presentation/shop/shop_providers.dart';
import '../../catalog/presentation/shop/shop_widgets.dart' show ProductGrid;
import '../shops.dart';
import 'report_page.dart';
import 'shop_widgets.dart';
import '../../reviews/presentation/review_widgets.dart';

/// Boutique vue par le client (maquette V1-M-BoutiquePublique).
class PublicShopPage extends ConsumerStatefulWidget {
  const PublicShopPage({super.key, required this.shopId});

  static const route = '/boutique/:id';
  static String routeFor(String id) => '/boutique/$id';

  final String shopId;

  @override
  ConsumerState<PublicShopPage> createState() => _PublicShopPageState();
}

class _PublicShopPageState extends ConsumerState<PublicShopPage> {
  bool _searching = false;
  String _query = '';
  String? _category;

  @override
  Widget build(BuildContext context) {
    final seller = ref.watch(shopSellerProvider(widget.shopId));
    final catalog = ref.watch(shopCatalogProvider).value;
    // Hors connexion : la boutique connue par ses articles déjà chargés.
    final known = catalog?.products.where((p) => p.seller?.id == widget.shopId).firstOrNull?.seller;
    final shop = seller.hasValue ? seller.value : known;
    return Scaffold(
      backgroundColor: MmColors.surfaceMuted,
      appBar: AppBar(
        title: _searching
            ? TextField(
                key: const ValueKey('shop-search'),
                autofocus: true,
                decoration: const InputDecoration(hintText: 'Rechercher dans la boutique', isDense: true),
                onChanged: (v) => setState(() => _query = v),
              )
            : const Text('Boutique'),
        actions: [
          if (shop != null)
            IconButton(
              tooltip: _searching ? 'Fermer la recherche' : 'Rechercher dans la boutique',
              icon: Icon(_searching ? Icons.close : Icons.search),
              onPressed: () => setState(() {
                _searching = !_searching;
                _query = '';
              }),
            ),
        ],
      ),
      body: shop != null
          ? _content(context, shop, catalog)
          : seller.isLoading
          ? const MmListSkeleton(rows: 4)
          : seller.hasError
          ? MmErrorState(
              message: seller.error is CatalogFailure
                  ? (seller.error! as CatalogFailure).message
                  : 'Chargement impossible.',
              onRetry: () => ref.invalidate(shopSellerProvider(widget.shopId)),
            )
          : const MmEmptyState(
              icon: Icons.storefront_outlined,
              title: 'Boutique indisponible',
              message: 'Elle est fermée ou suspendue pour le moment.',
            ),
    );
  }

  Widget _content(BuildContext context, ShopSeller shop, ShopCatalog? catalog) {
    final returns = shopDisplay(ref);
    final info = ref.watch(marketplaceInfoProvider).value;
    final mine = ref.watch(myShopProvider).value?.id == shop.id;
    final card = ref.watch(shopsListProvider).value?.where((s) => s.id == shop.id).firstOrNull;
    final all = [
      for (final p in catalog?.products ?? const <ShopProduct>[])
        if (p.seller?.id == shop.id && p.hasPrice) p,
    ];
    final categories = [
      for (final c in catalog?.categories ?? const <ShopCategory>[])
        if (all.where((p) => p.categoryId == c.id).length case final n when n > 0) (c, n),
    ];
    final q = _query.trim().toLowerCase();
    final shown = [
      for (final p in all)
        if ((_category == null || p.categoryId == _category) && (q.isEmpty || p.name.toLowerCase().contains(q))) p,
    ];
    Widget chip(String? id, String label) => ChoiceChip(
      key: ValueKey('shop-cat-${id ?? 'all'}'),
      label: Text(label),
      selected: _category == id,
      onSelected: (_) => setState(() => _category = id),
    );
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.all(12),
          sliver: SliverList.list(
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: MmColors.tile, borderRadius: BorderRadius.circular(MmRadius.tile)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 10,
                  children: [
                    Row(
                      children: [
                        ShopLogo(name: shop.name, path: shop.logoPath, size: 64),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                shop.name,
                                style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                              ),
                              Wrap(
                                spacing: 8,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  if (shop.verified)
                                    const VerifiedMark()
                                  else
                                    Text(shop.city, style: const TextStyle(color: MmColors.inkMuted)),
                                  if (card != null)
                                    RatingBadge(
                                      key: const ValueKey('shop-rating'),
                                      summary: card.rating == null
                                          ? noRating
                                          : (average: card.rating!, count: card.reviews),
                                      large: true,
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (shop.description case final d? when d.isNotEmpty)
                      Text(d, style: const TextStyle(color: MmColors.inkMuted, height: 1.4)),
                    const _Fact(Icons.local_shipping_outlined, 'Livraison dans les villes desservies par BurkiBuy'),
                    if (shop.pickup) _Fact(Icons.location_on_outlined, 'Retrait possible à ${shop.place}'),
                    if (returns.returnsEnabled)
                      _Fact(
                        Icons.assignment_return_outlined,
                        'Retours acceptés pendant ${shop.returnDays ?? returns.returnDays} jours',
                      ),
                  ],
                ),
              ),
              if (categories.length > 1) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    chip(null, 'Tout ${all.length}'),
                    for (final (c, n) in categories) chip(c.id, '${c.name} $n'),
                  ],
                ),
              ],
              if (catalog != null && shown.isEmpty)
                MmEmptyState(
                  icon: Icons.shopping_bag_outlined,
                  title: all.isEmpty ? 'Pas encore d’article en vente' : 'Aucun article trouvé',
                ),
            ],
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          sliver: ProductGrid(products: shown, onOpen: (p) => context.push(ProductPage.routeFor(p.id))),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(12, 14, 12, 24),
          sliver: SliverToBoxAdapter(
            child: Material(
              color: MmColors.tile,
              borderRadius: BorderRadius.circular(MmRadius.tile),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  ListTile(
                    key: const ValueKey('ask-burkibuy'),
                    leading: const Icon(Icons.chat_outlined, color: MmColors.ink),
                    title: const Text('Une question ? Écrire à BurkiBuy'),
                    trailing: const Icon(Icons.chevron_right, color: MmColors.inkMuted),
                    onTap: () => writeToBurkiBuy(
                      context,
                      ref,
                      'Bonjour BurkiBuy, j’ai une question sur la boutique « ${shop.name} ».',
                    ),
                  ),
                  if (!shop.isPlatform && !mine && (info?.reportsEnabled ?? true)) ...[
                    const Divider(height: 1, indent: 14, endIndent: 14, color: MmColors.border),
                    ListTile(
                      key: const ValueKey('report-shop'),
                      leading: const Icon(Icons.outlined_flag, color: MmColors.ink),
                      title: const Text('Signaler cette boutique'),
                      trailing: const Icon(Icons.chevron_right, color: MmColors.inkMuted),
                      onTap: () => openReport(context, ref, shop.id),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact(this.icon, this.text);

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(icon, size: 18, color: MmColors.primary),
      const SizedBox(width: 10),
      Expanded(child: Text(text, style: const TextStyle(fontSize: 13.5))),
    ],
  );
}

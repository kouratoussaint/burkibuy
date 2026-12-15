import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/features.dart';
import '../../../notifications/presentation/notifications_page.dart';
import '../../../../design_system/components/mm_banner.dart';
import '../../../../design_system/components/mm_button.dart';
import '../../../../design_system/components/mm_logo.dart';
import '../../../../design_system/tokens.g.dart';
import '../../../personalization/presentation/collections_page.dart';
import '../../data/catalog_repository.dart';
import '../../domain/shop_models.dart';
import 'product_page.dart';
import 'shop_providers.dart';
import 'shop_widgets.dart';

/// Accueil client (maquette planche 01, écran « Accueil ») : logo et cloche, bannière
/// « Crée ton style. Affiche ton mood. », bouton « Créer mon Mood », raccourcis catégories.
/// « Nos collections » (modèles prédéfinis, lot 4.6) apparaît dès qu'une collection est
/// publiée ; « Nos produits » présente le catalogue publié.
class HomeTab extends ConsumerWidget {
  const HomeTab({super.key, required this.onOpenShop, required this.onCreate, this.onOpenShopFilter});

  /// Ouvre la Boutique, filtrée sur une catégorie (null = toutes).
  final ValueChanged<String?> onOpenShop;
  final VoidCallback onCreate;

  /// Ouvre la Boutique avec un filtre ou un tri (promotions, nouveautés).
  final ValueChanged<ShopFilter>? onOpenShopFilter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalog = ref.watch(shopCatalogProvider);
    final personalization = personalizationEnabled(ref);
    final bestIds = ref.watch(bestSellersProvider).value ?? const <String>[];
    void openFilter(ShopFilter f) => onOpenShopFilter == null ? onOpenShop(null) : onOpenShopFilter!(f);

    return RefreshIndicator(
      color: MmColors.primary,
      onRefresh: () => ref.read(shopCatalogProvider.notifier).refresh(),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(MmSizes.pageGutter, MmSpace.s2, MmSizes.pageGutter, MmSpace.s6),
        children: [
          const Row(children: [MmLogo(height: 44), Spacer(), NotificationBell()]),
          const SizedBox(height: MmSpace.s3),
          _Hero(onCreate: onCreate, label: personalization ? 'Créer mon Mood' : 'Découvrir la boutique'),
          const SizedBox(height: MmSpace.s4),
          ...switch (catalog) {
            AsyncData(:final value) => [
              if (value.fromCache) ...[OfflineBanner(catalog: value), const SizedBox(height: MmSpace.s3)],
              if (value.usedCategories.isNotEmpty) ...[
                _CategoryShortcuts(categories: value.usedCategories.take(4).toList(), onOpenShop: onOpenShop),
                const SizedBox(height: MmSpace.s4),
              ],
              if (personalizationEnabled(ref)) const HomeCollectionsSection(),
              ..._sections(context, value, personalization, bestIds, openFilter),
            ],
            AsyncError(:final error) => [
              MmBanner(
                kind: MmBannerKind.error,
                message: error is CatalogFailure ? error.message : 'Catalogue indisponible. Tirez pour réessayer.',
              ),
            ],
            _ => [
              const Padding(
                padding: EdgeInsets.all(MmSpace.s6),
                child: Center(child: CircularProgressIndicator(color: MmColors.primary)),
              ),
            ],
          },
        ],
      ),
    );
  }

  /// Sections façon AliExpress (lot 7.2) : promotions, nouveautés, meilleures ventes, tous les articles.
  List<Widget> _sections(
    BuildContext context,
    ShopCatalog catalog,
    bool personalization,
    List<String> bestIds,
    ValueChanged<ShopFilter> openFilter,
  ) {
    final now = DateTime.now();
    final text = Theme.of(context).textTheme;
    final all = const ShopFilter().apply(catalog, now: now, forSaleOnly: !personalization);
    if (all.isEmpty) return [Text('Le catalogue arrive bientôt.', style: text.bodyMedium)];
    final promos = all.where((p) => p.onPromo(now)).take(10).toList();
    final newest = const ShopFilter(sort: ShopSort.newest).apply(catalog, now: now, forSaleOnly: !personalization);
    final byId = {for (final p in all) p.id: p};
    final best = [for (final id in bestIds) ?byId[id]].take(10).toList();
    void open(ShopProduct p) => context.push(ProductPage.routeFor(p.id));
    return [
      if (promos.isNotEmpty) ...[
        _SectionHeader(title: 'Promotions', onSeeAll: () => openFilter(const ShopFilter(promoOnly: true))),
        const SizedBox(height: MmSpace.s2),
        _ProductStrip(key: const ValueKey('strip-promos'), products: promos, onOpen: open),
        const SizedBox(height: MmSpace.s4),
      ],
      _SectionHeader(
        title: 'Nouveautés',
        onSeeAll: () => openFilter(const ShopFilter(sort: ShopSort.newest)),
      ),
      const SizedBox(height: MmSpace.s2),
      _ProductStrip(key: const ValueKey('strip-newest'), products: newest.take(10).toList(), onOpen: open),
      const SizedBox(height: MmSpace.s4),
      if (best.isNotEmpty) ...[
        const _SectionHeader(title: 'Meilleures ventes'),
        const SizedBox(height: MmSpace.s2),
        _ProductStrip(key: const ValueKey('strip-best'), products: best, onOpen: open),
        const SizedBox(height: MmSpace.s4),
      ],
      _SectionHeader(title: 'Tous nos articles', onSeeAll: () => openFilter(const ShopFilter())),
      const SizedBox(height: MmSpace.s2),
      GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisSpacing: MmSpace.s3,
          crossAxisSpacing: MmSpace.s3,
          childAspectRatio: 0.66,
        ),
        itemCount: all.take(20).length,
        itemBuilder: (_, i) => ProductCard(product: all[i], onTap: () => open(all[i])),
      ),
      if (all.length > 20) ...[
        const SizedBox(height: MmSpace.s3),
        MmButton(
          label: 'Voir toute la boutique',
          variant: MmButtonVariant.secondary,
          onPressed: () => openFilter(const ShopFilter()),
        ),
      ],
    ];
  }
}

/// Rangée horizontale de cartes.
class _ProductStrip extends StatelessWidget {
  const _ProductStrip({super.key, required this.products, required this.onOpen});

  final List<ShopProduct> products;
  final ValueChanged<ShopProduct> onOpen;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 250,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      itemCount: products.length,
      separatorBuilder: (_, _) => const SizedBox(width: MmSpace.s3),
      itemBuilder: (_, i) => SizedBox(
        width: 160,
        child: ProductCard(product: products[i], onTap: () => onOpen(products[i])),
      ),
    ),
  );
}

class _Hero extends StatelessWidget {
  const _Hero({required this.onCreate, required this.label});

  final VoidCallback onCreate;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Bannière : texte #111827 sur l'orange (décision D2). Photo de la maquette à fournir.
        Container(
          constraints: const BoxConstraints(minHeight: 140),
          padding: const EdgeInsets.all(MmSpace.s5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(MmRadius.tile),
            gradient: const LinearGradient(
              colors: [MmColors.primary, Color(0xFFFF9A3D)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          alignment: Alignment.centerLeft,
          child: Text(
            'Crée ton style.\nAffiche ton mood.',
            style: Theme.of(context).textTheme.headlineSmall
                ?.copyWith(color: MmColors.onPrimary, fontWeight: FontWeight.w700, height: 1.2),
          ),
        ),
        const SizedBox(height: MmSpace.s3),
        MmButton(label: label, icon: Icons.arrow_forward, onPressed: onCreate),
      ],
    );
  }
}

class _CategoryShortcuts extends StatelessWidget {
  const _CategoryShortcuts({required this.categories, required this.onOpenShop});

  final List<ShopCategory> categories;
  final ValueChanged<String?> onOpenShop;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    Widget item(IconData icon, String label, VoidCallback onTap) => Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(MmRadius.md),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: MmSpace.s2),
          child: Column(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(color: MmColors.iconTint, borderRadius: BorderRadius.circular(MmRadius.lg)),
                child: Icon(icon, color: MmColors.ink),
              ),
              const SizedBox(height: 6),
              Text(
                label,
                style: text.bodySmall,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
    return Row(
      children: [
        for (final c in categories) item(categoryIcon(c), c.name, () => onOpenShop(c.id)),
        item(Icons.more_horiz, 'Tout voir', () => onOpenShop(null)),
      ],
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, this.onSeeAll});

  final String title;
  final VoidCallback? onSeeAll;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
        if (onSeeAll != null)
          TextButton(
            onPressed: onSeeAll,
            style: TextButton.styleFrom(foregroundColor: MmColors.ink),
            child: const Text('Voir tout'),
          ),
      ],
    );
  }
}

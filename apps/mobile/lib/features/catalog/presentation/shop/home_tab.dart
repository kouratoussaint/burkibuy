import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../design_system/components/mm_banner.dart';
import '../../../../design_system/components/mm_button.dart';
import '../../../../design_system/components/mm_logo.dart';
import '../../../../design_system/components/mm_toast.dart';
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
  const HomeTab({super.key, required this.onOpenShop, required this.onCreate});

  /// Ouvre la Boutique, filtrée sur une catégorie (null = toutes).
  final ValueChanged<String?> onOpenShop;
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalog = ref.watch(shopCatalogProvider);
    final text = Theme.of(context).textTheme;

    return RefreshIndicator(
      color: MmColors.primary,
      onRefresh: () => ref.read(shopCatalogProvider.notifier).refresh(),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(MmSizes.pageGutter, MmSpace.s2, MmSizes.pageGutter, MmSpace.s6),
        children: [
          Row(
            children: [
              const MmLogo(height: 44),
              const Spacer(),
              IconButton(
                tooltip: 'Notifications',
                icon: const Icon(Icons.notifications_none, color: MmColors.ink),
                onPressed: () => MmToast.show(context, 'Les notifications arrivent avec les commandes (jalon 6).'),
              ),
            ],
          ),
          const SizedBox(height: MmSpace.s3),
          _Hero(onCreate: onCreate),
          const SizedBox(height: MmSpace.s4),
          ...switch (catalog) {
            AsyncData(:final value) => [
              if (value.fromCache) ...[OfflineBanner(catalog: value), const SizedBox(height: MmSpace.s3)],
              if (value.usedCategories.isNotEmpty) ...[
                _CategoryShortcuts(categories: value.usedCategories.take(4).toList(), onOpenShop: onOpenShop),
                const SizedBox(height: MmSpace.s4),
              ],
              const HomeCollectionsSection(),
              _SectionHeader(title: 'Nos produits', onSeeAll: () => onOpenShop(null)),
              const SizedBox(height: MmSpace.s2),
              if (value.products.isEmpty)
                Text('Le catalogue arrive bientôt.', style: text.bodyMedium)
              else
                SizedBox(
                  height: 224,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: value.products.take(10).length,
                    separatorBuilder: (_, _) => const SizedBox(width: MmSpace.s3),
                    itemBuilder: (_, i) {
                      final p = value.products[i];
                      return SizedBox(
                        width: 160,
                        child: ProductCard(product: p, onTap: () => context.push(ProductPage.routeFor(p.id))),
                      );
                    },
                  ),
                ),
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
}

class _Hero extends StatelessWidget {
  const _Hero({required this.onCreate});

  final VoidCallback onCreate;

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
        MmButton(label: 'Créer mon Mood', icon: Icons.arrow_forward, onPressed: onCreate),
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
  const _SectionHeader({required this.title, required this.onSeeAll});

  final String title;
  final VoidCallback onSeeAll;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
        TextButton(
          onPressed: onSeeAll,
          style: TextButton.styleFrom(foregroundColor: MmColors.ink),
          child: const Text('Voir tout'),
        ),
      ],
    );
  }
}

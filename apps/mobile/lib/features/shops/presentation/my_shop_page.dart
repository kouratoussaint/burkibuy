import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/format/date_time.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../../design_system/tokens.g.dart';
import '../../catalog/data/catalog_repository.dart' show CatalogFailure;
import '../shops.dart';
import 'badge_page.dart';
import 'my_products_page.dart';
import 'public_shop_page.dart';
import 'shop_form_page.dart';
import 'shop_widgets.dart';

const _all = (filter: 'all', search: '');

/// « Ma boutique » (maquette V1-M-EspaceVendeur). Les commandes y arriveront avec le lot des commandes par vendeur.
class MyShopPage extends ConsumerWidget {
  const MyShopPage({super.key});

  static const route = '/ma-boutique';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mine = ref.watch(myShopProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Ma boutique')),
      body: switch (mine) {
        AsyncValue(value: final s?) => RefreshIndicator(
          color: MmColors.primary,
          onRefresh: () async {
            ref.invalidate(myShopProductsProvider);
            await ref.refresh(myShopProvider.future).then((_) {}, onError: (_) {});
          },
          child: _Body(shop: s),
        ),
        AsyncError(:final error) => MmErrorState(
          message: error is CatalogFailure ? error.message : 'Chargement impossible.',
          onRetry: () => ref.invalidate(myShopProvider),
        ),
        AsyncData() => MmEmptyState(
          icon: Icons.storefront_outlined,
          title: 'Vous n’avez pas encore de boutique',
          message: 'Ouvrez-la en quelques minutes, c’est gratuit.',
          actionLabel: 'Ouvrir ma boutique',
          onAction: () => context.pushReplacement(ShopFormPage.route),
        ),
        _ => const MmListSkeleton(rows: 5),
      },
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body({required this.shop});

  final MyShop shop;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final products = ref.watch(myShopProductsProvider(_all)).value;
    final info = ref.watch(marketplaceInfoProvider).value ?? const MarketplaceInfo();
    final withdrawn = products?.count('withdrawn') ?? 0;
    final low = products?.count('low_stock') ?? 0;
    final published = (products?.count('published') ?? 0) > 0;
    const gap = SizedBox(height: MmSpace.s4);
    void openProducts(String filter) => context.push(MyProductsPage.routeFor(filter));

    return ListView(
      padding: const EdgeInsets.all(MmSizes.pageGutter),
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: MmColors.ink, borderRadius: BorderRadius.circular(MmRadius.tile)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  ShopLogo(name: shop.name, path: shop.logoPath, size: 52),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          shop.name,
                          style: const TextStyle(
                            fontFamily: MmFonts.heading,
                            fontWeight: FontWeight.w700,
                            fontSize: 18,
                            color: Colors.white,
                          ),
                        ),
                        Text(
                          '${shop.type.label}, ${shop.city}',
                          style: const TextStyle(fontSize: 13, color: Color(0xFFD1D5DB)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  MmStatusPill(
                    label: shop.suspended ? 'Suspendue' : 'Ouverte',
                    kind: shop.suspended ? MmPillKind.bad : MmPillKind.ok,
                  ),
                ],
              ),
              if (!shop.suspended) ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  key: const ValueKey('see-as-client'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Color(0xFF4B5563)),
                    minimumSize: const Size.fromHeight(46),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(MmRadius.md)),
                  ),
                  onPressed: () => context.push(PublicShopPage.routeFor(shop.id)),
                  icon: const Icon(Icons.visibility_outlined, size: 20),
                  label: const Text('Voir comme un client'),
                ),
              ],
            ],
          ),
        ),
        if (shop.suspended) ...[
          gap,
          MmBanner(
            kind: MmBannerKind.error,
            title: 'Votre boutique est suspendue',
            message:
                'Motif : ${shop.suspendedReason ?? 'non précisé'}. Vos articles ne sont plus visibles des clients.',
          ),
          const SizedBox(height: MmSpace.s2),
          OutlinedButton(
            onPressed: () =>
                writeToBurkiBuy(context, ref, 'Bonjour BurkiBuy, ma boutique « ${shop.name} » est suspendue.'),
            child: const Text('Écrire à BurkiBuy'),
          ),
        ],
        if (!published || !shop.verified) ...[
          gap,
          MmTile(
            title: 'Bien démarrer',
            icon: Icons.check,
            children: [
              _Step(done: true, title: 'Boutique ouverte', detail: mmDateTime(shop.createdAt)),
              _Step(
                done: published,
                title: 'Premier article publié',
                detail: 'En vente dès la publication',
                action: published || products == null || shop.suspended ? null : ('Ajouter', () => openProducts('all')),
              ),
              _Step(
                done: shop.verified,
                title: 'Boutique vérifiée',
                detail: switch (shop.badgeStatus) {
                  'pending' => 'Documents en cours de contrôle',
                  'rejected' => 'Refusée : ${shop.badgeReason ?? 'envoyez de nouveaux documents'}',
                  _ => 'Badge facultatif',
                },
                action: shop.verified || shop.badgeStatus == 'pending' || !info.badgeEnabled || shop.suspended
                    ? null
                    : (shop.badgeStatus == 'rejected' ? 'Refaire' : 'Demander', () => context.push(BadgePage.route)),
              ),
            ],
          ),
        ],
        if (withdrawn > 0 || low > 0) ...[
          gap,
          Text('À traiter', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: MmSpace.s2),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                if (withdrawn > 0)
                  Expanded(
                    child: _Todo(
                      count: withdrawn,
                      label: withdrawn > 1 ? 'Articles retirés par BurkiBuy' : 'Article retiré par BurkiBuy',
                      icon: Icons.warning_amber_rounded,
                      color: const Color(0xFFB91C1C),
                      onTap: () => openProducts('withdrawn'),
                    ),
                  ),
                if (low > 0)
                  Expanded(
                    child: _Todo(
                      count: low,
                      label: 'Stock bas',
                      icon: Icons.schedule,
                      onTap: () => openProducts('low_stock'),
                    ),
                  ),
              ],
            ),
          ),
        ],
        gap,
        MmTile(
          padding: const EdgeInsets.symmetric(vertical: 4),
          children: [
            Column(
              children: [
                _Link(
                  key: const ValueKey('my-products'),
                  icon: Icons.checkroom_outlined,
                  label: 'Mes articles',
                  value: products == null ? null : '${products.count('all')}',
                  onTap: () => openProducts('all'),
                ),
                const Divider(height: 1, indent: 14, endIndent: 14, color: MmColors.border),
                _Link(
                  key: const ValueKey('shop-settings'),
                  icon: Icons.settings_outlined,
                  label: 'Réglages de la boutique',
                  onTap: () => context.push(ShopSettingsPage.route),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({required this.done, required this.title, required this.detail, this.action});

  final bool done;
  final String title;
  final String detail;
  final (String, VoidCallback)? action;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        width: 26,
        height: 26,
        decoration: BoxDecoration(
          color: done ? MmColors.primary : Colors.transparent,
          shape: BoxShape.circle,
          border: Border.all(color: done ? MmColors.primary : MmColors.disabled, width: 2),
        ),
        child: done ? const Icon(Icons.check, size: 16, color: MmColors.onPrimary, semanticLabel: 'Fait') : null,
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
            Text(detail, style: const TextStyle(fontSize: 13, color: MmColors.inkMuted)),
          ],
        ),
      ),
      if (action case (final label, final onTap)?)
        OutlinedButton(
          key: ValueKey('step-$title'),
          style: OutlinedButton.styleFrom(
            foregroundColor: MmColors.primary,
            side: const BorderSide(color: MmColors.primary),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(MmRadius.md)),
          ),
          onPressed: onTap,
          child: Text(label),
        ),
    ],
  );
}

class _Todo extends StatelessWidget {
  const _Todo({
    required this.count,
    required this.label,
    required this.icon,
    required this.onTap,
    this.color = MmColors.ink,
  });

  final int count;
  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: MmColors.tile,
    borderRadius: BorderRadius.circular(MmRadius.lg),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$count',
                    style: TextStyle(
                      fontFamily: MmFonts.heading,
                      fontWeight: FontWeight.w700,
                      fontSize: 22,
                      color: color,
                    ),
                  ),
                  Text(label, style: const TextStyle(fontSize: 13, color: MmColors.inkMuted)),
                ],
              ),
            ),
            Icon(icon, color: color),
          ],
        ),
      ),
    ),
  );
}

class _Link extends StatelessWidget {
  const _Link({super.key, required this.icon, required this.label, required this.onTap, this.value});

  final IconData icon;
  final String label;
  final String? value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(icon, color: MmColors.ink),
    title: Text(label),
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (value != null) Text(value!, style: const TextStyle(color: MmColors.inkMuted)),
        const Icon(Icons.chevron_right, color: MmColors.inkMuted),
      ],
    ),
    onTap: onTap,
  );
}

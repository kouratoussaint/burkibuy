import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../design_system/components/mm_button.dart';
import '../../design_system/components/mm_v2.dart';
import '../../design_system/tokens.g.dart';
import '../catalog/domain/shop_models.dart';
import '../catalog/presentation/shop/product_page.dart' show ProductPage;
import '../catalog/presentation/shop/shop_providers.dart';
import '../catalog/presentation/shop/shop_widgets.dart';
import 'daily.dart';

/// « L'offre du jour » (maquette MK-2) : la meilleure promo, puis les autres. Le compte à rebours est celui de la
/// vraie fin de la promotion ; sans date de fin, aucun compte à rebours.
class DailyOfferPage extends ConsumerWidget {
  const DailyOfferPage({super.key, this.article});

  /// Article annoncé par la notification.
  final String? article;

  static const route = '/offre-du-jour';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offer = ref.watch(dailyOfferProvider(article));
    final catalog = ref.watch(shopCatalogProvider);
    void retry() => ref
      ..invalidate(dailyOfferProvider(article))
      ..invalidate(shopCatalogProvider);
    final error = offer.error ?? catalog.error;
    return Scaffold(
      backgroundColor: MmColors.surfaceMuted,
      appBar: AppBar(
        title: const Text(
          'L’offre du jour',
          style: TextStyle(
            fontFamily: MmFonts.heading,
            fontWeight: FontWeight.w600,
            fontSize: 19,
            color: MmColors.highlight,
          ),
        ),
        backgroundColor: MmColors.primary,
        surfaceTintColor: Colors.transparent,
        foregroundColor: MmColors.onPrimary,
        systemOverlayStyle: SystemUiOverlayStyle.light,
      ),
      body: switch ((offer.value, catalog.value)) {
        (final o?, final c?) => _Body(offer: o, catalog: c, onRefresh: () async => retry()),
        _ when error != null => MmErrorState(
          message: mmErrorMessage(error, 'Offre indisponible.'),
          offline: mmIsOffline(error),
          onRetry: retry,
        ),
        _ => const Center(child: CircularProgressIndicator(color: MmColors.primary)),
      },
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.offer, required this.catalog, required this.onRefresh});

  final DailyOffer offer;
  final ShopCatalog catalog;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    void open(String id) => context.push(ProductPage.routeFor(id));
    final best = offer.productId == null ? null : catalog.productById(offer.productId!);
    final others = [
      for (final p in const ShopFilter(promoOnly: true).apply(catalog, forSaleOnly: true))
        if (p.id != best?.id) p,
    ];
    if (best == null && others.isEmpty) {
      return MmEmptyState(
        icon: Icons.local_offer_outlined,
        title: 'Pas de promo aujourd’hui',
        message: 'Revenez demain, ou regardez ce qui vient d’arriver.',
        actionLabel: 'Voir les nouveautés',
        onAction: () => context.push('/decouvrir/nouveautes'),
      );
    }
    final price = best?.fromPrice(DateTime.now());
    final text = Theme.of(context).textTheme;
    return RefreshIndicator(
      color: MmColors.primary,
      onRefresh: onRefresh,
      child: CustomScrollView(
        slivers: [
          if (best != null)
            SliverToBoxAdapter(
              child: Container(
                margin: const EdgeInsets.all(12),
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(color: MmColors.tile, borderRadius: BorderRadius.circular(16)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (offer.endsAt case final end?)
                      PromoCountdownStrip(endsAt: end)
                    else
                      Container(
                        color: MmColors.discount,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        child: const Text(
                          'Promo du jour',
                          style: TextStyle(color: MmColors.onPrimary, fontWeight: FontWeight.w700),
                        ),
                      ),
                    InkWell(
                      key: const ValueKey('daily-best'),
                      onTap: () => open(best.id),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            AspectRatio(
                              aspectRatio: 1.25,
                              child: CatalogImage(path: best.thumbPath, fit: BoxFit.contain),
                            ),
                            const SizedBox(height: 12),
                            Text(best.name, style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                            if (best.seller case final s?)
                              Text(s.name, style: text.bodySmall?.copyWith(color: MmColors.inkMuted)),
                            const SizedBox(height: 8),
                            if (price != null)
                              Wrap(
                                spacing: 10,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  MmPrice(
                                    current: price.current,
                                    regular: price.regular,
                                    fromPrefix: best.hasVariablePrice,
                                    inline: true,
                                  ),
                                  if (price.discountPercent > 0)
                                    MmDiscountChip(label: '-${price.discountPercent} %', color: MmColors.discount),
                                ],
                              ),
                            const SizedBox(height: 12),
                            MmButton(label: 'Voir l’article', onPressed: () => open(best.id)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (others.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                child: Text('Aussi en promo aujourd’hui', style: text.titleMedium),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
              sliver: SliverGrid.builder(
                gridDelegate: ProductGridDelegate(scaler: MediaQuery.textScalerOf(context)),
                itemCount: others.length,
                itemBuilder: (_, i) => ProductCard(product: others[i], onTap: () => open(others[i].id)),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

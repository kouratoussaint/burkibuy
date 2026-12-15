import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/tokens.g.dart';
import '../../catalog/data/catalog_repository.dart';
import '../../pricing/data/pricing_repository.dart' show fcfa;
import '../data/orders_repository.dart';
import 'checkout_page.dart';
import 'order_detail_page.dart';

/// « Mes commandes » (onglet Commandes) : liste et statut ; une commande ouvre son suivi.
class MyOrdersSection extends ConsumerWidget {
  const MyOrdersSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final muted = text.bodySmall?.copyWith(color: MmColors.inkMuted);
    final orders = ref.watch(myOrdersProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Mes commandes', style: text.titleLarge),
        const SizedBox(height: MmSpace.s3),
        switch (orders) {
          AsyncError(:final error) => MmBanner(
            kind: MmBannerKind.error,
            message: error is CatalogFailure ? error.message : 'Chargement des commandes impossible.',
          ),
          AsyncData(:final value) when value.isEmpty => Text('Aucune commande pour le moment.', style: muted),
          AsyncData(:final value) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final o in value) ...[
                InkWell(
                  key: ValueKey('order-${o.id}'),
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => context.push(OrderDetailPage.routeFor(o.id)),
                  child: MmTile(
                    title: o.number,
                    icon: Icons.receipt_long_outlined,
                    trailing: Text(fcfa(o.totalFcfa), style: text.titleMedium),
                    children: [
                      Text(orderStatusLabel(o.status), style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                      Text(
                        '${_date(o.createdAt)} · ${o.articles} article${o.articles > 1 ? 's' : ''} · ${o.fulfillment.label}'
                        '${o.isSamplePricing ? ' · tarifs fictifs' : ''}',
                        style: muted,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: MmSpace.s3),
              ],
            ],
          ),
          _ => const LinearProgressIndicator(color: MmColors.primary),
        },
      ],
    );
  }

  static String _date(DateTime d) {
    final l = d.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(l.day)}/${two(l.month)}/${l.year}';
  }
}

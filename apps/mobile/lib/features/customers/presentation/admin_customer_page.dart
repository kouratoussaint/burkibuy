import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/tokens.g.dart';
import '../../catalog/data/catalog_repository.dart';
import '../../orders/data/orders_repository.dart' show orderStatusLabel;
import '../../orders/presentation/admin/admin_order_page.dart';
import '../../orders/presentation/order_detail_page.dart' show externalLinkLauncherProvider;
import '../../pricing/data/pricing_repository.dart' show fcfa;
import '../data/customers_repository.dart';
import 'admin_customers_page.dart';

final customerProvider = FutureProvider.autoDispose.family<CustomerDetail, String>(
  (ref, id) => ref.watch(customersRepositoryProvider).detail(id),
);

/// Fiche client (lot 8.4) : coordonnées, indicateurs, adresses, historique des commandes, suspension.
class AdminCustomerPage extends ConsumerWidget {
  const AdminCustomerPage({required this.customerId, super.key});

  final String customerId;

  static const route = '/admin/clients/:id';
  static String routeFor(String id) => '/admin/clients/$id';

  Future<void> _toggle(BuildContext context, WidgetRef ref, CustomerDetail d) async {
    final suspend = !d.row.suspended;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(suspend ? 'Suspendre ce compte ?' : 'Réactiver ce compte ?'),
        content: Text(
          suspend
              ? '${d.row.displayName} ne pourra plus passer de commande ni publier d’avis. '
                    'Ses commandes en cours ne sont pas modifiées.'
              : '${d.row.displayName} pourra de nouveau commander.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Retour')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: Text(suspend ? 'Suspendre' : 'Réactiver')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(customersRepositoryProvider).setSuspended(d.row.id, suspended: suspend);
      ref.invalidate(customerProvider(customerId));
      if (context.mounted) {
        MmToast.show(context, suspend ? 'Compte suspendu.' : 'Compte réactivé.', kind: MmBannerKind.success);
      }
    } on CatalogFailure catch (e) {
      if (context.mounted) MmToast.show(context, e.message, kind: MmBannerKind.error);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final muted = text.bodySmall?.copyWith(color: MmColors.inkMuted);
    final detail = ref.watch(customerProvider(customerId));
    final open = ref.read(externalLinkLauncherProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Fiche client')),
      body: switch (detail) {
        AsyncError(:final error) => Padding(
          padding: const EdgeInsets.all(MmSizes.pageGutter),
          child: MmBanner(
            kind: MmBannerKind.error,
            message: error is CatalogFailure ? error.message : 'Chargement impossible.',
          ),
        ),
        AsyncData(value: final d) => RefreshIndicator(
          color: MmColors.primary,
          onRefresh: () => ref.refresh(customerProvider(customerId).future),
          child: ListView(
            padding: const EdgeInsets.all(MmSizes.pageGutter),
            children: [
              MmTile(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(d.row.displayName, style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                      ),
                      if (d.row.suspended) const SuspendedBadge(),
                    ],
                  ),
                  if (d.row.email != null) Text(d.row.email!, style: muted),
                  Text(
                    [
                      'Inscrit le ${shortDate(d.row.createdAt)}',
                      if (!d.profileCompleted) 'profil incomplet',
                      if (d.isStaff) 'membre de l’équipe',
                    ].join(' · '),
                    style: muted,
                  ),
                  if (d.row.whatsapp != null)
                    Wrap(
                      spacing: MmSpace.s2,
                      children: [
                        TextButton.icon(
                          icon: const Icon(Icons.call_outlined),
                          label: Text(d.row.whatsapp!),
                          onPressed: () => open(Uri(scheme: 'tel', path: d.row.whatsapp)),
                        ),
                        TextButton.icon(
                          icon: const Icon(Icons.chat_outlined),
                          label: const Text('WhatsApp'),
                          onPressed: () => open(Uri.https('wa.me', '/${d.row.whatsapp!.replaceAll('+', '')}')),
                        ),
                      ],
                    ),
                ],
              ),
              const SizedBox(height: MmSpace.s3),
              MmTile(
                title: 'En chiffres',
                icon: Icons.insights_outlined,
                children: [
                  _Stat(
                    'Commandes',
                    '${d.row.stats.ordersCount}'
                        '${d.row.stats.cancelledCount > 0 ? ' (dont ${d.row.stats.cancelledCount} annulée${d.row.stats.cancelledCount > 1 ? 's' : ''})' : ''}',
                  ),
                  _Stat('Montant commandé', fcfa(d.row.stats.orderedFcfa), key: const ValueKey('customer-ordered')),
                  _Stat('Montant encaissé', fcfa(d.row.stats.paidFcfa)),
                  _Stat('Reste à payer', fcfa(d.row.stats.balanceFcfa), strong: d.row.stats.balanceFcfa > 0),
                  _Stat('Avis publiés', '${d.reviewsCount}'),
                  Text(
                    'Montant commandé : commandes non annulées. Reste à payer : commandé non encore encaissé.',
                    style: muted,
                  ),
                ],
              ),
              const SizedBox(height: MmSpace.s3),
              MmTile(
                title: 'Adresses',
                icon: Icons.place_outlined,
                children: [
                  if (d.addresses.isEmpty) Text('Aucune adresse enregistrée.', style: muted),
                  for (final a in d.addresses)
                    Padding(
                      padding: const EdgeInsets.only(bottom: MmSpace.s2),
                      child: Text(
                        [
                          if (a.label != null) a.label!,
                          a.city,
                          if (a.district != null) a.district!,
                          if (a.sector != null) 'secteur ${a.sector}',
                          if (a.landmark != null) a.landmark!,
                          if (a.phone != null) a.phone!,
                          if (a.isDefault) 'par défaut',
                        ].join(' · '),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: MmSpace.s3),
              MmTile(
                title: 'Commandes',
                icon: Icons.receipt_long_outlined,
                children: [
                  if (d.orders.isEmpty) Text('Aucune commande.', style: muted),
                  for (final o in d.orders)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('${o.number} · ${fcfa(o.totalFcfa)}'),
                      subtitle: Text(
                        [
                          orderStatusLabel(o.status),
                          shortDate(o.createdAt),
                          '${o.articles} article${o.articles > 1 ? 's' : ''}',
                          if (o.status != 'cancelled' && o.paidFcfa < o.totalFcfa)
                            'reste ${fcfa(o.totalFcfa - o.paidFcfa)}',
                        ].join(' · '),
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => context.push(AdminOrderPage.routeFor(o.id)),
                    ),
                ],
              ),
              if (d.canManage) ...[
                const SizedBox(height: MmSpace.s3),
                OutlinedButton.icon(
                  key: const ValueKey('customer-status'),
                  style: d.row.suspended
                      ? null
                      : OutlinedButton.styleFrom(
                          foregroundColor: MmColors.error,
                          side: const BorderSide(color: MmColors.error),
                        ),
                  icon: Icon(d.row.suspended ? Icons.lock_open : Icons.block),
                  label: Text(d.row.suspended ? 'Réactiver le compte' : 'Suspendre le compte'),
                  onPressed: () => _toggle(context, ref, d),
                ),
              ],
            ],
          ),
        ),
        _ => const Center(child: CircularProgressIndicator(color: MmColors.primary)),
      },
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value, {this.strong = false, super.key});

  final String label;
  final String value;
  final bool strong;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: MmSpace.s1),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        Text(value, style: strong ? const TextStyle(fontWeight: FontWeight.w700) : null),
      ],
    ),
  );
}

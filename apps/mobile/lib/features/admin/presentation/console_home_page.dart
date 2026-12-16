import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/components/mm_v2.dart';
import '../../../design_system/tokens.g.dart';
import '../../orders/presentation/admin/admin_order_page.dart';
import '../../orders/presentation/admin/admin_orders_page.dart' show StaffStatusBadge;
import '../../profile/presentation/profile_providers.dart';
import '../data/console_repository.dart';

/// Console · Accueil (lot 10.6, maquette ADM-Mobile-Accueil) : montants du jour, « À traiter » (chaque tuile
/// ouvre la liste concernée), dernières commandes. Seul ce que le rôle permet est affiché.
class ConsoleHomePage extends ConsumerWidget {
  const ConsoleHomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final overview = ref.watch(consoleOverviewProvider);
    final name = ref.watch(profileProvider).value?.firstName;
    return Scaffold(
      backgroundColor: MmColors.background,
      appBar: AppBar(
        title: Text(name == null ? 'Accueil' : 'Bonjour $name'),
        actions: [
          IconButton(
            tooltip: 'Tableau de bord détaillé',
            icon: const Icon(Icons.insights_outlined),
            onPressed: () => context.push('/admin/tableau-de-bord'),
          ),
        ],
      ),
      body: RefreshIndicator(
        color: MmColors.primary,
        onRefresh: () => ref.refresh(consoleOverviewProvider.future),
        child: switch (overview) {
          AsyncError(:final error) when overview.value == null => ListView(
            children: [
              MmErrorState(
                message: mmErrorMessage(error, 'Chargement impossible.'),
                offline: mmIsOffline(error),
                onRetry: () => ref.invalidate(consoleOverviewProvider),
              ),
            ],
          ),
          _ when overview.value == null => const MmListSkeleton(rows: 4, thumbnail: false),
          _ => _Body(o: overview.value!),
        },
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.o});

  final ConsoleOverview o;

  @override
  Widget build(BuildContext context) {
    final amounts = [
      if (o.count('cashed_today') case final v?) ('Encaissé aujourd\'hui', '${mmAmount(v)} FCFA'),
      if (o.count('sales_today') case final v?) ('Ventes du jour', '${mmAmount(v)} FCFA'),
      if (o.count('orders_today') case final v?) ('Commandes du jour', '$v'),
    ];
    final tasks = <({String key, String label, IconData icon, String route})>[
      (
        key: 'to_confirm',
        label: 'À confirmer',
        icon: Icons.mark_email_unread_outlined,
        route: '/admin/commandes?statut=received',
      ),
      (
        key: 'to_prepare',
        label: 'À préparer',
        icon: Icons.inventory_2_outlined,
        route: '/admin/commandes?statut=approved',
      ),
      (key: 'ready', label: 'Prêtes', icon: Icons.check_circle_outline, route: '/admin/commandes?statut=ready'),
      (key: 'unassigned', label: 'Sans livreur', icon: Icons.person_off_outlined, route: '/admin/livraisons'),
      (key: 'my_deliveries', label: 'Mes livraisons', icon: Icons.local_shipping_outlined, route: '/admin/livraisons'),
      (key: 'proofs', label: 'Captures à vérifier', icon: Icons.receipt_long_outlined, route: '/admin/captures'),
      (key: 'low_stock', label: 'Stock bas', icon: Icons.warning_amber_rounded, route: '/admin/catalogue'),
    ].where((t) => o.count(t.key) != null).toList();
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        if (amounts.isNotEmpty)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: MmColors.navDark, borderRadius: BorderRadius.circular(16)),
            child: Wrap(
              spacing: 24,
              runSpacing: 12,
              children: [
                for (final (label, value) in amounts)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label, style: const TextStyle(color: Color(0xFFD1D5DB), fontSize: 12)),
                      Text(
                        value,
                        style: const TextStyle(
                          color: Colors.white,
                          fontFamily: MmFonts.heading,
                          fontWeight: FontWeight.w700,
                          fontSize: 20,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        if (tasks.isNotEmpty) ...[
          const Padding(
            padding: EdgeInsets.fromLTRB(4, 16, 4, 8),
            child: Text(
              'À traiter',
              style: TextStyle(fontFamily: MmFonts.heading, fontWeight: FontWeight.w600, fontSize: 16),
            ),
          ),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 2.1,
            children: [
              for (final t in tasks)
                Material(
                  key: ValueKey('task-${t.key}'),
                  color: MmColors.tile,
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => context.push(t.route),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          Icon(t.icon, color: (o.count(t.key) ?? 0) > 0 ? MmColors.primary : MmColors.inkMuted),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  '${o.count(t.key)}',
                                  style: const TextStyle(
                                    fontFamily: MmFonts.heading,
                                    fontSize: 20,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  t.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
                                ),
                              ],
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
        if (o.recent.isNotEmpty) ...[
          const Padding(
            padding: EdgeInsets.fromLTRB(4, 16, 4, 8),
            child: Text(
              'Dernières commandes',
              style: TextStyle(fontFamily: MmFonts.heading, fontWeight: FontWeight.w600, fontSize: 16),
            ),
          ),
          Material(
            color: MmColors.tile,
            borderRadius: BorderRadius.circular(14),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final r in o.recent)
                  ListTile(
                    title: Text('${r.number} · ${r.customer}', maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text('${mmAmount(r.totalFcfa)} FCFA'),
                    trailing: StaffStatusBadge(status: r.status),
                    onTap: () => context.push(AdminOrderPage.routeFor(r.id)),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

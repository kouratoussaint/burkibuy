import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/components/mm_v2.dart';
import '../../../design_system/tokens.g.dart';
import '../../orders/presentation/admin/admin_order_page.dart';
import '../../orders/presentation/admin/admin_orders_page.dart' show StaffStatusBadge;
import '../../profile/presentation/profile_providers.dart';
import '../data/console_repository.dart';
import '../data/unpaid_orders.dart';
import '../../../core/supabase/providers.dart';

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
            tooltip: 'Statistiques',
            icon: const Icon(Icons.insights_outlined),
            onPressed: () => context.push('/admin/tableau-de-bord'),
          ),
        ],
      ),
      body: RefreshIndicator(
        color: MmColors.primary,
        onRefresh: () {
          ref.invalidate(unpaidOrdersProvider);
          return ref.refresh(consoleOverviewProvider.future);
        },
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
      if (o.count('cashed_today') case final v?) ('Encaissé aujourd\'hui', '${mmAmount(v)} F'),
      if (o.count('sales_today') case final v?) ('Ventes du jour', '${mmAmount(v)} F'),
      if (o.count('orders_today') case final v?) ('Commandes du jour', '$v'),
    ];
    final tasks = <({String key, String label, IconData icon, String route})>[
      (
        key: 'to_confirm',
        label: 'À confirmer, boutique BurkiBuy',
        icon: Icons.mark_email_unread_outlined,
        route: '/admin/commandes?statut=received',
      ),
      (
        key: 'sellers_to_confirm',
        label: 'À confirmer par les vendeurs',
        icon: Icons.storefront_outlined,
        route: '/admin/commandes?statut=received',
      ),
      (
        key: 'late_sellers',
        label: 'Vendeurs en retard',
        icon: Icons.running_with_errors_outlined,
        route: '/admin/commandes?statut=late',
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
    ].where((t) => o.count(t.key) != null && (t.key != 'late_sellers' || o.count(t.key)! > 0)).toList();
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
            childAspectRatio: mmBigText(context) ? 1.1 : 2.1,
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
                                  maxLines: mmBigText(context) ? 4 : 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12, height: 1.2, color: MmColors.inkMuted),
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
        const _UnpaidSection(),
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
                    title: Text(
                      '${r.number} · ${r.customer}',
                      maxLines: mmBigText(context) ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text('${mmAmount(r.totalFcfa)} F'),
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

/// Commandes pas encore encaissées (demande du 17/12/2026) : total, commandes déjà remises d'abord ; chaque ligne
/// ouvre la commande pour encaisser. Visible avec « Statistiques financières » ou « Encaisser ».
class _UnpaidSection extends ConsumerStatefulWidget {
  const _UnpaidSection();

  @override
  ConsumerState<_UnpaidSection> createState() => _UnpaidSectionState();
}

class _UnpaidSectionState extends ConsumerState<_UnpaidSection> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    if (!perms.contains('stats.finance') && !perms.contains('payments.record')) return const SizedBox.shrink();
    final d = ref.watch(unpaidOrdersProvider).value;
    if (d == null) return const SizedBox.shrink();
    final shown = _all ? d.items : d.items.take(5).toList();
    return Column(
      key: const ValueKey('home-unpaid'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Pas encore encaissées (${d.count})',
                  style: const TextStyle(fontFamily: MmFonts.heading, fontWeight: FontWeight.w600, fontSize: 16),
                ),
              ),
              Text('${mmAmount(d.total)} F', style: const TextStyle(fontWeight: FontWeight.w700)),
            ],
          ),
        ),
        Material(
          color: MmColors.tile,
          borderRadius: BorderRadius.circular(14),
          clipBehavior: Clip.antiAlias,
          child: d.count == 0
              ? const ListTile(title: Text('Toutes les commandes sont encaissées.'))
              : Column(
                  children: [
                    if (d.handedOverCount > 0)
                      Container(
                        width: double.infinity,
                        color: const Color(0xFFFEF3C7),
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        child: Text(
                          '${d.handedOverCount} déjà remise${d.handedOverCount > 1 ? 's' : ''} : '
                          '${mmAmount(d.handedOverTotal)} F à récupérer',
                          style: const TextStyle(fontSize: 12.5, color: Color(0xFF92400E), fontWeight: FontWeight.w600),
                        ),
                      ),
                    for (final r in shown)
                      ListTile(
                        key: ValueKey('unpaid-${r.id}'),
                        title: Text(
                          '${r.number} · ${r.customer}',
                          maxLines: mmBigText(context) ? 2 : 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          'Reste ${mmAmount(r.balance)} F'
                          '${r.paid > 0 ? ' · payé ${mmAmount(r.paid)}' : ''}',
                        ),
                        trailing: StaffStatusBadge(status: r.status),
                        onTap: () => context.push(AdminOrderPage.routeFor(r.id)),
                      ),
                    if (d.items.length > 5)
                      TextButton(
                        key: const ValueKey('unpaid-more'),
                        onPressed: () => setState(() => _all = !_all),
                        child: Text(_all ? 'Voir moins' : 'Voir les ${d.items.length} commandes'),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

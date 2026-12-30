import 'peek.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/components/mm_tone.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../../design_system/tokens.g.dart';
import '../../orders/presentation/admin/admin_order_page.dart';
import '../../orders/presentation/admin/admin_orders_page.dart' show StaffStatusBadge;
import '../../profile/presentation/profile_providers.dart';
import '../data/console_repository.dart';
import '../data/unpaid_orders.dart';
import 'console_definitions_page.dart';
import '../../../core/supabase/providers.dart';

/// Console · Accueil (lot 10.6, maquette ADM-Mobile-Accueil) : montants du jour, « À traiter » (chaque tuile
/// ouvre la liste concernée), dernières commandes. Seul ce que le rôle permet est affiché.
const _unreachable = 'Vérifiez votre connexion. Si le problème continue, il est déjà signalé à l\'équipe technique.';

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
            icon: const Icon(Icons.bar_chart_rounded),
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
                what: 'l\'accueil',
                message: mmErrorMessage(error, _unreachable),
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
    // Lot C1 : une définition par chiffre, les mêmes noms et icônes que la console Web.
    final amounts = [
      if (o.count('sales_today') case final v?) (MmIcons.sales, 'Ventes du jour', '${mmAmount(v)} F'),
      if (o.count('orders_today') case final v?) (MmIcons.orders, 'Commandes du jour', '$v'),
      if (o.count('cashed_today') case final v?) (MmIcons.cashedPlatform, 'Encaissé par BurkiBuy', '${mmAmount(v)} F'),
      if (o.count('cashed_sellers_today') case final v?)
        (MmIcons.cashedSellers, 'Encaissé par les vendeurs', '${mmAmount(v)} F'),
    ];
    final money = [
      if (o.count('for_sellers') case final v?)
        (MmIcons.forSellers, MmTone.ok, 'Pour les vendeurs', 'Argent disponible et retraits demandés', v),
      if (o.count('to_collect') case final v?)
        (
          MmIcons.toCollect,
          MmTone.wait,
          'Reste à encaisser',
          '${o.count('to_collect_orders') ?? 0} commandes livrées, pas encore payées',
          v,
        ),
    ];
    final tasks = <({String key, String label, IconData icon, MmTone tone, String route})>[
      (
        key: 'to_confirm',
        label: 'À confirmer, boutique BurkiBuy',
        icon: MmIcons.orders,
        tone: MmTone.info,
        route: '/admin/commandes?statut=received',
      ),
      (
        key: 'sellers_to_confirm',
        label: 'À confirmer par les boutiques',
        icon: MmIcons.orders,
        tone: MmTone.info,
        route: '/admin/commandes?statut=received',
      ),
      (
        key: 'late_sellers',
        label: 'Boutiques en retard',
        icon: MmIcons.late,
        tone: MmTone.bad,
        route: '/admin/commandes?statut=late',
      ),
      (
        key: 'awaiting_payment',
        label: 'Attendent le paiement',
        icon: MmIcons.toCollect,
        tone: MmTone.wait,
        route: '/admin/commandes?statut=awaiting',
      ),
      (key: 'proofs', label: 'Captures à vérifier', icon: MmIcons.proofs, tone: MmTone.wait, route: '/admin/captures'),
      (
        key: 'payouts_to_send',
        label: 'Retraits à envoyer',
        icon: MmIcons.forSellers,
        tone: MmTone.wait,
        route: '/admin/retraits',
      ),
      (
        key: 'to_prepare',
        label: 'À préparer',
        icon: MmIcons.orders,
        tone: MmTone.info,
        route: '/admin/commandes?statut=approved',
      ),
      (
        key: 'ready',
        label: 'Prêtes',
        icon: Icons.check_circle_outline,
        tone: MmTone.info,
        route: '/admin/commandes?statut=ready',
      ),
      (
        key: 'unassigned',
        label: 'Sans livreur',
        icon: MmIcons.codUpcoming,
        tone: MmTone.bad,
        route: '/admin/livraisons',
      ),
      (
        key: 'my_deliveries',
        label: 'Mes livraisons',
        icon: MmIcons.codUpcoming,
        tone: MmTone.info,
        route: '/admin/livraisons',
      ),
      (
        key: 'low_stock',
        label: 'Stock bas, boutique BurkiBuy',
        icon: MmIcons.lowStock,
        tone: MmTone.wait,
        route: '/admin/catalogue',
      ),
    ].where((t) => (o.count(t.key) ?? 0) > 0).toList();
    final known = [
      'to_confirm',
      'sellers_to_confirm',
      'proofs',
      'to_prepare',
      'low_stock',
    ].any((k) => o.count(k) != null);
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        if (amounts.isNotEmpty)
          Container(
            key: const ValueKey('home-money'),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: MmColors.primary, borderRadius: BorderRadius.circular(16)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 16,
                  runSpacing: 14,
                  children: [
                    for (final (icon, label, value) in amounts)
                      SizedBox(
                        width: (MediaQuery.sizeOf(context).width - 24 - 32 - 16) / 2,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(icon, size: 22, color: MmColors.highlight),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(label, style: const TextStyle(color: Colors.white, fontSize: 12.5)),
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
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                TextButton.icon(
                  key: const ValueKey('home-definitions'),
                  style: TextButton.styleFrom(foregroundColor: Colors.white, padding: EdgeInsets.zero),
                  onPressed: () => context.push(ConsoleDefinitionsPage.route),
                  icon: const Icon(MmIcons.info, size: 18),
                  label: const Text(
                    'Comment ces chiffres sont calculés',
                    style: TextStyle(decoration: TextDecoration.underline, decorationColor: Colors.white),
                  ),
                ),
              ],
            ),
          ),
        if (money.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(top: 10),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            decoration: BoxDecoration(color: MmColors.tile, borderRadius: BorderRadius.circular(16)),
            child: Column(
              children: [
                for (final (i, (icon, tone, label, sub, v)) in money.indexed)
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(
                      border: i == money.length - 1 ? null : const Border(bottom: BorderSide(color: MmColors.border)),
                    ),
                    child: Row(
                      children: [
                        MmToneIcon(icon, tone: tone),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
                              Text(sub, style: const TextStyle(fontSize: 12.5, color: MmColors.inkMuted)),
                            ],
                          ),
                        ),
                        Text(
                          '${mmAmount(v)} F',
                          style: const TextStyle(
                            fontFamily: MmFonts.heading,
                            fontWeight: FontWeight.w700,
                            fontSize: 16,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        if (known) ...[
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
                          MmToneIcon(t.icon, tone: t.tone),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  '${o.count(t.key)}',
                                  style: TextStyle(
                                    fontFamily: MmFonts.heading,
                                    fontSize: 20,
                                    fontWeight: FontWeight.w700,
                                    color: t.tone == MmTone.bad ? MmTone.bad.foreground : MmColors.ink,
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
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
            child: Text(
              tasks.isEmpty ? 'Rien en attente.' : 'Rien d\'autre en attente.',
              key: const ValueKey('home-calm'),
              style: const TextStyle(fontSize: 13, color: MmColors.inkMuted),
            ),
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
                  PeekScope(
                    child: ListTile(
                      title: PeekName(
                        '${r.number} · ${r.customer}',
                        type: PeekType.order,
                        id: r.id,
                        maxLines: mmBigText(context) ? 2 : 1,
                      ),
                      subtitle: Text('${mmAmount(r.totalFcfa)} F'),
                      trailing: StaffStatusBadge(status: r.status),
                      onTap: () => context.push(AdminOrderPage.routeFor(r.id)),
                    ),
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
                      PeekScope(
                        child: ListTile(
                          key: ValueKey('unpaid-${r.id}'),
                          title: PeekName(
                            '${r.number} · ${r.customer}',
                            type: PeekType.order,
                            id: r.id,
                            maxLines: mmBigText(context) ? 2 : 1,
                          ),
                          subtitle: Text(
                            'Reste ${mmAmount(r.balance)} F'
                            '${r.paid > 0 ? ' · payé ${mmAmount(r.paid)}' : ''}',
                          ),
                          trailing: StaffStatusBadge(status: r.status),
                          onTap: () => context.push(AdminOrderPage.routeFor(r.id)),
                        ),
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

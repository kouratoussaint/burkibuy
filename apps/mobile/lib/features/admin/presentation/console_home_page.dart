import 'peek.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/format/date_time.dart';
import '../../../design_system/components/mm_tabs.dart';
import '../../../design_system/components/mm_tone.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../../design_system/tokens.g.dart';
import '../../notifications/presentation/notifications_page.dart' show NotificationBell;
import '../../orders/presentation/admin/admin_order_page.dart';
import '../../orders/presentation/admin/admin_orders_page.dart' show StaffStatusBadge;
import '../../profile/presentation/profile_providers.dart';
import '../data/console_repository.dart';
import '../data/unpaid_orders.dart';
import 'console_definitions_page.dart';
import '../../../core/supabase/providers.dart';

const _unreachable = 'Vérifiez votre connexion. Si le problème continue, il est déjà signalé à l\'équipe technique.';

/// Console · Accueil (lot 3, maquette L3-12) : l'argent des 7 derniers jours en tête, « À traiter » en liste, le plus
/// urgent en haut, puis les commandes à encaisser et les dernières. Seul ce que le rôle permet est affiché.
class ConsoleHomePage extends ConsumerWidget {
  const ConsoleHomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final overview = ref.watch(consoleOverviewProvider);
    final name = ref.watch(profileProvider).value?.firstName;
    return Scaffold(
      backgroundColor: MmColors.background,
      appBar: AppBar(
        backgroundColor: MmColors.primary,
        foregroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        title: Text(name == null ? 'Accueil' : 'Bonjour $name', style: const TextStyle(color: Colors.white)),
        actions: [
          IconButton(
            tooltip: 'Statistiques',
            icon: const Icon(Icons.bar_chart_rounded, color: Colors.white),
            onPressed: () => context.push('/admin/tableau-de-bord'),
          ),
          const NotificationBell(color: Colors.white),
        ],
      ),
      body: RefreshIndicator(
        color: MmColors.primary,
        onRefresh: () {
          ref.invalidate(unpaidOrdersProvider);
          ref.invalidate(consoleHeaderProvider);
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
          _ => _Body(o: overview.value!, returns: ref.watch(consoleHeaderProvider).value?.returnsOpen),
        },
      ),
    );
  }
}

String _s(int n, String one, String many) => n > 1 ? many : one;

typedef ConsoleTask = ({String key, int n, String label, String? hint, IconData icon, MmTone tone, String route});

/// Un sujet par ligne ; le plus urgent en haut, comme sur la console Web.
List<ConsoleTask> consoleTasks(ConsoleOverview o, int? returns) {
  int n(String k) => o.count(k) ?? 0;
  String? money(String k) => n(k) > 0 ? '${mmAmount(n(k))} F' : null;
  final since = o.date('unassigned_since');
  final due = o.date('payouts_due_at');
  final confirm = n('to_confirm') + n('sellers_to_confirm');
  return [
    (
      key: 'unassigned',
      n: n('unassigned'),
      label: _s(n('unassigned'), 'Livraison sans livreur', 'Livraisons sans livreur'),
      hint: since == null ? null : 'Depuis le ${mmDateTime(since)}',
      icon: MmIcons.codUpcoming,
      tone: MmTone.bad,
      route: '/admin/livraisons',
    ),
    (
      key: 'late_sellers',
      n: n('late_sellers'),
      label: _s(n('late_sellers'), 'Boutique en retard', 'Boutiques en retard'),
      hint: 'Commandes sans réponse du vendeur',
      icon: MmIcons.late,
      tone: MmTone.bad,
      route: '/admin/commandes?statut=late',
    ),
    (
      key: 'my_deliveries',
      n: n('my_deliveries'),
      label: _s(n('my_deliveries'), 'Livraison à faire', 'Livraisons à faire'),
      hint: 'Confiées à vous',
      icon: MmIcons.codUpcoming,
      tone: MmTone.info,
      route: '/admin/livraisons',
    ),
    (
      key: 'to_confirm',
      n: confirm,
      label: 'À confirmer',
      hint: '${n('to_confirm')} de BurkiBuy, ${n('sellers_to_confirm')} des boutiques',
      icon: MmIcons.orders,
      tone: MmTone.wait,
      route: '/admin/commandes?statut=received',
    ),
    (
      key: 'proofs',
      n: n('proofs'),
      label: _s(n('proofs'), 'Capture à vérifier', 'Captures à vérifier'),
      hint: money('proofs_fcfa'),
      icon: MmIcons.proofs,
      tone: MmTone.wait,
      route: '/admin/captures',
    ),
    (
      key: 'payouts_to_send',
      n: n('payouts_to_send'),
      label: _s(n('payouts_to_send'), 'Retrait à envoyer', 'Retraits à envoyer'),
      hint: [?money('payouts_fcfa'), if (due != null) 'avant le ${mmDateTime(due)}'].join(', '),
      icon: MmIcons.forSellers,
      tone: MmTone.wait,
      route: '/admin/retraits',
    ),
    (
      key: 'returns',
      n: returns ?? 0,
      label: _s(returns ?? 0, 'Retour à traiter', 'Retours à traiter'),
      hint: null,
      icon: Icons.assignment_return_outlined,
      tone: MmTone.wait,
      route: '/admin/retours',
    ),
    (
      key: 'to_prepare',
      n: n('to_prepare'),
      label: 'À préparer',
      hint: 'Boutique BurkiBuy',
      icon: MmIcons.orders,
      tone: MmTone.info,
      route: '/admin/commandes?statut=approved',
    ),
    (
      key: 'ready',
      n: n('ready'),
      label: _s(n('ready'), 'Commande prête', 'Commandes prêtes'),
      hint: 'À remettre au livreur ou au client',
      icon: Icons.check_circle_outline,
      tone: MmTone.info,
      route: '/admin/commandes?statut=ready',
    ),
    (
      key: 'awaiting_payment',
      n: n('awaiting_payment'),
      label: _s(n('awaiting_payment'), 'Paiement attendu', 'Paiements attendus'),
      hint: 'Le client doit encore payer',
      icon: MmIcons.toCollect,
      tone: MmTone.wait,
      route: '/admin/commandes?statut=awaiting',
    ),
    (
      key: 'low_stock',
      n: n('low_stock'),
      label: _s(n('low_stock'), 'Article en stock bas', 'Articles en stock bas'),
      hint: 'Boutique BurkiBuy',
      icon: MmIcons.lowStock,
      tone: MmTone.wait,
      route: '/admin/catalogue',
    ),
  ].where((t) => t.n > 0).toList();
}

class _Body extends StatelessWidget {
  const _Body({required this.o, this.returns});

  final ConsoleOverview o;
  final int? returns;

  @override
  Widget build(BuildContext context) {
    final tasks = consoleTasks(o, returns);
    final known = [
      'to_confirm',
      'sellers_to_confirm',
      'proofs',
      'to_prepare',
      'low_stock',
      'my_deliveries',
    ].any((k) => o.count(k) != null);
    final now = DateTime.now();
    String when(DateTime d) =>
        d.year == now.year && d.month == now.month && d.day == now.day ? mmTime(d) : mmDateTimeShort(d);
    return ListView(
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        _Header(o: o),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              if (known)
                MmPanel(
                  title: 'À traiter',
                  children: [
                    for (final t in tasks)
                      MmPanelRow(
                        key: ValueKey('task-${t.key}'),
                        leading: MmToneIcon(t.icon, tone: t.tone, size: 40),
                        title: Text(t.label),
                        subtitle: t.hint == null || t.hint!.isEmpty ? null : t.hint,
                        trailing: Text(
                          '${t.n}',
                          style: const TextStyle(
                            fontFamily: MmFonts.heading,
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        pill: const Icon(Icons.chevron_right, color: MmColors.inkMuted),
                        onTap: () => context.push(t.route),
                      ),
                    if (tasks.isEmpty)
                      const Text(
                        'Rien n’attend. Tout est à jour.',
                        key: ValueKey('home-calm'),
                        style: TextStyle(color: MmColors.inkMuted),
                      ),
                  ],
                ),
              const _UnpaidSection(),
              if (o.recent.isNotEmpty)
                MmPanel(
                  title: 'Dernières commandes',
                  trailing: TextButton(onPressed: () => context.push('/admin/commandes'), child: const Text('Toutes')),
                  children: [
                    for (final r in o.recent)
                      PeekScope(
                        child: MmPanelRow(
                          title: PeekName(r.customer, type: PeekType.order, id: r.id, maxLines: 2),
                          subtitle: [?r.shop, when(r.createdAt)].join(', '),
                          trailing: Text(
                            '${mmAmount(r.totalFcfa)} F',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          pill: StaffStatusBadge(status: r.status),
                          onTap: () => context.push(AdminOrderPage.routeFor(r.id)),
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Bandeau vert : encaissé, ventes et part des vendeurs ; sans ce droit, les commandes du jour.
class _Header extends StatelessWidget {
  const _Header({required this.o});

  final ConsoleOverview o;

  @override
  Widget build(BuildContext context) {
    final week = o.count('cashed_week');
    final orders = o.count('orders_today');
    if (week == null && orders == null) return const SizedBox.shrink();
    const line = Color(0x59FFFFFF);
    final figures = [
      if (week != null) ...[
        if (o.count('sales_week') case final v?) ('Ventes,\n7 jours', v),
        if (o.count('for_sellers') case final v?) ('Pour les\nvendeurs', v),
        if (o.count('to_collect') case final v?) ('Reste à\nencaisser', v),
      ],
    ];
    return Container(
      key: const ValueKey('home-money'),
      color: MmColors.primary,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  week == null ? 'Commandes du jour' : 'Encaissé par BurkiBuy, 7 jours',
                  style: const TextStyle(color: Colors.white),
                ),
              ),
              Transform.translate(
                offset: const Offset(12, 0),
                child: IconButton(
                  key: const ValueKey('home-definitions'),
                  tooltip: 'Comment ces chiffres sont calculés',
                  color: Colors.white,
                  icon: const Icon(Icons.help_outline_rounded, size: 21),
                  onPressed: () => context.push(ConsoleDefinitionsPage.route),
                ),
              ),
            ],
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              week == null ? '$orders' : '${mmAmount(week)} F',
              style: const TextStyle(
                color: MmColors.highlight,
                fontFamily: MmFonts.heading,
                fontWeight: FontWeight.w700,
                fontSize: 36,
                height: 1.15,
              ),
            ),
          ),
          if (figures.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(top: 14),
              padding: const EdgeInsets.only(top: 14),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: line)),
              ),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (i, (label, value)) in figures.indexed)
                      Expanded(
                        child: Container(
                          padding: EdgeInsets.only(left: i == 0 ? 0 : 12, right: 8),
                          decoration: i == 0
                              ? null
                              : const BoxDecoration(
                                  border: Border(left: BorderSide(color: line)),
                                ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            spacing: 2,
                            children: [
                              Text(label, style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.3)),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  '${mmAmount(value)} F',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontFamily: MmFonts.heading,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 17,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Commandes pas encore encaissées : déjà remises d'abord (en rouge), les autres seront payées à la livraison. Chaque
/// ligne ouvre la commande pour encaisser. Visible avec « Statistiques financières » ou « Encaisser ».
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
    final shown = _all ? d.items : d.items.take(3).toList();
    return MmPanel(
      key: const ValueKey('home-unpaid'),
      title: 'Pas encore encaissées',
      trailing: d.count == 0
          ? null
          : Text('${mmAmount(d.total)} F', style: const TextStyle(fontWeight: FontWeight.w700)),
      children: [
        if (d.count == 0)
          const Text('Toutes les commandes sont encaissées.', style: TextStyle(color: MmColors.inkMuted)),
        for (final r in shown)
          PeekScope(
            child: MmPanelRow(
              key: ValueKey('unpaid-${r.id}'),
              title: PeekName(r.customer, type: PeekType.order, id: r.id, maxLines: 2),
              subtitle: '${r.number}${r.paid > 0 ? ', payé ${mmAmount(r.paid)} F' : ''}',
              trailing: Text('${mmAmount(r.balance)} F', style: const TextStyle(fontWeight: FontWeight.w700)),
              pill: r.handedOver
                  ? const MmStatusPill(label: 'Pas payée', kind: MmPillKind.bad)
                  : const MmStatusPill(label: 'À la livraison', kind: MmPillKind.info),
              onTap: () => context.push(AdminOrderPage.routeFor(r.id)),
            ),
          ),
        if (d.items.length > 3)
          TextButton(
            key: const ValueKey('unpaid-more'),
            onPressed: () => setState(() => _all = !_all),
            child: Text(_all ? 'Voir moins' : 'Voir les ${d.items.length} commandes'),
          ),
      ],
    );
  }
}

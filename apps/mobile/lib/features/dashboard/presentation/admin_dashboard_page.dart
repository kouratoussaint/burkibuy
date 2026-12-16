import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/components/mm_v2.dart';
import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/tokens.g.dart';
import '../../catalog/data/catalog_repository.dart';
import '../../catalog/presentation/admin/admin_catalog_page.dart';
import '../../orders/presentation/admin/admin_orders_page.dart';
import '../../pricing/data/pricing_repository.dart' show fcfa;
import '../data/dashboard_repository.dart';

final dashboardRepositoryProvider = Provider<DashboardRepository>(
  (ref) => DashboardRepository(ref.watch(supabaseClientProvider)),
);

enum DashboardPeriod {
  today('Aujourd’hui'),
  week('7 jours'),
  month('30 jours'),
  calendarMonth('Ce mois');

  const DashboardPeriod(this.label);
  final String label;

  (DateTime, DateTime) range(DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    return switch (this) {
      DashboardPeriod.today => (today, today),
      DashboardPeriod.week => (today.subtract(const Duration(days: 6)), today),
      DashboardPeriod.month => (today.subtract(const Duration(days: 29)), today),
      DashboardPeriod.calendarMonth => (DateTime(now.year, now.month), today),
    };
  }
}

final dashboardProvider = FutureProvider.autoDispose.family<Dashboard, DashboardPeriod>((ref, period) {
  final (from, to) = period.range(DateTime.now());
  return ref.watch(dashboardRepositoryProvider).load(from, to);
});

String _dm(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';

/// Définitions affichées sous le tableau de bord (mêmes que la migration 20261215380000).
const dashboardDefinitions = <(String, String)>[
  ('Commandes passées', 'commandes créées sur la période, annulées comprises.'),
  ('Remises', 'parmi elles, celles livrées, retirées ou clôturées.'),
  ('Montant commandé', 'total des commandes de la période non annulées.'),
  ('Montant encaissé', 'encaissements non annulés reçus sur la période, quelle que soit la date de la commande.'),
  ('Panier moyen', 'montant commandé divisé par le nombre de commandes non annulées.'),
  ('Reste à encaisser', 'aujourd’hui, pour toutes les commandes non annulées : total moins encaissé.'),
  ('Remis non soldé', 'aujourd’hui, commandes livrées ou retirées pas encore entièrement payées.'),
  ('À traiter', 'aujourd’hui, commandes à chaque étape du parcours boutique.'),
  ('Meilleures ventes', 'quantités des commandes non annulées de la période, par article.'),
  ('Nouveaux clients', 'comptes clients créés sur la période (équipe exclue).'),
  ('Clients acheteurs', 'clients ayant passé au moins une commande non annulée sur la période.'),
  ('Stock en alerte', 'variantes dont le disponible (physique moins réservé) est au seuil ou en dessous.'),
];

/// Administration → Tableau de bord (lot 8.5).
class AdminDashboardPage extends ConsumerStatefulWidget {
  const AdminDashboardPage({super.key});

  static const route = '/admin/tableau-de-bord';

  @override
  ConsumerState<AdminDashboardPage> createState() => _AdminDashboardPageState();
}

class _AdminDashboardPageState extends ConsumerState<AdminDashboardPage> {
  DashboardPeriod _period = DashboardPeriod.week;

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(myPermissionsProvider);
    final allowed = perms.value?.any(const {'stats.read', 'orders.read'}.contains) ?? false;
    if (!allowed) {
      return Scaffold(
        appBar: AppBar(title: const Text('Tableau de bord')),
        body: Padding(
          padding: const EdgeInsets.all(MmSizes.pageGutter),
          child: perms.isLoading
              ? const MmListSkeleton()
              : const MmBanner(
                  kind: MmBannerKind.info,
                  message: 'Cette page demande la permission « Tableaux de bord » ou « Commandes ».',
                ),
        ),
      );
    }
    final data = ref.watch(dashboardProvider(_period));
    return Scaffold(
      appBar: AppBar(title: const Text('Tableau de bord')),
      body: RefreshIndicator(
        color: MmColors.primary,
        onRefresh: () => ref.refresh(dashboardProvider(_period).future),
        child: ListView(
          padding: const EdgeInsets.all(MmSizes.pageGutter),
          children: [
            Wrap(
              spacing: MmSpace.s2,
              runSpacing: MmSpace.s2,
              children: [
                for (final p in DashboardPeriod.values)
                  ChoiceChip(
                    label: Text(p.label),
                    selected: p == _period,
                    showCheckmark: false,
                    selectedColor: MmColors.primary,
                    onSelected: (_) => setState(() => _period = p),
                  ),
              ],
            ),
            const SizedBox(height: MmSpace.s3),
            switch (data) {
              AsyncError(:final error) => MmBanner(
                kind: MmBannerKind.error,
                message: error is CatalogFailure ? error.message : 'Chargement impossible.',
              ),
              AsyncData(:final value) => _Body(value),
              _ => const Padding(
                padding: EdgeInsets.all(MmSpace.s6),
                child: Center(child: CircularProgressIndicator(color: MmColors.primary)),
              ),
            },
          ],
        ),
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body(this.d);

  final Dashboard d;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = text.bodySmall?.copyWith(color: MmColors.inkMuted);
    final period = d.from == d.to ? 'le ${_dm(d.from)}' : 'du ${_dm(d.from)} au ${_dm(d.to)}';
    const handle = <(String, String, String)>[
      ('to_confirm', 'À confirmer', 'received'),
      ('to_prepare', 'À préparer', 'approved'),
      ('ready_for_pickup', 'Prêtes au retrait', 'ready_for_pickup'),
      ('out_for_delivery', 'En livraison', 'out_for_delivery'),
      ('delivery_failed', 'Livraisons échouées', 'delivery_failed'),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MmTile(
          title: 'À traiter maintenant',
          icon: Icons.pending_actions_outlined,
          children: [
            LayoutBuilder(
              builder: (context, box) => Wrap(
                spacing: MmSpace.s2,
                runSpacing: MmSpace.s2,
                children: [
                  for (final (key, label, status) in handle)
                    _Count(
                      width: (box.maxWidth - MmSpace.s2) / 2,
                      key: ValueKey('handle-$key'),
                      label: label,
                      value: d.toHandle[key] ?? 0,
                      onTap: () => context.push(AdminOrdersPage.routeFor(status)),
                    ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: MmSpace.s3),
        MmTile(
          title: 'Sur la période',
          icon: Icons.calendar_month_outlined,
          children: [
            Text(period, style: muted),
            _Group([
              _Line('Commandes passées', '${d.placed}', key: const ValueKey('kpi-placed')),
              _Line('dont annulées', '${d.cancelled}'),
              _Line('dont remises', '${d.handedOver}'),
              if (d.canFinance) ...[
                const Divider(color: MmColors.border, height: MmSpace.s4),
                _Line('Montant commandé', fcfa(d.orderedFcfa!), strong: true, key: const ValueKey('kpi-ordered')),
                _Line('Montant encaissé', fcfa(d.cashedFcfa!), strong: true, key: const ValueKey('kpi-cashed')),
                _Line('Panier moyen', fcfa(d.averageBasketFcfa!)),
              ],
              const Divider(color: MmColors.border, height: MmSpace.s4),
              _Line('Nouveaux clients', '${d.newCustomers}'),
              _Line('Clients acheteurs', '${d.buyers}'),
            ]),
          ],
        ),
        if (d.canFinance) ...[
          const SizedBox(height: MmSpace.s3),
          MmTile(
            title: 'À encaisser aujourd’hui',
            icon: Icons.account_balance_wallet_outlined,
            children: [
              _Group([
                _Line(
                  'Reste à encaisser',
                  fcfa(d.outstandingFcfa!),
                  strong: true,
                  key: const ValueKey('kpi-outstanding'),
                ),
                _Line('dont remis non soldé', fcfa(d.handedOverUnpaidFcfa!)),
              ]),
            ],
          ),
        ],
        if (d.days.length > 1) ...[
          const SizedBox(height: MmSpace.s3),
          MmTile(title: 'Commandes par jour', icon: Icons.bar_chart, children: [_DayBars(d.days)]),
        ],
        const SizedBox(height: MmSpace.s3),
        MmTile(
          title: 'Meilleures ventes',
          icon: Icons.local_fire_department_outlined,
          children: [
            if (d.topProducts.isEmpty) Text('Aucune vente sur la période.', style: muted),
            if (d.topProducts.isNotEmpty)
              _Group([
                for (final (i, t) in d.topProducts.indexed)
                  _Line(
                    '${i + 1}. ${t.name}',
                    '${t.quantity} vendu${t.quantity > 1 ? 's' : ''}${t.amountFcfa == null ? '' : ' · ${fcfa(t.amountFcfa!)}'}',
                  ),
              ]),
          ],
        ),
        if (d.canStock) ...[
          const SizedBox(height: MmSpace.s3),
          MmTile(
            title: 'Stock en alerte (${d.stockAlertCount})',
            icon: Icons.inventory_2_outlined,
            children: [
              if (d.stockAlerts.isEmpty) Text('Aucune variante sous son seuil.', style: muted),
              if (d.stockAlerts.isNotEmpty)
                _Group([
                  for (final a in d.stockAlerts)
                    _Line(
                      [a.productName, if (a.size != null) a.size!, if (a.colorName != null) a.colorName!].join(' · '),
                      a.available < 0
                          ? 'manque ${-a.available}'
                          : a.available == 0
                          ? 'rupture'
                          : '${a.available} (seuil ${a.threshold})',
                      warn: a.available <= 0,
                    ),
                ]),
              if ((d.stockAlertCount ?? 0) > 0)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => context.push(AdminCatalogPage.route),
                    child: const Text('Voir le stock'),
                  ),
                ),
            ],
          ),
        ],
        const SizedBox(height: MmSpace.s3),
        MmTile(
          children: [
            Theme(
              data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: const Text('Définitions des indicateurs'),
                childrenPadding: const EdgeInsets.only(bottom: MmSpace.s2),
                children: [
                  for (final (name, def) in dashboardDefinitions)
                    Padding(
                      padding: const EdgeInsets.only(bottom: MmSpace.s1),
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: '$name : ',
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            TextSpan(text: def),
                          ],
                        ),
                        style: text.bodySmall,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Lignes serrées dans une tuile (la tuile espace chacun de ses enfants).
class _Group extends StatelessWidget {
  const _Group(this.children);

  final List<Widget> children;

  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: children);
}

class _Count extends StatelessWidget {
  const _Count({required this.label, required this.value, required this.onTap, required this.width, super.key});

  final double width;
  final String label;
  final int value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return InkWell(
      borderRadius: BorderRadius.circular(MmRadius.lg),
      onTap: onTap,
      child: Container(
        width: width,
        padding: const EdgeInsets.all(MmSpace.s3),
        decoration: BoxDecoration(
          color: value > 0 ? MmColors.primary.withValues(alpha: 0.10) : MmColors.fieldOnTile,
          borderRadius: BorderRadius.circular(MmRadius.lg),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('$value', style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
            Text(label, style: text.bodySmall),
          ],
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.label, this.value, {this.strong = false, this.warn = false, super.key});

  final String label;
  final String value;
  final bool strong;
  final bool warn;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: Text(label)),
        const SizedBox(width: MmSpace.s2),
        Text(
          value,
          style: TextStyle(fontWeight: strong || warn ? FontWeight.w700 : null, color: warn ? MmColors.error : null),
        ),
      ],
    ),
  );
}

/// Barres des commandes par jour : une seule série, une seule teinte, valeur au toucher.
class _DayBars extends StatelessWidget {
  const _DayBars(this.days);

  final List<DashboardDay> days;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).textTheme.bodySmall?.copyWith(color: MmColors.inkMuted);
    final max = days.fold(0, (m, d) => d.orders > m ? d.orders : m);
    final best = days.where((d) => d.orders == max && max > 0).firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (best != null) Text('Maximum : $max le ${_dm(best.day)}', style: muted),
        const SizedBox(height: MmSpace.s2),
        Container(
          height: 96,
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: MmColors.border)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final d in days)
                Expanded(
                  child: Tooltip(
                    triggerMode: TooltipTriggerMode.tap,
                    message:
                        '${_dm(d.day)} : ${d.orders} commande${d.orders > 1 ? 's' : ''}'
                        '${d.orderedFcfa == null ? '' : ' · ${fcfa(d.orderedFcfa!)} commandés'}'
                        '${d.cashedFcfa == null ? '' : ' · ${fcfa(d.cashedFcfa!)} encaissés'}',
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 1),
                      child: Container(
                        height: d.orders == 0 ? 0 : 4 + 91 * d.orders / max,
                        decoration: const BoxDecoration(
                          color: MmColors.primary,
                          borderRadius: BorderRadius.vertical(top: Radius.circular(4)),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: MmSpace.s1),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(_dm(days.first.day), style: muted),
            Text(_dm(days.last.day), style: muted),
          ],
        ),
      ],
    );
  }
}

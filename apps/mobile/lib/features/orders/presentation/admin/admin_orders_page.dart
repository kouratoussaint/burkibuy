import 'dart:async';

import '../../../../core/format/date_time.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/feedback/feedback.dart';

import '../../../../core/supabase/providers.dart';
import '../../../../design_system/components/mm_banner.dart';
import '../../../../design_system/components/mm_text_field.dart';
import '../../../../design_system/components/mm_tile.dart';
import '../../../../design_system/tokens.g.dart';
import '../../../catalog/data/catalog_repository.dart';
import '../../data/admin_orders_repository.dart';
import '../../data/orders_repository.dart' show Fulfillment, orderStatusLabel;
import 'admin_new_order_page.dart';
import 'admin_order_group_page.dart';
import 'admin_order_page.dart';
import 'console_v3_widgets.dart';
import '../../../../design_system/components/mm_toast.dart';
import '../../../../design_system/components/mm_v2.dart';
import '../../../exports/export_document.dart';
import '../../../exports/export_widgets.dart';
import 'print_pages.dart';
import '../../../../design_system/components/mm_button.dart';

final adminOrdersRepositoryProvider = Provider<AdminOrdersRepository>(
  (ref) => AdminOrdersRepository(ref.watch(supabaseClientProvider)),
);
final adminOrdersProvider = FutureProvider.autoDispose.family<AdminOrderList, ({String? status, String search})>((
  ref,
  f,
) async {
  final l = await ref
      .watch(adminOrdersRepositoryProvider)
      .list(
        status: f.status == lateFilter ? null : (f.status == awaitingFilter ? 'received' : f.status),
        search: f.search,
        late: f.status == lateFilter,
      );
  // Lot C1 : « Attendent le paiement » à part ; « Reçue » garde ce que les boutiques ont à confirmer.
  if (f.status != awaitingFilter && f.status != 'received') return l;
  final waiting = f.status == awaitingFilter;
  return (
    items: [
      for (final o in l.items)
        if (o.awaitingPayment == waiting) o,
    ],
    counts: l.counts,
    late: l.late,
    awaiting: l.awaiting,
  );
});

/// « En retard » : vendeur sans réponse au-delà du délai réglé.
const lateFilter = 'late';

/// « Attendent le paiement » : payées à la commande, pas encore payées ; la boutique ne les voit pas encore.
const awaitingFilter = 'awaiting';

/// Filtres proposés (statuts courants de l'atelier).
const _filters = <String?>[
  null,
  awaitingFilter,
  'received',
  lateFilter,
  'technical_check',
  'human_review',
  'correction_requested',
  'in_production',
  'ready',
  'ready_for_pickup',
  'out_for_delivery',
  'delivered',
  'cancelled',
];

Color staffStatusColor(String s) => switch (s) {
  'cancelled' || 'delivery_failed' || 'returned' => MmColors.error,
  'correction_requested' => MmColors.warning,
  'delivered' || 'collected' || 'closed' || 'ready' || 'ready_for_pickup' => MmColors.success,
  'received' || 'technical_check' || 'human_review' => MmColors.info,
  _ => MmColors.primary,
};

/// Badge de statut (fond teinté, texte foncé lisible).
class StaffStatusBadge extends StatelessWidget {
  const StaffStatusBadge({super.key, required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final color = staffStatusColor(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: MmSpace.s2, vertical: 2),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(999)),
      child: Text(
        staffStatusLabel(status),
        style: Theme.of(context).textTheme.labelMedium?.copyWith(color: MmColors.ink, fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// Liste des commandes (lot 6.7) : recherche (numéro, client, téléphone) et filtre par statut.
class AdminOrdersPage extends ConsumerStatefulWidget {
  const AdminOrdersPage({this.initialStatus, super.key});

  /// Statut présélectionné (lien depuis le tableau de bord : `/admin/commandes?statut=received`).
  final String? initialStatus;

  static const route = '/admin/commandes';
  static String routeFor(String status) => '$route?statut=$status';

  @override
  ConsumerState<AdminOrdersPage> createState() => _AdminOrdersPageState();
}

class _AdminOrdersPageState extends ConsumerState<AdminOrdersPage> {
  final _search = TextEditingController();
  late String? _status = widget.initialStatus;
  String _query = '';

  /// Sélection pour l'impression groupée (P2-C) : appui long sur une commande.
  final _selected = <String>{};

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = text.bodySmall?.copyWith(color: MmColors.inkMuted);
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    if (!perms.contains('orders.read')) {
      return Scaffold(
        appBar: AppBar(title: const Text('Commandes')),
        body: const Padding(
          padding: EdgeInsets.all(MmSizes.pageGutter),
          child: MmBanner(
            kind: MmBannerKind.info,
            message: 'Cette page demande la permission « Consulter les commandes ».',
          ),
        ),
      );
    }
    final filter = (status: _status, search: _query);
    final orders = ref.watch(adminOrdersProvider(filter));
    final counts = orders.value?.counts ?? const <String, int>{};
    final total = counts.values.fold(0, (a, b) => a + b);
    final selecting = _selected.isNotEmpty;
    return Scaffold(
      bottomNavigationBar: selecting
          ? MmActionBar(
              children: [
                MmButton(
                  key: const ValueKey('selection-print'),
                  label: 'Imprimer (${_selected.length})',
                  icon: Icons.print_outlined,
                  onPressed: () async {
                    await showBulkPrintSheet(context, ids: _selected.toList());
                    if (mounted) setState(_selected.clear);
                  },
                ),
              ],
            )
          : null,
      floatingActionButton: !selecting && perms.contains('orders.manage')
          ? FloatingActionButton.extended(
              key: const ValueKey('new-order'),
              backgroundColor: MmColors.primary,
              foregroundColor: MmColors.onPrimary,
              onPressed: () => context.push(AdminNewOrderPage.route),
              icon: const Icon(Icons.add),
              label: const Text('Nouvelle commande'),
            )
          : null,
      appBar: selecting
          ? AppBar(
              leading: IconButton(
                key: const ValueKey('selection-close'),
                icon: const Icon(Icons.close),
                tooltip: 'Annuler la sélection',
                onPressed: () => setState(_selected.clear),
              ),
              title: Text('${_selected.length} sélectionnée${_selected.length > 1 ? 's' : ''}'),
            )
          : AppBar(
              title: const Text('Commandes'),
              actions: [
                IconButton(
                  key: const ValueKey('print-to-prepare'),
                  tooltip: 'Imprimer les commandes à préparer',
                  icon: const Icon(Icons.print_outlined),
                  onPressed: () => showBulkPrintSheet(context, ids: null),
                ),
                ExportAction<AdminOrderRow>(
                  load: () async {
                    final l = await ref.read(adminOrdersProvider(filter).future);
                    return ExportSpec(
                      title: 'Commandes',
                      filename: exportName('commandes'),
                      totals: true,
                      rows: l.items,
                      columns: [
                        ExportColumn('Commande', (o) => o.number, width: 13),
                        ExportColumn('Date', (o) => _d(o.createdAt), width: 11),
                        ExportColumn('Client', (o) => o.customerName ?? '', width: 22),
                        ExportColumn('Vendeur', (o) => o.shopName ?? 'BurkiBuy', width: 18),
                        ExportColumn(
                          'Remise',
                          (o) => o.fulfillment == Fulfillment.delivery
                              ? 'Livraison${o.city != null ? ' · ${o.city}' : ''}'
                              : 'Retrait',
                          width: 20,
                        ),
                        ExportColumn('Étape', (o) => orderStatusLabel(o.status), width: 16),
                        ExportColumn('Articles', (o) => o.articles, width: 9),
                        ExportColumn('Total (FCFA)', (o) => o.totalFcfa, money: true),
                        ExportColumn('Payé (FCFA)', (o) => o.paidFcfa, money: true),
                        ExportColumn(
                          'Reste (FCFA)',
                          (o) => (o.totalFcfa - o.paidFcfa).clamp(0, o.totalFcfa),
                          money: true,
                        ),
                      ],
                    );
                  },
                ),
              ],
            ),
      body: RefreshIndicator(
        color: MmColors.primary,
        onRefresh: () => ref.refresh(adminOrdersProvider(filter).future),
        child: ListView(
          padding: const EdgeInsets.all(MmSizes.pageGutter),
          children: [
            MmTextField(
              label: 'Rechercher une commande…',
              hint: 'Numéro, client ou téléphone',
              controller: _search,
              icon: Icons.search,
              textInputAction: TextInputAction.search,
              onSubmitted: (v) => setState(() => _query = v.trim()),
            ),
            const SizedBox(height: MmSpace.s3),
            Row(
              children: [
                OrderCounter(
                  label: 'À confirmer',
                  value: (counts['received'] ?? 0) - (orders.value?.awaiting ?? 0),
                  icon: Icons.mark_email_unread_outlined,
                  color: MmColors.primary,
                ),
                const SizedBox(width: 8),
                OrderCounter(
                  label: 'Captures',
                  value: orders.value?.items.where((o) => o.proofPending).length ?? 0,
                  icon: Icons.receipt_long_outlined,
                  color: const Color(0xFF1D4ED8),
                ),
                const SizedBox(width: 8),
                OrderCounter(
                  label: 'À préparer',
                  value: (counts['approved'] ?? 0) + (counts['production_preparation'] ?? 0),
                  icon: Icons.inventory_2_outlined,
                  color: const Color(0xFF047857),
                ),
              ],
            ),
            const SizedBox(height: MmSpace.s3),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final s in _filters)
                    Padding(
                      padding: const EdgeInsets.only(right: MmSpace.s2),
                      child: ChoiceChip(
                        label: Text(switch (s) {
                          null => 'Toutes ($total)',
                          lateFilter => 'En retard (${orders.value?.late ?? 0})',
                          awaitingFilter => 'Attendent le paiement (${orders.value?.awaiting ?? 0})',
                          'received' => 'Reçue (${(counts['received'] ?? 0) - (orders.value?.awaiting ?? 0)})',
                          _ => '${staffStatusLabel(s)} (${counts[s] ?? 0})',
                        }),
                        selected: _status == s,
                        onSelected: (_) => setState(() => _status = s),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: MmSpace.s3),
            switch (orders) {
              AsyncError(:final error) => MmErrorState(
                what: 'les commandes',
                message: error is CatalogFailure
                    ? error.message
                    : 'Vérifiez votre connexion. Si le problème continue, il est déjà signalé à l\'équipe technique.',
                offline: mmIsOffline(error),
                onRetry: () => ref.invalidate(adminOrdersProvider(filter)),
              ),
              AsyncData(:final value) when value.items.isEmpty => MmTile(
                children: [Text('Aucune commande.', style: text.bodyMedium)],
              ),
              AsyncData(:final value) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!selecting && perms.contains('orders.manage') && value.items.any((o) => o.status == 'received'))
                    Padding(
                      padding: const EdgeInsets.only(bottom: MmSpace.s2),
                      child: Row(
                        children: [
                          const Icon(Icons.swipe_right_alt, size: 18, color: MmColors.inkMuted),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text('Glissez une commande reçue vers la droite pour la confirmer.', style: muted),
                          ),
                        ],
                      ),
                    ),
                  for (final o in value.items) ...[
                    _SwipeToConfirm(
                      enabled: !selecting && perms.contains('orders.manage') && o.status == 'received',
                      onConfirm: () async {
                        try {
                          await ref
                              .read(adminOrdersRepositoryProvider)
                              .transition(o.id, from: 'received', to: 'approved');
                          ref.read(feedbackProvider).fire(MmSound.ok, MmHaptic.success);
                          if (context.mounted) {
                            MmToast.show(context, 'Commande ${o.number} confirmée.', kind: MmBannerKind.success);
                          }
                        } catch (e) {
                          if (context.mounted) {
                            MmToast.show(
                              context,
                              mmErrorMessage(e, 'Confirmation impossible.'),
                              kind: MmBannerKind.error,
                            );
                          }
                        }
                        ref.invalidate(adminOrdersProvider);
                      },
                      key: ValueKey('swipe-${o.id}'),
                      child: InkWell(
                        key: ValueKey('admin-order-${o.id}'),
                        borderRadius: BorderRadius.circular(16),
                        onLongPress: () => setState(() => _toggle(o.id)),
                        onTap: () async {
                          if (selecting) return setState(() => _toggle(o.id));
                          // Vente d'un vendeur : d'abord toute la commande, avec les actions sur son retard.
                          await context.push(
                            o.shopName == null && o.parts == 1
                                ? AdminOrderPage.routeFor(o.id)
                                : AdminOrderGroupPage.routeFor(o.id),
                          );
                          ref.invalidate(adminOrdersProvider);
                        },
                        child: _selected.contains(o.id)
                            ? DecoratedBox(
                                key: ValueKey('selected-${o.id}'),
                                position: DecorationPosition.foreground,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(color: MmColors.primary, width: 2),
                                ),
                                child: Stack(
                                  children: [
                                    OrderRowCard(order: o, timeLabel: _date(o.createdAt)),
                                    const Positioned(
                                      top: 8,
                                      right: 8,
                                      child: Icon(Icons.check_circle, color: MmColors.primary, size: 22),
                                    ),
                                  ],
                                ),
                              )
                            : OrderRowCard(order: o, timeLabel: _date(o.createdAt)),
                      ),
                    ),
                    const SizedBox(height: MmSpace.s2),
                  ],
                ],
              ),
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

  void _toggle(String id) => _selected.contains(id) ? _selected.remove(id) : _selected.add(id);

  static String _date(DateTime d) => mmDateTime(d);
}

/// Glisser vers la droite pour confirmer une commande reçue (lot 10.6) ; la ligne reste en place et la liste se
/// recharge.
class _SwipeToConfirm extends ConsumerStatefulWidget {
  const _SwipeToConfirm({super.key, required this.enabled, required this.onConfirm, required this.child});

  final bool enabled;
  final Future<void> Function() onConfirm;
  final Widget child;

  @override
  ConsumerState<_SwipeToConfirm> createState() => _SwipeToConfirmState();
}

class _SwipeToConfirmState extends ConsumerState<_SwipeToConfirm> {
  /// Crans franchis pendant le glissement : un « tic » par cran, une vibration au seuil (D109).
  int _step = 0;
  bool _armed = false;

  void _onUpdate(DismissUpdateDetails d) {
    final step = (d.progress * 8).floor().clamp(0, 4);
    final fx = ref.read(feedbackProvider);
    if (step > _step) unawaited(fx.play(MmSound.tick));
    _step = step;
    if (d.reached && !_armed) unawaited(fx.haptic(MmHaptic.light));
    _armed = d.reached;
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return Dismissible(
      key: widget.key!,
      direction: DismissDirection.startToEnd,
      onUpdate: _onUpdate,
      confirmDismiss: (_) async {
        _step = 0;
        _armed = false;
        await widget.onConfirm();
        return false;
      },
      background: Container(
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        decoration: BoxDecoration(color: MmColors.success, borderRadius: BorderRadius.circular(16)),
        child: const Row(
          children: [
            Icon(Icons.check, color: MmColors.onPrimary),
            SizedBox(width: 8),
            Text(
              'Confirmer',
              style: TextStyle(fontWeight: FontWeight.w700, color: MmColors.onPrimary),
            ),
          ],
        ),
      ),
      child: widget.child,
    );
  }
}

String _d(DateTime? d) =>
    d == null ? '' : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

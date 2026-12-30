import 'dart:async';

import '../../../../core/format/date_time.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/feedback/feedback.dart';

import '../../../../core/supabase/providers.dart';
import '../../../../design_system/components/mm_lists.dart';
import '../../../../design_system/components/mm_pinned_search.dart';
import '../../../shops/presentation/shop_widgets.dart' show ShopLogo;
import '../order_detail_page.dart' show externalLinkLauncherProvider;
import '../order_parts.dart' show mmF;
import '../../../../design_system/components/mm_banner.dart';
import '../../../../design_system/components/mm_tile.dart';
import '../../../../design_system/tokens.g.dart';
import '../../../catalog/data/catalog_repository.dart';
import '../../data/admin_orders_repository.dart';
import '../../data/orders_repository.dart' show Fulfillment, orderStatusLabel;
import 'admin_new_order_page.dart';
import 'admin_order_group_page.dart';
import 'admin_order_page.dart';
import '../../../../design_system/components/mm_toast.dart';
import '../../../../design_system/components/mm_v2.dart';
import '../../../exports/export_document.dart';
import '../../../exports/export_widgets.dart';
import 'print_pages.dart';

final adminOrdersRepositoryProvider = Provider<AdminOrdersRepository>(
  (ref) => AdminOrdersRepository(ref.watch(supabaseClientProvider)),
);

/// Étape, recherche et période (jours en arrière ; null : tout).
typedef OrderQuery = ({String? status, String search, int? days});

final adminOrdersProvider = FutureProvider.autoDispose.family<AdminOrderList, OrderQuery>((ref, f) async {
  final l = await ref
      .watch(adminOrdersRepositoryProvider)
      .list(
        status: f.status == lateFilter || f.status == proofsFilter
            ? null
            : (f.status == awaitingFilter ? 'received' : f.status),
        search: f.search,
        late: f.status == lateFilter,
        from: f.days == null ? null : DateTime.now().subtract(Duration(days: f.days! - 1)),
      );
  if (f.status == proofsFilter) {
    return (
      items: [
        for (final o in l.items)
          if (o.proofPending) o,
      ],
      counts: l.counts,
      late: l.late,
      awaiting: l.awaiting,
    );
  }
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

/// « Captures » : une capture de paiement attend d'être vérifiée.
const proofsFilter = 'proofs';

/// Étapes proposées ; une étape vide de l'ancien atelier ne prend pas de place.
const _filters = <String?>[
  null,
  'received',
  awaitingFilter,
  lateFilter,
  proofsFilter,
  'approved',
  'production_preparation',
  'ready',
  'ready_for_pickup',
  'out_for_delivery',
  'delivered',
  'cancelled',
];

/// Teinte de l'étape, comme sur la console Web : ambre en attente, bleu en cours, vert prêt ou remis, rouge problème.
MmPillKind staffStatusKind(String s) => switch (s) {
  'received' || 'correction_requested' || 'delivery_failed' => MmPillKind.warn,
  'cancelled' || 'returned' => MmPillKind.bad,
  'ready' || 'ready_for_pickup' || 'delivered' || 'collected' || 'closed' => MmPillKind.ok,
  _ => MmPillKind.info,
};

/// Étape d'une commande, dans la pastille commune.
class StaffStatusBadge extends StatelessWidget {
  const StaffStatusBadge({super.key, required this.status});

  final String status;

  @override
  Widget build(BuildContext context) => MmStatusPill(label: staffStatusLabel(status), kind: staffStatusKind(status));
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

  /// Lot 2 : regrouper, trier, filtrer ; sélection par appui long ou « Sélectionner ».
  MmOrganized _organized = const {};
  bool _selecting = false;
  bool _busy = false;
  final _selected = <String>{};
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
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
    final days = int.tryParse(_organized.one('days', ''));
    final filter = (status: _status, search: _query, days: days);
    final orders = ref.watch(adminOrdersProvider(filter));
    final counts = orders.value?.counts ?? const <String, int>{};
    final total = counts.values.fold(0, (a, b) => a + b);
    final all = orders.value?.items ?? const <AdminOrderRow>[];
    final rows = _arrange(all, _organized);
    final picked = [
      for (final o in rows)
        if (_selected.contains(o.id)) o,
    ];
    final canManage = perms.contains('orders.manage');
    final group = _organized.one('group', 'shop');
    final filters = ['days', 'city', 'pay', 'shop'].where((k) => _organized[k]?.isNotEmpty ?? false).length;
    Widget line(AdminOrderRow o) => _line(o, canManage);
    return PopScope(
      // Retour quitte d'abord la sélection.
      canPop: !_selecting,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _close();
      },
      child: Scaffold(
        bottomNavigationBar: _selecting && picked.isNotEmpty
            ? MmSelectionBar(actions: _actions(picked, canManage), busy: _busy)
            : null,
        floatingActionButton: !_selecting && canManage
            ? FloatingActionButton.extended(
                key: const ValueKey('new-order'),
                backgroundColor: MmColors.primary,
                foregroundColor: MmColors.onPrimary,
                onPressed: () => context.push(AdminNewOrderPage.route),
                icon: const Icon(Icons.add),
                label: const Text('Nouvelle commande'),
              )
            : null,
        appBar: _selecting
            ? mmSelectionAppBar(
                title: _summary(picked),
                onClose: _close,
                onAll: () => setState(
                  () => picked.length == rows.length ? _selected.clear() : _selected.addAll(rows.map((o) => o.id)),
                ),
              )
            : AppBar(
                title: const Text('Commandes'),
                actions: [
                  IconButton(
                    key: const ValueKey('select'),
                    tooltip: 'Sélectionner',
                    icon: const Icon(Icons.checklist),
                    onPressed: rows.isEmpty ? null : () => setState(() => _selecting = true),
                  ),
                  PopupMenuButton<VoidCallback>(
                    key: const ValueKey('orders-more'),
                    tooltip: 'Autres actions',
                    icon: const Icon(Icons.more_horiz),
                    onSelected: (run) => run(),
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        key: const ValueKey('print-to-prepare'),
                        value: () => showBulkPrintSheet(context, ids: null),
                        child: const ListTile(
                          leading: Icon(Icons.print_outlined),
                          title: Text('Imprimer les commandes à préparer'),
                        ),
                      ),
                      PopupMenuItem(
                        key: const ValueKey('export-orders'),
                        value: () => showExportSheet(context, () async => _spec(rows)),
                        child: const ListTile(
                          leading: Icon(Icons.file_download_outlined),
                          title: Text('Exporter la liste'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
        body: MmPinnedSearch(
          search: MmSearchRow(
            field: TextField(
              key: const ValueKey('orders-search'),
              controller: _search,
              textInputAction: TextInputAction.search,
              decoration: const InputDecoration(hintText: 'Numéro, client, téléphone', prefixIcon: Icon(Icons.search)),
              onSubmitted: (v) {
                _debounce?.cancel();
                setState(() => _query = v.trim());
              },
              onChanged: (v) {
                _debounce?.cancel();
                _debounce = Timer(const Duration(milliseconds: 450), () => setState(() => _query = v.trim()));
              },
            ),
            organize: MmOrganizeButton(filters: filters, onPressed: () => _organize(all)),
          ),
          child: RefreshIndicator(
            color: MmColors.primary,
            onRefresh: () => ref.refresh(adminOrdersProvider(filter).future),
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                MmSizes.pageGutter,
                12,
                MmSizes.pageGutter,
                canManage && !_selecting ? 88 : 16,
              ),
              children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final s in _filters)
                        if (_count(s, counts, orders.value, total) case final n
                            when n > 0 || s == null || s == 'received' || s == _status || s == awaitingFilter)
                          Padding(
                            padding: const EdgeInsets.only(right: MmSpace.s2),
                            child: ChoiceChip(
                              key: ValueKey('orders-tab-${s ?? 'all'}'),
                              label: Text(
                                '${switch (s) {
                                  null => 'Toutes',
                                  lateFilter => 'En retard',
                                  proofsFilter => 'Captures',
                                  awaitingFilter => 'Attendent le paiement',
                                  'received' => 'À confirmer',
                                  _ => staffStatusLabel(s),
                                }} $n',
                              ),
                              selected: _status == s,
                              onSelected: (_) => setState(() => _status = s),
                            ),
                          ),
                    ],
                  ),
                ),
                const SizedBox(height: MmSpace.s3),
                switch (orders) {
                  AsyncValue(hasValue: true) when rows.isEmpty => MmTile(
                    children: [Text('Aucune commande.', style: text.bodyMedium)],
                  ),
                  AsyncValue(hasValue: true) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!_selecting && canManage && rows.any((o) => o.status == 'received' && !o.awaitingPayment))
                        Padding(
                          padding: const EdgeInsets.only(bottom: MmSpace.s2),
                          child: Row(
                            children: [
                              const Icon(Icons.swipe_right_alt, size: 18, color: MmColors.inkMuted),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  'Glissez une commande reçue vers la droite pour la confirmer.',
                                  style: muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (group == 'none')
                        Material(
                          color: MmColors.tile,
                          borderRadius: BorderRadius.circular(14),
                          clipBehavior: Clip.antiAlias,
                          child: Column(
                            children: [
                              for (final (i, o) in rows.indexed) ...[
                                if (i > 0) const Divider(height: 1, color: MmColors.border),
                                line(o),
                              ],
                            ],
                          ),
                        )
                      else
                        MmGroupedList<AdminOrderRow>(
                          groups: mmGroupRows(rows, _groupBy(group)),
                          expandAll: _selecting || _query.isNotEmpty || filters > 0,
                          detail: (g) => _summary(g.rows),
                          leading: group == 'shop'
                              ? (g) => ShopLogo(name: g.label, path: g.rows.first.shopLogo, size: 36)
                              : null,
                          waiting: (g) => g.rows.where((o) => o.status == 'received' && !o.awaitingPayment).length,
                          waitingLabel: 'à confirmer',
                          row: line,
                        ),
                    ],
                  ),
                  AsyncError(:final error) => MmErrorState(
                    what: 'les commandes',
                    message: error is CatalogFailure ? error.message : 'Vérifiez votre connexion. Si le problème continue, il est déjà signalé à l\'équipe technique.',
                    offline: mmIsOffline(error),
                    onRetry: () => ref.invalidate(adminOrdersProvider(filter)),
                  ),
                  _ => const Padding(
                    padding: EdgeInsets.all(MmSpace.s6),
                    child: Center(child: CircularProgressIndicator(color: MmColors.primary)),
                  ),
                },
              ],
            ),
          ),
        ),
      ),
    );
  }

  static int _count(String? s, Map<String, int> counts, AdminOrderList? l, int total) => switch (s) {
    null => total,
    lateFilter => l?.late ?? 0,
    awaitingFilter => l?.awaiting ?? 0,
    proofsFilter => l?.items.where((o) => o.proofPending).length ?? 0,
    'received' => (counts['received'] ?? 0) - (l?.awaiting ?? 0),
    _ => counts[s] ?? 0,
  };

  static String _plural(int n) => '$n commande${n > 1 ? 's' : ''}';

  static String _summary(List<AdminOrderRow> rows) =>
      '${_plural(rows.length)}, ${mmF(rows.fold(0, (a, o) => a + o.totalFcfa))}';

  static String _shopKey(AdminOrderRow o) => o.shopId ?? o.shopName ?? 'burkibuy';
  static String _payKey(AdminOrderRow o) => o.paidFcfa >= o.dueFcfa ? 'paid' : 'due';

  static ({String id, String label}) Function(AdminOrderRow) _groupBy(String group) => switch (group) {
    'step' => (o) => (id: o.status, label: staffStatusLabel(o.status)),
    'city' => (o) => (id: o.city ?? '', label: o.city ?? 'Retrait en boutique'),
    'day' => (o) => mmDayGroup(o.createdAt),
    _ => (o) => (id: _shopKey(o), label: o.shopName ?? 'BurkiBuy'),
  };

  static List<AdminOrderRow> _arrange(List<AdminOrderRow> all, MmOrganized v) {
    final rows = [
      for (final o in all)
        if (v.keeps('city', o.city ?? '') && v.keeps('pay', _payKey(o)) && v.keeps('shop', _shopKey(o))) o,
    ];
    switch (v.one('sort', 'recent')) {
      case 'old':
        rows.sort((a, b) => a.createdAt.compareTo(b.createdAt));
      case 'amount':
        rows.sort((a, b) => b.totalFcfa.compareTo(a.totalFcfa));
      case 'customer':
        rows.sort((a, b) => (a.customerName ?? '~').toLowerCase().compareTo((b.customerName ?? '~').toLowerCase()));
    }
    return rows;
  }

  Future<void> _organize(List<AdminOrderRow> all) async {
    final cities = {for (final o in all) ?o.city}.toList()..sort();
    final shops = {for (final o in all) _shopKey(o): o.shopName ?? 'BurkiBuy'};
    final before = _organized;
    final v = await showMmOrganize(
      context,
      sections: [
        const MmOrganizeSection('group', 'Regrouper par', [
          ('shop', 'Boutique'),
          ('step', 'Étape'),
          ('city', 'Ville'),
          ('day', 'Jour'),
          ('none', 'Aucun'),
        ]),
        const MmOrganizeSection('sort', 'Trier', [
          ('recent', 'Plus récentes'),
          ('old', 'Plus anciennes'),
          ('amount', 'Montant'),
          ('customer', 'Client'),
        ]),
        const MmOrganizeSection('days', 'Date', [
          ('', 'Toutes'),
          ('1', 'Aujourd\'hui'),
          ('7', '7 jours'),
          ('30', '30 jours'),
        ]),
        MmOrganizeSection('shop', 'Boutique', [for (final e in shops.entries) (e.key, e.value)], multiple: true),
        MmOrganizeSection('city', 'Ville', [for (final c in cities) (c, c)], multiple: true),
        const MmOrganizeSection('pay', 'Paiement', [('paid', 'Payée'), ('due', 'Reste à payer')], multiple: true),
      ],
      value: {
        'group': {'shop'},
        'sort': {'recent'},
        'days': {''},
        ...before,
      },
      // Une autre période se relit sur le serveur : son nombre n'est pas encore connu.
      result: (v) =>
          v.one('days', '') != before.one('days', '') ? 'Voir la liste' : 'Voir ${_plural(_arrange(all, v).length)}',
    );
    if (v == null || !mounted) return;
    if (v.one('days', '').isEmpty) v.remove('days');
    setState(() => _organized = v);
  }

  static ExportSpec<AdminOrderRow> _spec(List<AdminOrderRow> rows) => ExportSpec(
    title: 'Commandes',
    filename: exportName('commandes'),
    totals: true,
    rows: rows,
    columns: [
      ExportColumn('Commande', (o) => o.number, width: 13),
      ExportColumn('Date', (o) => mmDateTime(o.createdAt), width: 17),
      ExportColumn('Client', (o) => o.customerName ?? '', width: 22),
      ExportColumn('Vendeur', (o) => o.shopName ?? 'BurkiBuy', width: 18),
      ExportColumn(
        'Remise',
        (o) => o.fulfillment == Fulfillment.delivery ? 'Livraison${o.city != null ? ', ${o.city}' : ''}' : 'Retrait',
        width: 20,
      ),
      ExportColumn('Étape', (o) => orderStatusLabel(o.status), width: 16),
      ExportColumn('Articles', (o) => o.articles, width: 9),
      ExportColumn('Total (FCFA)', (o) => o.totalFcfa, money: true),
      ExportColumn('Payé (FCFA)', (o) => o.paidFcfa, money: true),
      ExportColumn('Reste (FCFA)', (o) => (o.dueFcfa - o.paidFcfa).clamp(0, o.dueFcfa), money: true),
    ],
  );

  List<MmBarAction> _actions(List<AdminOrderRow> picked, bool canManage) {
    final toConfirm = [
      for (final o in picked)
        if (o.status == 'received' && !o.awaitingPayment) o,
    ];
    final phone = picked.length == 1 ? picked.single.phone?.replaceAll(RegExp(r'\D'), '') : null;
    return [
      if (canManage && toConfirm.isNotEmpty)
        MmBarAction('confirm', Icons.check, 'Confirmer', () => _confirm(toConfirm), color: MmColors.primary),
      MmBarAction('print', Icons.print_outlined, 'Imprimer', () async {
        await showBulkPrintSheet(context, ids: [for (final o in picked) o.id]);
        if (mounted) _close();
      }),
      MmBarAction(
        'export',
        Icons.file_download_outlined,
        'Exporter',
        () => showExportSheet(context, () async => _spec(picked)),
      ),
      MmBarAction('copy', Icons.content_copy, 'Copier', () => copyRows(context, _spec(picked))),
      if (phone != null && phone.isNotEmpty)
        MmBarAction(
          'chat',
          Icons.chat_outlined,
          'Écrire',
          () => ref.read(externalLinkLauncherProvider)(Uri.parse('https://wa.me/$phone')),
          color: MmColors.primary,
        ),
    ];
  }

  Future<void> _confirm(List<AdminOrderRow> list) async {
    setState(() => _busy = true);
    var done = 0;
    Object? failure;
    for (final o in list) {
      try {
        await ref.read(adminOrdersRepositoryProvider).transition(o.id, from: 'received', to: 'approved');
        done++;
      } catch (e) {
        // Déjà traitée par un autre membre de l'équipe : les suivantes continuent.
        failure = e;
      }
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (done > 0) ref.read(feedbackProvider).fire(MmSound.ok, MmHaptic.success);
    MmToast.show(
      context,
      done == 0
          ? mmErrorMessage(failure!, 'Confirmation impossible.')
          : '$done commande${done > 1 ? 's' : ''} confirmée${done > 1 ? 's' : ''}.',
      kind: done == 0 ? MmBannerKind.error : MmBannerKind.success,
    );
    _close();
    ref.invalidate(adminOrdersProvider);
  }

  void _close() => setState(() {
    _selecting = false;
    _selected.clear();
  });

  Widget _line(AdminOrderRow o, bool canManage) => _SwipeToConfirm(
    key: ValueKey('swipe-${o.id}'),
    enabled: !_selecting && canManage && o.status == 'received' && !o.awaitingPayment,
    onConfirm: () async {
      try {
        await ref.read(adminOrdersRepositoryProvider).transition(o.id, from: 'received', to: 'approved');
        ref.read(feedbackProvider).fire(MmSound.ok, MmHaptic.success);
        if (mounted) MmToast.show(context, 'Commande ${o.number} confirmée.', kind: MmBannerKind.success);
      } catch (e) {
        if (mounted) MmToast.show(context, mmErrorMessage(e, 'Confirmation impossible.'), kind: MmBannerKind.error);
      }
      ref.invalidate(adminOrdersProvider);
    },
    child: OrderLine(
      order: o,
      selecting: _selecting,
      selected: _selected.contains(o.id),
      onLongPress: () => setState(() {
        _selecting = true;
        _toggle(o.id);
      }),
      onTap: () async {
        if (_selecting) return setState(() => _toggle(o.id));
        // Vente d'un vendeur : d'abord toute la commande, avec les actions sur son retard.
        await context.push(
          o.shopName == null && o.parts == 1 ? AdminOrderPage.routeFor(o.id) : AdminOrderGroupPage.routeFor(o.id),
        );
        ref.invalidate(adminOrdersProvider);
      },
    ),
  );

  void _toggle(String id) => _selected.contains(id) ? _selected.remove(id) : _selected.add(id);
}

/// Une commande sur deux lignes (maquette L2-7) : numéro et heure, client et ville, montant et étape.
class OrderLine extends StatelessWidget {
  const OrderLine({
    super.key,
    required this.order,
    required this.onTap,
    required this.onLongPress,
    this.selecting = false,
    this.selected = false,
  });

  final AdminOrderRow order;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final bool selecting;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final o = order;
    const muted = TextStyle(fontSize: 13, color: MmColors.inkMuted);
    final notes = [
      if (o.awaitingPayment) 'Attend le paiement du client',
      if (o.late) 'En retard',
      if (o.proofPending) 'Capture à vérifier',
      if (o.pendingChange) 'Demande de modification en attente',
    ];
    return Material(
      color: selected ? MmColors.iconTint : MmColors.tile,
      child: Semantics(
        checked: selecting ? selected : null,
        child: InkWell(
          key: ValueKey('admin-order-${o.id}'),
          onTap: onTap,
          onLongPress: onLongPress,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                if (selecting) ...[MmPick(on: selected), const SizedBox(width: 10)],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(o.number, style: const TextStyle(fontWeight: FontWeight.w700)),
                          ),
                          const SizedBox(width: 6),
                          Text(mmDateTimeShort(o.createdAt), style: muted),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(o.customerName ?? 'Client sans nom'),
                      Text(
                        o.fulfillment == Fulfillment.delivery ? (o.city ?? 'Livraison') : 'Retrait sur place',
                        style: muted,
                      ),
                      for (final n in notes)
                        Text(
                          n,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: n == 'En retard' ? mmDanger : mmAmber,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(mmF(o.totalFcfa), style: const TextStyle(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 6),
                    StaffStatusBadge(status: o.status),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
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
        color: MmColors.success,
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

import '../../admin/presentation/peek.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/format/date_time.dart';
import '../../../design_system/components/mm_pinned_search.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../../design_system/tokens.g.dart';
import '../../catalog/data/catalog_repository.dart' show CatalogFailure;
import '../../catalog/domain/shop_models.dart' show foldText;
import '../../orders/data/orders_repository.dart' show Fulfillment;
import '../../orders/presentation/order_parts.dart';
import '../admin/market_widgets.dart' show MarketChip;
import '../seller_orders.dart';
import '../shops.dart';
import 'seller_order_page.dart';

/// Commandes de ma boutique (maquette V2-A-Commandes) : toutes par défaut, à faire en premier.
class SellerOrdersPage extends ConsumerStatefulWidget {
  const SellerOrdersPage({super.key, this.initial});

  static const route = '/ma-boutique/commandes';
  static String routeFor(SellerTab tab) => '$route?etape=${tab.db}';

  final String? initial;

  @override
  ConsumerState<SellerOrdersPage> createState() => _SellerOrdersPageState();
}

class _SellerOrdersPageState extends ConsumerState<SellerOrdersPage> {
  late SellerTab _tab = widget.initial == null ? SellerTab.all : SellerTab.parse(widget.initial);

  String _search = '';
  String? _busy;

  @override
  Widget build(BuildContext context) {
    final orders = ref.watch(sellerOrdersProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Commandes')),
      body: switch (orders) {
        AsyncValue(value: final o?) => MmPinnedSearch(
          search: TextField(
            key: const ValueKey('orders-search'),
            decoration: const InputDecoration(hintText: 'Numéro, client ou article', prefixIcon: Icon(Icons.search)),
            textInputAction: TextInputAction.search,
            onChanged: (v) => setState(() => _search = v.trim()),
          ),
          child: RefreshIndicator(
            color: MmColors.primary,
            onRefresh: () => ref.refresh(sellerOrdersProvider.future).then((_) {}, onError: (_) {}),
            child: ListView(padding: const EdgeInsets.all(MmSizes.pageGutter), children: _content(o)),
          ),
        ),
        AsyncError(:final error) => MmErrorState(
          message: mmErrorMessage(error, 'Chargement impossible.'),
          offline: mmIsOffline(error),
          onRetry: () => ref.invalidate(sellerOrdersProvider),
        ),
        _ => const MmListSkeleton(rows: 4),
      },
    );
  }

  List<Widget> _content(SellerOrders o) {
    final q = foldText(_search);
    final shown = o.items
        .where((x) => _tab == SellerTab.all || x.tab == _tab)
        .where((x) => q.isEmpty || foldText('${x.number} ${x.customer} ${x.city ?? ''} ${x.summary}').contains(q))
        .toList();
    return [
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          spacing: 8,
          children: [
            for (final t in SellerTab.values)
              MarketChip(
                key: ValueKey('tab-${t.db}'),
                label: '${t.label} ${o.count(t)}',
                selected: _tab == t,
                onSelected: () => setState(() => _tab = t),
              ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      if ((_tab == SellerTab.toConfirm || _tab == SellerTab.all) && o.count(SellerTab.toConfirm) > 0) ...[
        PartNotice(
          icon: Icons.schedule,
          text: 'BurkiBuy est prévenu si une commande attend plus de ${o.alertHours} h.',
          kind: MmPillKind.warn,
        ),
        const SizedBox(height: 12),
      ],
      if (shown.isEmpty)
        MmEmptyState(
          icon: Icons.inventory_2_outlined,
          title: q.isNotEmpty
              ? 'Aucune commande trouvée'
              : switch (_tab) {
                  SellerTab.all => 'Aucune commande pour le moment',
                  SellerTab.toConfirm => 'Aucune commande à confirmer',
                  SellerTab.toPrepare => 'Rien à préparer',
                  SellerTab.toDeliver => 'Rien à livrer',
                  SellerTab.done => 'Aucune commande terminée',
                },
        ),
      for (final x in shown)
        _Card(order: x, busy: _busy == x.id, onTap: () => _open(x), onStep: _busy == null ? (a) => _step(x, a) : null),
      if (shown.isNotEmpty)
        const Text(
          'À faire en premier, puis les plus récentes. Montants des articles, sans la livraison.',
          style: TextStyle(fontSize: 13, color: MmColors.inkMuted),
        ),
    ];
  }

  Future<void> _step(SellerOrderRow o, String action) async {
    // À la remise, le vendeur indique comment le client a payé : cela se fait sur la commande.
    if (action == 'deliver') return _open(o);
    setState(() => _busy = o.id);
    try {
      await ref.read(shopsRepositoryProvider).orderStep(o.id, action);
      if (mounted) {
        MmToast.show(context, switch (action) {
          'confirm' => '${o.number} confirmée. Le client est prévenu.',
          'ready' => '${o.number} prête.',
          _ => 'Le client est prévenu de votre départ.',
        }, kind: MmBannerKind.success);
      }
    } on CatalogFailure catch (e) {
      if (mounted) MmToast.show(context, e.message, kind: MmBannerKind.error);
    } finally {
      ref
        ..invalidate(sellerOrdersProvider)
        ..invalidate(sellerOrderProvider(o.id));
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _open(SellerOrderRow o) async {
    await context.push(SellerOrderPage.routeFor(o.id));
    ref.invalidate(sellerOrdersProvider);
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.order, required this.onTap, required this.onStep, this.busy = false});

  final SellerOrderRow order;
  final VoidCallback onTap;
  final ValueChanged<String>? onStep;
  final bool busy;

  static const _labels = {'confirm': 'Confirmer', 'ready': 'Prête', 'depart': 'Je pars livrer', 'deliver': 'Livrée'};

  @override
  Widget build(BuildContext context) {
    final o = order;
    final way = partIsDone(o.status)
        ? null
        : o.fulfillment == Fulfillment.pickup
        ? 'Retrait chez vous'
        : o.sellerDelivers
        ? null
        : 'Livrée par BurkiBuy';
    final action = _labels.keys.where(o.actions.contains).firstOrNull;
    return Container(
      key: ValueKey('seller-order-${o.id}'),
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(MmRadius.tile), boxShadow: MmShadows.light),
      child: Material(
        color: MmColors.tile,
        borderRadius: BorderRadius.circular(MmRadius.tile),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: PeekScope(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 2,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: PeekName(
                          o.number,
                          type: PeekType.order,
                          id: o.id,
                          side: PeekSide.shop,
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                        ),
                      ),
                      Text(mmF(o.totalFcfa), style: const TextStyle(fontWeight: FontWeight.w700)),
                    ],
                  ),
                  Row(
                    spacing: 8,
                    children: [
                      Expanded(
                        child: PeekName(
                          [o.customer, ?o.city].join(', '),
                          type: PeekType.customer,
                          id: o.id,
                          side: PeekSide.shop,
                          style: const TextStyle(),
                        ),
                      ),
                      Text(
                        mmDateTimeShort(o.createdAt),
                        style: const TextStyle(fontSize: 13, color: MmColors.inkMuted),
                      ),
                    ],
                  ),
                  Text(
                    [o.summary, ?way].where((t) => t.isNotEmpty).join('. '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13, color: MmColors.inkMuted),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: MmStatusPill(
                            label: o.tab == SellerTab.toPrepare ? 'À préparer' : partStatusLabel(o.status),
                            kind: partStatusKind(o.status),
                          ),
                        ),
                      ),
                      if (action != null)
                        FilledButton(
                          key: ValueKey('step-${o.id}'),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 44),
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(MmRadius.md)),
                          ),
                          onPressed: onStep == null ? null : () => onStep!(action),
                          child: Text(
                            busy
                                ? 'Un instant…'
                                : action == 'deliver' && o.fulfillment == Fulfillment.pickup
                                ? 'Retirée'
                                : _labels[action]!,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

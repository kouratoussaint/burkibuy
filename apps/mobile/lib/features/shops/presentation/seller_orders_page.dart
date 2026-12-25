import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/format/date_time.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../../design_system/tokens.g.dart';
import '../../orders/data/orders_repository.dart' show Fulfillment;
import '../../orders/presentation/order_parts.dart';
import '../admin/market_widgets.dart' show MarketChip;
import '../seller_orders.dart';
import 'seller_order_page.dart';

/// Commandes de ma boutique (maquette V2-V-Commandes).
class SellerOrdersPage extends ConsumerStatefulWidget {
  const SellerOrdersPage({super.key, this.initial});

  static const route = '/ma-boutique/commandes';
  static String routeFor(SellerTab tab) => '$route?etape=${tab.db}';

  final String? initial;

  @override
  ConsumerState<SellerOrdersPage> createState() => _SellerOrdersPageState();
}

class _SellerOrdersPageState extends ConsumerState<SellerOrdersPage> {
  late SellerTab _tab = widget.initial == null ? SellerTab.toConfirm : SellerTab.parse(widget.initial);

  @override
  Widget build(BuildContext context) {
    final orders = ref.watch(sellerOrdersProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Commandes')),
      body: switch (orders) {
        AsyncValue(value: final o?) => RefreshIndicator(
          color: MmColors.primary,
          onRefresh: () => ref.refresh(sellerOrdersProvider.future).then((_) {}, onError: (_) {}),
          child: ListView(padding: const EdgeInsets.all(MmSizes.pageGutter), children: _content(o)),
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
    final shown = o.items.where((x) => x.tab == _tab).toList();
    // Sous « À confirmer », les commandes déjà en cours restent à portée de main.
    final others = _tab == SellerTab.toConfirm
        ? o.items.where((x) => x.tab == SellerTab.toPrepare || x.tab == SellerTab.toDeliver).toList()
        : const <SellerOrderRow>[];
    return [
      Wrap(
        spacing: 8,
        runSpacing: 8,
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
      const SizedBox(height: 12),
      if (_tab == SellerTab.toConfirm && shown.isNotEmpty) ...[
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
          title: switch (_tab) {
            SellerTab.toConfirm => 'Aucune commande à confirmer',
            SellerTab.toPrepare => 'Rien à préparer',
            SellerTab.toDeliver => 'Rien à livrer',
            SellerTab.done => 'Aucune commande terminée',
          },
        ),
      for (final x in shown) _Card(order: x, onTap: () => _open(x)),
      if (others.isNotEmpty) ...[
        const Padding(
          padding: EdgeInsets.fromLTRB(0, 6, 0, 10),
          child: Text(
            'En cours',
            style: TextStyle(fontFamily: MmFonts.heading, fontSize: 15, fontWeight: FontWeight.w600),
          ),
        ),
        for (final x in others) _Card(order: x, onTap: () => _open(x)),
      ],
    ];
  }

  Future<void> _open(SellerOrderRow o) async {
    await context.push(SellerOrderPage.routeFor(o.id));
    ref.invalidate(sellerOrdersProvider);
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.order, required this.onTap});

  final SellerOrderRow order;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final o = order;
    final info = o.tab == SellerTab.toConfirm || o.tab == SellerTab.done
        ? mmDateTime(o.createdAt)
        : o.fulfillment == Fulfillment.pickup
        ? 'Retrait chez vous'
        : o.sellerDelivers
        ? 'Vous livrez'
        : 'Livrée par BurkiBuy';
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
            padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(o.number, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                          ),
                          MmStatusPill(
                            label: o.tab == SellerTab.toPrepare ? 'À préparer' : partStatusLabel(o.status),
                            kind: partStatusKind(o.status),
                          ),
                        ],
                      ),
                      Text([o.customer, ?o.city].join(', ')),
                      Text(
                        o.summary,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13, color: MmColors.inkMuted),
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: Text(mmF(o.totalFcfa), style: const TextStyle(fontWeight: FontWeight.w700)),
                          ),
                          Text(info, style: const TextStyle(fontSize: 13, color: MmColors.inkMuted)),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                const Icon(Icons.chevron_right, color: MmColors.inkMuted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

import '../../admin/presentation/peek.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/format/date_time.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../../design_system/tokens.g.dart';
import '../../catalog/data/catalog_repository.dart' show CatalogFailure;
import '../../catalog/presentation/shop/shop_widgets.dart' show CatalogImage;
import '../../payments/mobile_money.dart' show paymentProofsProvider;
import '../../payments/mobile_money_widgets.dart';
import '../../shops/presentation/shop_widgets.dart' show writeToBurkiBuy;
import '../data/orders_repository.dart';
import 'checkout_page.dart';
import 'order_detail_page.dart';
import 'order_parts.dart';
import 'order_tracking_widgets.dart' show friendlyDay;

final orderGroupProvider = FutureProvider.autoDispose.family<OrderGroup, String>(
  (ref, id) => ref.watch(ordersRepositoryProvider).group(id),
);

/// Commande chez plusieurs vendeurs (maquette V2-C-Commande) : une carte par vendeur, chacune avec son avancement.
class OrderGroupPage extends ConsumerStatefulWidget {
  const OrderGroupPage({super.key, required this.orderId});

  static const route = '/commandes/:id/parties';
  static String routeFor(String id) => '/commandes/$id/parties';

  /// Une des parties de la commande.
  final String orderId;

  @override
  ConsumerState<OrderGroupPage> createState() => _OrderGroupPageState();
}

class _OrderGroupPageState extends ConsumerState<OrderGroupPage> {
  bool _busy = false;

  Future<void> _cancel(OrderDetail part) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => CancelOrderDialog(
        title: 'Annuler les articles de ${part.shop.name} ?',
        message: 'Les autres vendeurs continuent. Cette action est définitive.',
      ),
    );
    if (reason == null) return;
    setState(() => _busy = true);
    try {
      await ref.read(ordersRepositoryProvider).cancel(part.id, reason: reason.isEmpty ? null : reason);
      if (mounted) MmToast.show(context, 'Partie annulée.', kind: MmBannerKind.success);
    } on CatalogFailure catch (e) {
      if (mounted) MmToast.show(context, e.message, kind: MmBannerKind.error);
    } finally {
      ref
        ..invalidate(orderGroupProvider(widget.orderId))
        ..invalidate(myOrdersProvider);
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _open(OrderDetail part) async {
    await context.push(OrderDetailPage.routeFor(part.id));
    ref.invalidate(orderGroupProvider(widget.orderId));
  }

  /// Partie à laquelle rattacher la capture commune : la première qui n'est pas annulée.
  static String _payable(OrderGroup g) =>
      (g.parts.where((p) => p.status != 'cancelled').firstOrNull ?? g.parts.first).id;

  Future<void> _call(String phone) async {
    final ok = await ref.read(externalLinkLauncherProvider)(Uri(scheme: 'tel', path: phone));
    if (!ok && mounted) MmToast.show(context, 'Appelez le $phone.', kind: MmBannerKind.warning);
  }

  @override
  Widget build(BuildContext context) {
    final group = ref.watch(orderGroupProvider(widget.orderId));
    final g = group.value;
    // Capture envoyée depuis cette page : l'état du paiement est relu.
    if (g != null) {
      ref.listen(paymentProofsProvider(_payable(g)), (a, b) {
        if (a?.value != null && b.value != null && a!.value!.length != b.value!.length) {
          ref.invalidate(orderGroupProvider(widget.orderId));
        }
      });
    }
    return Scaffold(
      backgroundColor: MmColors.surfaceMuted,
      appBar: AppBar(title: Text(g == null ? 'Commande' : 'Commande ${g.number}')),
      body: switch (group) {
        AsyncError(:final error) when g == null => MmErrorState(
          message: mmErrorMessage(error, 'Chargement impossible.'),
          offline: mmIsOffline(error),
          onRetry: () => ref.invalidate(orderGroupProvider(widget.orderId)),
        ),
        _ when g != null => RefreshIndicator(
          color: MmColors.primary,
          onRefresh: () => ref.refresh(orderGroupProvider(widget.orderId).future),
          child: ListView(padding: const EdgeInsets.all(MmSizes.pageGutter), children: _content(g)),
        ),
        _ => const MmListSkeleton(rows: 4),
      },
    );
  }

  List<Widget> _content(OrderGroup g) {
    final open = g.parts.where((p) => partIsOpen(p.status)).length;
    final alive = g.parts.where((p) => p.status != 'cancelled').length;
    final delivery = g.parts.where((p) => partIsOpen(p.status)).every((p) => p.fulfillment == Fulfillment.delivery);
    const gap = SizedBox(height: 12);
    return [
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: MmColors.primary, borderRadius: BorderRadius.circular(MmRadius.tile)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              open == 0
                  ? (alive == 0 ? 'Commande annulée' : 'Commande terminée')
                  : '$open ${delivery ? 'livraison' : 'partie'}${open > 1 ? 's' : ''} en cours',
              style: const TextStyle(
                fontFamily: MmFonts.heading,
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: MmColors.highlight,
              ),
            ),
            Text(
              open == 0 ? 'Merci pour votre confiance.' : 'Chaque vendeur prépare et livre sa part.',
              style: const TextStyle(fontSize: 13, color: MmColors.onPrimary),
            ),
          ],
        ),
      ),
      for (final p in g.parts) ...[gap, _part(p)],
      gap,
      MmTile(
        children: [
          AmountLine(alive == g.parts.length ? 'Total des $alive parties' : 'Total', g.totalFcfa, strong: true),
          if (g.balanceFcfa > 0)
            AmountLine(
              g.deliveryFcfa > 0
                  ? (g.paidFcfa > 0 ? 'Reste à payer, articles' : 'À payer, articles')
                  : g.paidFcfa > 0
                  ? 'Reste à payer'
                  : 'À payer',
              g.balanceFcfa,
              valueKey: const ValueKey('group-balance'),
            )
          else if (alive > 0)
            PartNotice(
              icon: Icons.check_circle_outline,
              text: g.deliveryFcfa > 0 ? 'Articles entièrement payés.' : 'Commande entièrement payée.',
            ),
          if (g.deliveryFcfa > 0 && open > 0)
            AmountLine('Livraison, en espèces au livreur', g.deliveryFcfa, valueKey: const ValueKey('group-courier')),
          if (g.proofPending)
            const PartNotice(
              icon: Icons.schedule,
              text: 'BurkiBuy vérifie votre capture de paiement.',
              kind: MmPillKind.info,
            ),
        ],
      ),
      gap,
      PaymentProofsList(orderId: _payable(g)),
      MmTile(
        padding: EdgeInsets.zero,
        children: [
          ListTile(
            key: const ValueKey('group-help'),
            leading: const Icon(Icons.chat_bubble_outline, color: MmColors.ink),
            title: const Text('Une question ? Écrire à BurkiBuy'),
            trailing: const Icon(Icons.chevron_right, color: MmColors.inkMuted),
            onTap: () => writeToBurkiBuy(
              context,
              ref,
              'Bonjour BurkiBuy, je vous contacte au sujet de ma commande ${g.number}.',
            ),
          ),
        ],
      ),
    ];
  }

  Widget _part(OrderDetail p) {
    final pickup = p.fulfillment == Fulfillment.pickup;
    final due = p.balanceFcfa ?? p.dueFcfa;
    return MmTile(
      key: ValueKey('part-${p.part}'),
      children: [
        ShopHeader(
          name: p.shop.name,
          shopId: p.shop.id,
          logoPath: p.shop.logoPath,
          subtitle: '${pickup ? 'Retrait' : 'Livraison'} ${p.part} sur ${p.parts}',
          trailing: p.awaitingPayment
              ? MmStatusPill(
                  label: p.partProofFcfa != null ? 'Paiement en vérification' : 'À payer',
                  kind: MmPillKind.warn,
                )
              : MmStatusPill(label: partStatusLabel(p.status), kind: partStatusKind(p.status)),
        ),
        if (p.status != 'cancelled' && !p.awaitingPayment)
          PartSteps(status: p.status, pickup: pickup, times: {for (final e in p.events.reversed) e.toStatus: e.at}),
        ?(partPaymentNotice(p) ?? partClientNotice(p)),
        for (final i in p.items)
          PeekScope(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox.square(
                    dimension: 64,
                    child: ColoredBox(
                      color: MmColors.surfaceMuted,
                      child: CatalogImage(path: p.thumbs[i.id], decodeWidth: 200, zoomTitle: i.title),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      PeekName(i.title, type: PeekType.product, id: i.productId, side: PeekSide.client, maxLines: 2),
                      Text(i.lines.join(', '), style: const TextStyle(fontSize: 13, color: MmColors.inkMuted)),
                      const SizedBox(height: 2),
                      Text(mmF(i.totalFcfa), style: const TextStyle(fontWeight: FontWeight.w700)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        if (!pickup) AmountLine(p.courierFeeFcfa > 0 ? 'Livraison, au livreur' : 'Livraison', p.deliveryFeeFcfa),
        if (p.discountFcfa > 0) AmountLine('Remise', -p.discountFcfa),
        if (p.status != 'cancelled' && p.paidFcfa > 0) AmountLine(due > 0 ? 'Déjà payé' : 'Payé', p.paidFcfa),
        if (PartPayButton.dueOf(p) != null && !p.awaitingPayment && partIsOpen(p.status))
          AmountLine(
            p.fulfillment == Fulfillment.pickup ? 'À payer au retrait' : 'Articles, à payer à la livraison',
            due,
            strong: true,
          ),
        PartPayButton(part: p, onPaid: () => ref.invalidate(orderGroupProvider(widget.orderId))),
        ReceiptConfirmCard(part: p, onConfirmed: () => ref.invalidate(orderGroupProvider(widget.orderId))),
        if (p.courier?.phone case final phone?)
          OutlinedButton.icon(
            key: ValueKey('call-${p.part}'),
            style: partButtonStyle,
            onPressed: () => _call(phone),
            icon: const Icon(Icons.call_outlined, size: 20),
            label: const Text('Appeler le livreur'),
          ),
        OutlinedButton(
          key: ValueKey('detail-${p.part}'),
          style: partButtonStyle,
          onPressed: () => _open(p),
          child: Text(partIsDone(p.status) ? 'Donner mon avis, reçus et retours' : 'Voir le détail'),
        ),
        if (p.canCancel)
          TextButton(
            key: ValueKey('cancel-${p.part}'),
            style: TextButton.styleFrom(foregroundColor: MmColors.inkMuted),
            onPressed: _busy ? null : () => _cancel(p),
            child: const Text('Annuler cette partie'),
          ),
      ],
    );
  }
}

final partButtonStyle = OutlinedButton.styleFrom(
  foregroundColor: MmColors.ink,
  minimumSize: const Size.fromHeight(48),
  padding: const EdgeInsets.symmetric(horizontal: 8),
  side: const BorderSide(color: Color(0xFFD1D5DB)),
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(MmRadius.md)),
  textStyle: const TextStyle(fontFamily: MmFonts.heading, fontSize: 15, fontWeight: FontWeight.w600),
);

/// Ce que le client doit savoir maintenant sur cette partie.
PartNotice? partClientNotice(OrderDetail p, {DateTime? now}) {
  final at = now ?? DateTime.now();
  final eta = p.estimatedDeliveryAt;
  final due = p.balanceFcfa ?? p.dueFcfa;
  final courier = p.courierFeeFcfa;
  final prepare = due > 0
      ? courier > 0
            ? ' Préparez ${mmF(due)} pour les articles et ${mmF(courier)} en espèces pour le livreur.'
            : ' Préparez ${mmF(due)}.'
      : courier > 0
      ? ' Préparez ${mmF(courier)} en espèces pour le livreur.'
      : '';
  final when = eta == null || eta.isBefore(at)
      ? null
      : DateUtils.isSameDay(eta, at)
      ? 'avant ${mmTime(eta)}'
      : friendlyDay(eta, now: at);
  return switch (p.status) {
    'received' => const PartNotice(
      icon: Icons.schedule,
      text: 'Le vendeur doit confirmer. Nous le relançons si besoin.',
      kind: MmPillKind.warn,
    ),
    'approved' || 'production_preparation' => PartNotice(
      icon: Icons.inventory_2_outlined,
      text: 'Le vendeur prépare vos articles.${when == null ? '' : ' Arrivée prévue $when.'}',
      kind: MmPillKind.info,
    ),
    'ready' => PartNotice(
      icon: Icons.local_shipping_outlined,
      text: 'Tout est prêt.${when == null ? '' : ' Arrivée prévue $when.'}$prepare',
    ),
    'ready_for_pickup' => PartNotice(
      icon: Icons.storefront_outlined,
      text: 'À retirer : ${p.pickupPlace ?? 'lieu communiqué par la boutique'}.$prepare',
    ),
    'out_for_delivery' => PartNotice(
      icon: Icons.local_shipping_outlined,
      text: '${when == null ? 'En route vers vous.' : 'Arrivée prévue $when.'}$prepare',
    ),
    'delivery_failed' => const PartNotice(
      icon: Icons.schedule,
      text: 'La livraison n’a pas pu se faire. Une nouvelle livraison est prévue.',
      kind: MmPillKind.warn,
    ),
    'cancelled' => PartNotice(
      icon: Icons.info_outline,
      text: p.events.where((e) => e.toStatus == 'cancelled').lastOrNull?.comment ?? 'Cette partie est annulée.',
      kind: MmPillKind.bad,
    ),
    _ => null,
  };
}

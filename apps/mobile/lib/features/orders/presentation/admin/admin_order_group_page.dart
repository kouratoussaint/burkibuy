import '../../../admin/presentation/peek.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/format/date_time.dart';
import '../../../../core/supabase/providers.dart';
import '../../../../design_system/components/mm_banner.dart';
import '../../../../design_system/components/mm_button.dart';
import '../../../../design_system/components/mm_toast.dart';
import '../../../../design_system/components/mm_v2.dart';
import '../../../../design_system/tokens.g.dart';
import '../../../catalog/data/catalog_repository.dart' show CatalogFailure;
import '../../../shops/admin/market_widgets.dart' show MarketGate, MarketLine, askReason;
import '../../data/admin_orders_repository.dart';
import '../../data/orders_repository.dart' show Fulfillment;
import '../order_group_page.dart' show partButtonStyle;
import '../order_parts.dart';
import 'admin_order_page.dart';
import 'admin_orders_page.dart';

final adminOrderGroupProvider = FutureProvider.autoDispose.family<AdminOrderGroup, String>(
  (ref, id) => ref.watch(adminOrdersRepositoryProvider).group(id),
);

/// Toute la commande d'un client dans la console (maquette V2-A-Commande) : une carte par vendeur, retard en tête.
class AdminOrderGroupPage extends ConsumerStatefulWidget {
  const AdminOrderGroupPage({super.key, required this.orderId});

  static const route = '/admin/commandes/:id/vendeurs';
  static String routeFor(String id) => '/admin/commandes/$id/vendeurs';

  final String orderId;

  @override
  ConsumerState<AdminOrderGroupPage> createState() => _AdminOrderGroupPageState();
}

class _AdminOrderGroupPageState extends ConsumerState<AdminOrderGroupPage> {
  bool _busy = false;

  Future<void> _run(Future<void> Function(AdminOrdersRepository) action, String done) async {
    setState(() => _busy = true);
    try {
      await action(ref.read(adminOrdersRepositoryProvider));
      if (mounted) MmToast.show(context, done, kind: MmBannerKind.success);
    } on CatalogFailure catch (e) {
      if (mounted) MmToast.show(context, e.message, kind: MmBannerKind.error);
    } finally {
      ref.invalidate(adminOrderGroupProvider(widget.orderId));
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cancel(AdminOrderPart p) async {
    final reason = await askReason(
      context,
      title: 'Annuler la part de ${p.shop.name} ?',
      message: 'Le client et le vendeur sont prévenus.${p.paidFcfa > 0 ? ' Pensez à rembourser le client.' : ''}',
      confirm: 'Annuler cette partie',
      hint: 'Ex. Le vendeur ne répond pas.',
    );
    if (reason == null) return;
    await _run((r) => r.transition(p.id, from: p.status, to: 'cancelled', comment: reason), 'Partie annulée.');
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    final group = perms.contains('orders.read') ? ref.watch(adminOrderGroupProvider(widget.orderId)) : null;
    final g = group?.value;
    return MarketGate(
      title: 'Commande',
      right: 'Consulter les commandes',
      allowed: perms.contains('orders.read'),
      child: Scaffold(
        appBar: AppBar(title: Text(g == null ? 'Commande' : 'Commande ${g.number}')),
        body: g != null
            ? RefreshIndicator(
                color: MmColors.primary,
                onRefresh: () => ref.refresh(adminOrderGroupProvider(widget.orderId).future),
                child: ListView(padding: const EdgeInsets.all(MmSizes.pageGutter), children: _content(g)),
              )
            : group != null && group.hasError
            ? MmErrorState(
                message: mmErrorMessage(group.error!, 'Chargement impossible.'),
                onRetry: () => ref.invalidate(adminOrderGroupProvider(widget.orderId)),
              )
            : const MmListSkeleton(rows: 4),
      ),
    );
  }

  List<Widget> _content(AdminOrderGroup g) {
    final parts = [...g.parts.where((p) => p.late), ...g.parts.where((p) => !p.late)];
    return [
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: MmColors.primary, borderRadius: BorderRadius.circular(MmRadius.tile)),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  PeekName(
                    g.customer,
                    type: PeekType.customer,
                    id: g.parts.firstOrNull?.id,
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: MmColors.onPrimary),
                  ),
                  if (g.place.isNotEmpty)
                    Text(g.place, style: const TextStyle(fontSize: 13, color: MmColors.onPrimary)),
                  Text(mmDateTime(g.createdAt), style: const TextStyle(fontSize: 13, color: MmColors.onPrimary)),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Text(
              mmF(g.totalFcfa),
              style: const TextStyle(
                fontFamily: MmFonts.heading,
                fontSize: 24,
                fontWeight: FontWeight.w700,
                color: MmColors.highlight,
              ),
            ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text(
          '${g.parts.length} vendeur${g.parts.length > 1 ? 's' : ''}',
          style: const TextStyle(fontFamily: MmFonts.heading, fontSize: 15, fontWeight: FontWeight.w600),
        ),
      ),
      for (final p in parts) ...[_part(g, p), const SizedBox(height: 12)],
    ];
  }

  Widget _part(AdminOrderGroup g, AdminOrderPart p) {
    final waiting = p.status == 'received' && !p.shop.isPlatform;
    final who = p.fulfillment == Fulfillment.pickup
        ? 'retrait ${p.shop.isPlatform ? 'à la boutique' : 'chez le vendeur'}'
        : 'livré par ${p.sellerDelivers ? 'le vendeur' : 'BurkiBuy'}';
    return Container(
      key: ValueKey('admin-part-${p.number}'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: MmColors.tile,
        borderRadius: BorderRadius.circular(MmRadius.tile),
        border: p.late ? Border.all(color: MmColors.warning, width: 1.5) : null,
        boxShadow: MmShadows.light,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          ShopHeader(
            name: p.shop.name,
            shopId: p.shop.id,
            side: PeekSide.team,
            logoPath: p.shop.logoPath,
            subtitle: '${p.number}, $who',
            trailing: p.late
                ? const MmStatusPill(label: 'En retard', kind: MmPillKind.bad)
                : MmStatusPill(label: partStatusLabel(p.status), kind: partStatusKind(p.status)),
          ),
          if (waiting)
            PartNotice(
              icon: p.late ? Icons.warning_amber_rounded : Icons.schedule,
              text:
                  'Pas confirmée depuis ${waitingFor(p.createdAt)}.'
                  '${p.remindedAt == null ? '' : ' Rappel envoyé à ${partMoment(p.remindedAt!)}.'}',
              kind: MmPillKind.warn,
            )
          else
            PartSteps(status: p.status, pickup: p.fulfillment == Fulfillment.pickup, times: p.steps),
          AmountLine('${p.articles} article${p.articles > 1 ? 's' : ''}', p.itemsFcfa),
          if (p.fulfillment == Fulfillment.delivery) AmountLine('Livraison, au livreur', p.deliveryFcfa),
          if (p.discountFcfa > 0) AmountLine('Remise', -p.discountFcfa),
          MarketLine('Paiement', switch (p) {
            _ when p.paidFcfa >= p.dueFcfa => 'Payé',
            _ when p.paidFcfa > 0 => 'Payé ${mmF(p.paidFcfa)}',
            _ => 'Non payé',
          }),
          if (waiting && g.canManage)
            Row(
              spacing: 10,
              children: [
                Expanded(
                  flex: 2,
                  child: OutlinedButton(
                    key: ValueKey('remind-${p.number}'),
                    style: partButtonStyle,
                    onPressed: _busy ? null : () => _run((r) => r.remindSeller(p.id), 'Rappel envoyé au vendeur.'),
                    child: const Text('Relancer'),
                  ),
                ),
                Expanded(
                  flex: 3,
                  child: OutlinedButton(
                    key: ValueKey('confirm-${p.number}'),
                    style: partButtonStyle,
                    onPressed: _busy
                        ? null
                        : () => _run(
                            (r) => r.transition(p.id, from: 'received', to: 'approved'),
                            'Commande confirmée à la place du vendeur.',
                          ),
                    child: const Text('Confirmer à sa place'),
                  ),
                ),
              ],
            ),
          if (waiting && g.canCancel)
            MmButton(
              key: ValueKey('cancel-${p.number}'),
              label: 'Annuler cette partie',
              variant: MmButtonVariant.danger,
              onPressed: _busy ? null : () => _cancel(p),
            ),
          TextButton(
            key: ValueKey('open-${p.number}'),
            onPressed: () async {
              await context.push(AdminOrderPage.routeFor(p.id));
              ref.invalidate(adminOrderGroupProvider(widget.orderId));
            },
            child: const Text('Ouvrir la fiche complète'),
          ),
        ],
      ),
    );
  }
}

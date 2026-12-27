import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format/date_time.dart';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/tokens.g.dart';
import '../../pricing/data/pricing_repository.dart' show fcfa;
import '../data/orders_repository.dart';
import 'checkout_page.dart';
import 'order_detail_page.dart';
import 'order_group_page.dart';
import '../../cart/presentation/cart_page.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../catalog/data/catalog_repository.dart' show CatalogFailure;
import '../../catalog/presentation/shop/shop_widgets.dart' show CatalogImage;
import '../../home/presentation/home_shell_page.dart';

/// « Mes commandes », ouverte depuis le Compte (la barre du bas n'a plus d'onglet Commandes depuis le design mixte du
/// 27/12/2026). L'étape demandée vient de [orderStageRequestProvider].
class MyOrdersPage extends StatelessWidget {
  const MyOrdersPage({super.key});

  static const route = '/mes-commandes';

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: MmColors.surfaceMuted,
    appBar: AppBar(title: const Text('Mes commandes')),
    body: ListView(padding: const EdgeInsets.all(MmSizes.pageGutter), children: const [MyOrdersSection()]),
  );
}

/// « Mes commandes » : liste et statut ; une commande ouvre son suivi.
/// Étapes des commandes (compte v2, lot 10.7).
const orderStages = <(String, String, Set<String>?)>[
  ('all', 'Toutes', null),
  (
    'ongoing',
    'En cours',
    {
      'received',
      'technical_check',
      'human_review',
      'correction_requested',
      'approved',
      'production_preparation',
      'in_production',
      'quality_control',
    },
  ),
  ('delivery', 'En livraison', {'ready', 'ready_for_pickup', 'out_for_delivery', 'delivery_failed'}),
  ('review', 'À noter', {'delivered', 'collected'}),
  ('done', 'Terminées', {'closed', 'cancelled', 'returned'}),
];

/// Commande à payer : ni annulée, ni retournée, ni close, payée en partie ou pas du tout (« Mon compte », D109).
bool orderToPay(OrderSummary o) =>
    !const {'cancelled', 'returned', 'closed'}.contains(o.status) && o.paidFcfa < o.totalFcfa;

/// Commande livrée ou retirée dont l'article n'a pas encore d'avis.
bool orderToReview(OrderSummary o) => const {'delivered', 'collected'}.contains(o.status) && !o.reviewed;

/// Étape demandée depuis « Mon compte » (appui sur « À payer », « En livraison »…), lue par l'onglet Commandes.
class OrderStageRequest extends Notifier<String?> {
  @override
  String? build() => null;

  void open(String stage) => state = stage;

  void clear() => state = null;
}

final orderStageRequestProvider = NotifierProvider<OrderStageRequest, String?>(OrderStageRequest.new);

class MyOrdersSection extends ConsumerStatefulWidget {
  const MyOrdersSection({super.key});

  @override
  ConsumerState<MyOrdersSection> createState() => _MyOrdersSectionState();
}

class _MyOrdersSectionState extends ConsumerState<MyOrdersSection> {
  late String _stage = ref.read(orderStageRequestProvider) ?? 'all';

  @override
  void initState() {
    super.initState();
    if (ref.read(orderStageRequestProvider) != null) {
      Future.microtask(() => ref.read(orderStageRequestProvider.notifier).clear());
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final orders = ref.watch(myOrdersProvider);
    ref.listen(orderStageRequestProvider, (_, s) {
      if (s == null) return;
      setState(() => _stage = s);
      ref.read(orderStageRequestProvider.notifier).clear();
    });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Mes commandes', style: text.titleLarge),
        const SizedBox(height: MmSpace.s3),
        switch (orders) {
          AsyncError(:final error) => MmErrorState(
            message: mmErrorMessage(error, 'Chargement des commandes impossible.'),
            offline: mmIsOffline(error),
            onRetry: () => ref.invalidate(myOrdersProvider),
          ),
          AsyncData(:final value) when value.isEmpty => MmEmptyState(
            icon: Icons.inventory_2_outlined,
            title: 'Aucune commande pour le moment',
            message: 'Vos commandes et leur suivi apparaîtront ici.',
            actionLabel: 'Voir les produits',
            onAction: () => openProducts(context, ref),
          ),
          AsyncData(:final value) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  spacing: MmSpace.s2,
                  children: [
                    for (final (code, label, statuses) in orderStages.take(1))
                      ChoiceChip(
                        key: ValueKey('stage-$code'),
                        label: Text(
                          statuses == null
                              ? label
                              : '$label (${value.where((o) => statuses.contains(o.status)).length})',
                        ),
                        selected: _stage == code,
                        onSelected: (_) => setState(() => _stage = code),
                      ),
                    if (_stage == 'topay' || value.any(orderToPay))
                      ChoiceChip(
                        key: const ValueKey('stage-topay'),
                        label: Text('À payer (${value.where(orderToPay).length})'),
                        selected: _stage == 'topay',
                        onSelected: (_) => setState(() => _stage = 'topay'),
                      ),
                    for (final (code, label, statuses) in orderStages.skip(1))
                      ChoiceChip(
                        key: ValueKey('stage-$code'),
                        label: Text(
                          statuses == null
                              ? label
                              : '$label (${value.where((o) => statuses.contains(o.status)).length})',
                        ),
                        selected: _stage == code,
                        onSelected: (_) => setState(() => _stage = code),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: MmSpace.s3),
              if (value.where(_inStage).isEmpty)
                const MmEmptyState(icon: Icons.inventory_2_outlined, title: 'Aucune commande à cette étape'),
              for (final o in value.where(_inStage)) MyOrderCard(key: ValueKey('order-${o.id}'), order: o),
            ],
          ),
          _ => const MmListSkeleton(rows: 3, padding: EdgeInsets.zero),
        },
      ],
    );
  }

  bool _inStage(OrderSummary o) {
    if (_stage == 'topay') return orderToPay(o);
    final statuses = orderStages.firstWhere((s) => s.$1 == _stage).$3;
    return statuses == null || statuses.contains(o.status);
  }
}

/// Carte de commande côté client (maquette V4-Commandes) : bande de couleur de l'étape, vignettes, mode, montant et
/// paiement, barre d'avancement, actions selon l'étape.
class MyOrderCard extends ConsumerWidget {
  const MyOrderCard({super.key, required this.order});

  final OrderSummary order;

  /// Bande de couleur (correction du 19/12/2026) : verte quand la commande est terminée, grise quand elle est
  /// annulée (ou retournée à la boutique), orange tant qu'elle est en cours (livraison à reprogrammer comprise).
  static Color stageColor(String status) => switch (status) {
    'delivered' || 'collected' || 'closed' => MmColors.success,
    'cancelled' || 'returned' => MmColors.disabled,
    _ => MmColors.primary,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final o = order;
    final color = stageColor(o.status);
    final step = orderStepIndex(o.status);
    final steps = orderSteps(o.fulfillment).length;
    final done = const {'delivered', 'collected', 'closed'}.contains(o.status);
    final (payText, payColor) = switch (o) {
      OrderSummary(status: 'cancelled') => ('Annulée', MmColors.inkMuted),
      _ when o.balanceFcfa == 0 => ('Payée', MmColors.successInk),
      OrderSummary(proofPending: true) => ('Capture envoyée', const Color(0xFF1D4ED8)),
      _ when o.paidFcfa > 0 => ('Reste ${fcfa(o.balanceFcfa)}', const Color(0xFF9A3412)),
      _ => (o.fulfillment == Fulfillment.pickup ? 'À payer au retrait' : 'À payer à la livraison', MmColors.inkMuted),
    };
    void open() => context.push(o.parts > 1 ? OrderGroupPage.routeFor(o.id) : OrderDetailPage.routeFor(o.id));
    final actions = <(String, IconData, bool, VoidCallback)>[
      if (!done && o.status != 'cancelled') ('Suivre', Icons.local_shipping_outlined, true, open),
      if (!done && o.status != 'cancelled' && o.balanceFcfa > 0 && !o.proofPending)
        (o.paidFcfa > 0 ? 'Payer le reste' : 'Payer', Icons.phone_android, false, open),
      if (const {'delivered', 'collected'}.contains(o.status) && !o.reviewed)
        ('Noter', Icons.star_outline_rounded, false, open),
      if (done || o.status == 'cancelled') ('Racheter', Icons.replay, false, () => _reorder(context, ref)),
    ];
    // Grand texte : le montant passe sous les photos au lieu d'écraser les informations.
    final big = mmBigText(context);
    final price = Text(
      fcfa(o.totalFcfa),
      style: const TextStyle(fontFamily: MmFonts.heading, fontWeight: FontWeight.w700, fontSize: 15),
    );
    final state = Text(
      payText,
      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: payColor),
    );
    final amount = big
        ? Wrap(alignment: WrapAlignment.spaceBetween, spacing: 10, children: [price, state])
        : Column(crossAxisAlignment: CrossAxisAlignment.end, children: [price, state]);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: MmColors.tile, borderRadius: BorderRadius.circular(16)),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 5, color: color),
            Expanded(
              child: InkWell(
                onTap: open,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          Text(o.number, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                          MmStatusPill(label: orderStatusLabel(o.status), kind: _pill(o.status)),
                        ],
                      ),
                      if (o.shopName != null || o.parts > 1)
                        Text(
                          '${o.shopName ?? 'BurkiBuy'}${o.parts > 1 ? ', partie ${o.part} sur ${o.parts}' : ''}',
                          key: ValueKey('order-shop-${o.id}'),
                          style: const TextStyle(fontSize: 13, color: MmColors.inkMuted),
                        ),
                      // Message de la boutique pour l'étape en cours (maquette V5-Commandes-message).
                      if (o.lastMessage case final m?)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(Icons.chat_bubble_outline, size: 13, color: Color(0xFF9A3412)),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  m,
                                  key: ValueKey('last-message-${o.id}'),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
                                ),
                              ),
                            ],
                          ),
                        ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          for (final t in o.thumbs.take(MediaQuery.sizeOf(context).width < 400 ? 2 : 3))
                            Padding(
                              padding: const EdgeInsets.only(right: 4),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: SizedBox.square(
                                  dimension: 48,
                                  child: ColoredBox(
                                    color: MmColors.background,
                                    child: CatalogImage(path: t, decodeWidth: 150),
                                  ),
                                ),
                              ),
                            ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(
                                      o.fulfillment == Fulfillment.delivery
                                          ? Icons.local_shipping_outlined
                                          : Icons.storefront_outlined,
                                      size: 13,
                                      color: MmColors.inkMuted,
                                    ),
                                    const SizedBox(width: 4),
                                    Flexible(
                                      child: Text(
                                        o.fulfillment == Fulfillment.delivery
                                            ? 'Livraison${o.city == null ? '' : ' · ${o.city}'}'
                                            : 'Retrait boutique',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
                                      ),
                                    ),
                                  ],
                                ),
                                Text(
                                  '${_date(o.createdAt)} · ${o.articles} article${o.articles > 1 ? 's' : ''}'
                                  '${o.isSamplePricing ? ' · tarifs fictifs' : ''}',
                                  style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
                                ),
                              ],
                            ),
                          ),
                          if (!big) amount,
                        ],
                      ),
                      if (big) ...[const SizedBox(height: 6), amount],
                      if (step != null) ...[
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            for (var i = 0; i < steps; i++) ...[
                              if (i > 0) const SizedBox(width: 3),
                              Expanded(
                                child: Container(
                                  height: 4,
                                  decoration: BoxDecoration(
                                    color: i <= step ? color : MmColors.border,
                                    borderRadius: BorderRadius.circular(2),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                      if (actions.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            for (final (i, (label, icon, primary, onTap)) in actions.take(2).indexed) ...[
                              if (i > 0) const SizedBox(width: 8),
                              Expanded(
                                child: primary
                                    ? FilledButton.icon(
                                        onPressed: onTap,
                                        style: FilledButton.styleFrom(
                                          backgroundColor: MmColors.primary,
                                          foregroundColor: MmColors.onPrimary,
                                          minimumSize: const Size.fromHeight(40),
                                        ),
                                        icon: Icon(icon, size: 16),
                                        label: FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1)),
                                      )
                                    : OutlinedButton.icon(
                                        onPressed: onTap,
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: MmColors.ink,
                                          minimumSize: const Size.fromHeight(40),
                                        ),
                                        icon: Icon(icon, size: 16),
                                        label: FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1)),
                                      ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static MmPillKind _pill(String s) => switch (s) {
    'cancelled' || 'delivery_failed' || 'returned' => MmPillKind.bad,
    'received' || 'technical_check' || 'human_review' || 'correction_requested' => MmPillKind.warn,
    'ready' || 'ready_for_pickup' || 'out_for_delivery' || 'delivered' || 'collected' => MmPillKind.ok,
    'closed' => MmPillKind.mute,
    _ => MmPillKind.info,
  };

  Future<void> _reorder(BuildContext context, WidgetRef ref) async {
    try {
      final r = await ref.read(ordersRepositoryProvider).reorder(order.id);
      ref.invalidate(cartProvider);
      if (!context.mounted) return;
      if (r.added == 0) {
        MmToast.show(context, 'Ces articles ne sont plus disponibles.', kind: MmBannerKind.warning);
        return;
      }
      MmToast.show(
        context,
        r.skipped == 0 ? 'Articles ajoutés au panier.' : '${r.added} ajouté(s) ; ${r.skipped} indisponible(s).',
        kind: MmBannerKind.success,
      );
      context.push(CartPage.route);
    } on CatalogFailure catch (e) {
      if (context.mounted) MmToast.show(context, e.message, kind: MmBannerKind.error);
    }
  }

  static String _date(DateTime d) => mmDateTime(d);
}

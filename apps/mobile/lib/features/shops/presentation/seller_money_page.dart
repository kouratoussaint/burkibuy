import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/format/date_time.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../../design_system/tokens.g.dart';
import '../../orders/presentation/order_parts.dart';
import '../seller_money.dart';
import '../shops.dart';
import 'money_widgets.dart';
import 'payout_request_page.dart';
import '../admin/shop_sheet.dart' show SheetTile, StatementList;
import '../statement.dart' show myStatementsProvider;
import '../../../design_system/components/mm_tone.dart';
import 'seller_payouts_page.dart';

/// « Mon argent » (maquettes V2-A-Argent et V3-M-SommeDue).
class SellerMoneyPage extends ConsumerWidget {
  const SellerMoneyPage({super.key});

  static const route = '/ma-boutique/argent';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final money = ref.watch(sellerMoneyProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Mon argent')),
      body: switch (money) {
        AsyncValue(value: final m?) => RefreshIndicator(
          color: MmColors.primary,
          onRefresh: () => ref.refresh(sellerMoneyProvider.future).then((_) {}, onError: (_) {}),
          child: _Body(money: m),
        ),
        AsyncError(:final error) => MmErrorState(
          message: mmErrorMessage(error, 'Chargement impossible.'),
          onRetry: () => ref.invalidate(sellerMoneyProvider),
        ),
        _ => const MmListSkeleton(rows: 5, thumbnail: false),
      },
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body({required this.money});

  final SellerMoney money;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = money;
    final shop = ref.watch(myShopProvider).value;
    final month = m.month;
    Future<void> open(String route) async {
      await context.push(route);
      ref.invalidate(sellerMoneyProvider);
    }

    final moves = m.movements.where((x) => x.amountFcfa != 0).toList();
    return ListView(
      padding: const EdgeInsets.all(MmSizes.pageGutter),
      children: [
        for (final w in [
          if (m.debtFcfa > 0) ...[
            _Debt(money: m),
            if (m.debtLimitFcfa > 0 && !m.blocked)
              PartNotice(
                icon: Icons.warning_amber_rounded,
                kind: MmPillKind.warn,
                text: 'À ${mmF(m.debtLimitFcfa)}, votre boutique ne reçoit plus de commandes.',
              ),
            _Why(money: m),
            if (shop != null) SettleTile(money: m, shopId: shop.id),
            const Text(
              'Vos prochaines ventes par mobile money règlent aussi cette somme.',
              style: TextStyle(fontSize: 13, color: MmColors.inkMuted),
            ),
          ] else ...[
            MoneyHero(
              label: 'Disponible',
              amountFcfa: m.availableFcfa,
              detail: 'Vente des articles, commission déduite',
              child: m.payout != null
                  ? _YellowButton(
                      key: const ValueKey('payout-open'),
                      label: 'Retrait de ${mmF(m.payout!.amountFcfa)} en cours',
                      onPressed: () => open(SellerPayoutsPage.route),
                    )
                  : _YellowButton(
                      key: const ValueKey('ask-payout'),
                      label: 'Faire une demande de retrait',
                      onPressed: m.canRequest ? () => open(PayoutRequestPage.route) : null,
                    ),
            ),
            if (m.payout == null && !m.canRequest)
              Text(
                'Un retrait se demande à partir de ${mmF(m.minAmountFcfa)}.',
                style: const TextStyle(fontSize: 13, color: MmColors.inkMuted),
              ),
          ],
          if (m.pendingFcfa > 0)
            MmTile(
              children: [
                Row(
                  children: [
                    const Icon(Icons.schedule, color: MmColors.primary),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('En attente', style: TextStyle(fontWeight: FontWeight.w700)),
                          Text(
                            m.returnDays == 0
                                ? 'Disponible tout de suite'
                                : m.releaseOnConfirm
                                ? 'Disponible dès que le client confirme, ou à la fin du délai de retour'
                                : 'Disponible ${m.returnDays} jour${m.returnDays > 1 ? 's' : ''} après la livraison',
                            style: const TextStyle(fontSize: 13, color: MmColors.inkMuted),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(mmF(m.pendingFcfa), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  ],
                ),
              ],
            ),
          MoneyTitle(mmMonth(month.from)),
          MmTile(
            children: [
              AmountLine('Ventes d’articles', month.salesFcfa),
              AmountLine('Commission BurkiBuy, ${rateLabel(m.commissionRate)}', -month.commissionFcfa),
              const Divider(height: 1, color: MmColors.border),
              AmountLine('Vous gagnez', month.earningsFcfa, strong: true, valueKey: const ValueKey('month-earnings')),
            ],
          ),
          if (m.courier.count > 0)
            SheetTile(
              key: const ValueKey('courier-fees'),
              icon: Icons.local_shipping_outlined,
              tone: MmTone.info,
              title: 'Livraisons',
              trailing: const MmStatusPill(label: 'Hors de votre argent'),
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Frais payés par les clients'),
                          Text(
                            '${m.courier.count} livraison${m.courier.count > 1 ? 's' : ''} ce mois-ci',
                            style: const TextStyle(fontSize: 13, color: MmColors.inkMuted),
                          ),
                        ],
                      ),
                    ),
                    Text(mmF(m.courier.fcfa), style: const TextStyle(fontWeight: FontWeight.w700)),
                  ],
                ),
                const Text(
                  'Cette somme est pour le livreur. Elle ne compte ni dans vos ventes, ni dans votre disponible, ni dans la '
                  'commission.',
                  style: TextStyle(fontSize: 13, color: MmColors.inkMuted),
                ),
              ],
            ),
          if (moves.isNotEmpty) ...[
            const MoneyTitle('Mouvements'),
            MoneyRows(
              rows: [
                for (final x in moves)
                  (
                    orderId: x.orderId,
                    title: movementTitle(x),
                    detail: movementDetail(x),
                    trailing: Text(
                      '${x.amountFcfa > 0 ? '+' : ''}${mmF(x.amountFcfa)}',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: x.amountFcfa > 0 ? MmPillKind.ok.foreground : MmColors.ink,
                      ),
                    ),
                  ),
              ],
            ),
          ],
          MmTile(
            padding: const EdgeInsets.symmetric(vertical: 4),
            children: [
              ListTile(
                key: const ValueKey('my-payouts'),
                leading: const Icon(Icons.list, color: MmColors.ink),
                title: const Text('Mes retraits'),
                trailing: const Icon(Icons.chevron_right, color: MmColors.inkMuted),
                onTap: () => open(SellerPayoutsPage.route),
              ),
            ],
          ),
          // Lot C3 : relevés mensuels en PDF ; le 1er du mois, une notification annonce le relevé.
          const _Statements(),
        ]) ...[w, const SizedBox(height: 12)],
      ],
    );
  }
}

String movementTitle(MoneyMovement m) => switch (m.kind) {
  'order' => m.amountFcfa < 0 && m.cashFcfa > 0 ? 'Commission sur ${m.orderNumber}' : m.orderNumber ?? 'Vente',
  'return' => 'Retour sur ${m.orderNumber}',
  'correction' => 'Correction sur ${m.orderNumber}',
  'payout' => 'Retrait ${m.payoutNumber}',
  'payout_back' => 'Retrait ${m.payoutNumber} non envoyé',
  _ => 'Votre règlement à BurkiBuy',
};

String movementDetail(MoneyMovement m) {
  if (m.heldByReturn) return 'En attente : retour en cours';
  if (m.kind == 'order' && m.cashFcfa > 0) return 'Vous avez reçu ${mmF(m.cashFcfa)} en espèces';
  if (m.kind == 'correction') return 'Montant recalculé, ${mmDateTime(m.createdAt)}';
  if (m.awaitingClient) {
    return m.availableAt == null
        ? 'Mobile money, en attente du client'
        : 'Mobile money, disponible dès la confirmation du client, au plus tard le ${mmDate(m.availableAt!)}';
  }
  if (m.availableAt case final at?) return 'Mobile money, disponible le ${mmDate(at)}';
  return m.kind == 'order' ? 'Mobile money, ${mmDateTime(m.createdAt)}' : mmDateTime(m.createdAt);
}

class _YellowButton extends StatelessWidget {
  const _YellowButton({super.key, required this.label, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => FilledButton(
    style: FilledButton.styleFrom(
      backgroundColor: MmColors.brandYellow,
      foregroundColor: MmColors.ink,
      disabledBackgroundColor: Colors.white24,
      disabledForegroundColor: Colors.white,
      minimumSize: const Size.fromHeight(52),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(MmRadius.md)),
      textStyle: const TextStyle(fontFamily: MmFonts.heading, fontSize: 15, fontWeight: FontWeight.w600),
    ),
    onPressed: onPressed,
    child: Text(label),
  );
}

/// « Vous devez à BurkiBuy » et la jauge jusqu'à la limite.
class _Debt extends StatelessWidget {
  const _Debt({required this.money});

  final SellerMoney money;

  @override
  Widget build(BuildContext context) {
    final limit = money.debtLimitFcfa;
    final part = limit == 0 ? 0.0 : (money.debtFcfa / limit).clamp(0.0, 1.0);
    return MmTile(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Vous devez à BurkiBuy'),
                  Text(
                    mmF(money.debtFcfa),
                    key: const ValueKey('debt'),
                    style: TextStyle(
                      fontFamily: MmFonts.heading,
                      fontSize: 30,
                      height: 1.25,
                      fontWeight: FontWeight.w700,
                      color: (money.blocked ? MmPillKind.bad : MmPillKind.warn).foreground,
                    ),
                  ),
                ],
              ),
            ),
            if (money.blocked)
              const MmStatusPill(label: 'Bloquée', kind: MmPillKind.bad)
            else if (money.debtWarning && limit > 0)
              const MmStatusPill(label: 'Bientôt bloquée', kind: MmPillKind.warn),
          ],
        ),
        if (limit > 0) ...[
          Semantics(
            label: '${(part * 100).round()} % de la limite',
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: part,
                minHeight: 12,
                backgroundColor: MmColors.border,
                color: money.blocked ? const Color(0xFFDC2626) : const Color(0xFFF59E0B),
              ),
            ),
          ),
          AmountLine('Limite', limit),
        ],
      ],
    );
  }
}

class _Why extends StatelessWidget {
  const _Why({required this.money});

  final SellerMoney money;

  @override
  Widget build(BuildContext context) {
    final why = money.debtReason;
    return MmTile(
      title: 'Pourquoi ?',
      icon: Icons.account_balance_wallet_outlined,
      children: [
        Text(
          why.cashFcfa > 0
              ? 'Vos clients vous ont payé en espèces. La commission de BurkiBuy reste à régler.'
              : 'Une vente déjà retirée a été annulée ou remboursée au client.',
        ),
        if (why.cashFcfa > 0) ...[
          AmountLine('Ventes en espèces', why.cashFcfa),
          AmountLine('Commission', why.commissionFcfa),
        ],
        if (why.cashFcfa > 0 && why.otherFcfa != 0)
          AmountLine(why.otherFcfa > 0 ? 'Autres sommes dues' : 'Déjà réglé par vos ventes', why.otherFcfa),
      ],
    );
  }
}

class _Statements extends ConsumerWidget {
  const _Statements();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final months = ref.watch(myStatementsProvider);
    return SheetTile(
      key: const ValueKey('my-statements'),
      icon: Icons.description_outlined,
      tone: MmTone.ok,
      title: 'Relevés mensuels',
      children: [
        switch (months) {
          AsyncValue(value: final list?) => StatementList(months: list),
          AsyncError(:final error) => MmErrorState(
            what: 'vos relevés',
            message: mmErrorMessage(error, 'Chargement impossible.'),
            onRetry: () => ref.invalidate(myStatementsProvider),
          ),
          _ => const LinearProgressIndicator(color: MmColors.primary),
        },
        const Text(
          'Le 1er du mois, une notification vous prévient que le relevé du mois précédent est prêt.',
          style: TextStyle(fontSize: 12.5, color: MmColors.inkMuted),
        ),
      ],
    );
  }
}

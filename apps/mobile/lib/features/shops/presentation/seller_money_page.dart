import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/format/date_time.dart';
import '../../../design_system/components/mm_tabs.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../../design_system/tokens.g.dart';
import '../../orders/presentation/order_parts.dart';
import '../seller_money.dart';
import '../shops.dart';
import 'money_widgets.dart';
import 'movement_sheet.dart';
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

class _Body extends ConsumerStatefulWidget {
  const _Body({required this.money});

  final SellerMoney money;

  @override
  ConsumerState<_Body> createState() => _BodyState();
}

/// Filtres des mouvements.
bool movementMatches(String filter, MoneyMovement m) => switch (filter) {
  'sales' => m.kind == 'order',
  'pending' => m.availableAt != null || m.awaitingClient || m.heldByReturn,
  'payouts' => m.kind == 'payout' || m.kind == 'payout_back',
  'returns' => m.kind == 'return' || m.kind == 'correction',
  _ => true,
};

class _BodyState extends ConsumerState<_Body> {
  String _filter = 'all';
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final m = widget.money;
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
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 14,
                children: [
                  _Amounts(money: m),
                  m.payout != null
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
                ],
              ),
            ),
            if (m.payout == null && !m.canRequest)
              Text(
                'Un retrait se demande à partir de ${mmF(m.minAmountFcfa)}.',
                style: const TextStyle(fontSize: 13, color: MmColors.inkMuted),
              ),
          ],
          if (m.pendingFcfa > 0 && m.debtFcfa > 0)
            AmountLine('En attente', m.pendingFcfa)
          else if (m.pendingFcfa > 0)
            Text(
              m.returnDays == 0
                  ? 'En attente : disponible tout de suite après la livraison.'
                  : m.releaseOnConfirm
                  ? 'En attente : disponible dès que le client confirme, ou à la fin du délai de retour.'
                  : 'En attente : disponible ${m.returnDays} jour${m.returnDays > 1 ? 's' : ''} après la livraison.',
              style: const TextStyle(fontSize: 13, color: MmColors.inkMuted),
            ),
          if (moves.isNotEmpty) ..._movements(moves),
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

  List<Widget> _movements(List<MoneyMovement> moves) {
    int n(String f) => moves.where((x) => movementMatches(f, x)).length;
    final shown = moves.where((x) => movementMatches(_filter, x)).toList();
    const few = 6;
    return [
      const MoneyTitle('Mouvements'),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          spacing: 8,
          children: [
            for (final (id, label) in const [
              ('all', 'Tous'),
              ('sales', 'Ventes'),
              ('pending', 'En attente'),
              ('payouts', 'Retraits'),
              ('returns', 'Retours'),
            ])
              if (id == 'all' || n(id) > 0)
                ChoiceChip(
                  key: ValueKey('moves-$id'),
                  label: Text(id == 'pending' ? '$label ${n(id)}' : label),
                  selected: _filter == id,
                  onSelected: (_) => setState(() {
                    _filter = id;
                    _all = false;
                  }),
                ),
          ],
        ),
      ),
      MmPanel(
        children: [
          for (final (i, x) in (_all ? shown : shown.take(few)).indexed) _Movement(x, first: i == 0),
          if (shown.length > few)
            TextButton(
              key: const ValueKey('moves-more'),
              onPressed: () => setState(() => _all = !_all),
              child: Text(_all ? 'Voir moins' : 'Voir les ${shown.length} mouvements'),
            ),
        ],
      ),
    ];
  }
}

/// En attente et déjà retiré, à côté du disponible (maquette L4-2).
class _Amounts extends StatelessWidget {
  const _Amounts({required this.money});

  final SellerMoney money;

  @override
  Widget build(BuildContext context) {
    Widget amount(String key, String label, int v, String hint, Color bar) => Expanded(
      child: Container(
        padding: const EdgeInsets.only(left: 12),
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: bar, width: 3)),
        ),
        child: DefaultTextStyle.merge(
          style: const TextStyle(fontSize: 13, color: Colors.white),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  mmF(v),
                  key: ValueKey(key),
                  style: const TextStyle(fontFamily: MmFonts.heading, fontSize: 18, fontWeight: FontWeight.w700),
                ),
              ),
              Text(hint),
            ],
          ),
        ),
      ),
    );
    return Row(
      spacing: 12,
      children: [
        amount('hero-pending', 'En attente', money.pendingFcfa, 'Bientôt disponible', MmColors.brandYellow),
        amount('hero-paid', 'Déjà retiré', money.paidFcfa, 'Depuis l’ouverture', Colors.white),
      ],
    );
  }
}

class _Movement extends StatelessWidget {
  const _Movement(this.m, {required this.first});

  final MoneyMovement m;
  final bool first;

  @override
  Widget build(BuildContext context) {
    final waiting = m.heldByReturn || m.awaitingClient || m.availableAt != null;
    final (icon, tone) = switch (m.kind) {
      'payout' || 'payout_back' => (Icons.outbox_outlined, MmTone.mute),
      'return' || 'correction' => (Icons.assignment_return_outlined, MmTone.bad),
      'settlement' => (Icons.payments_outlined, MmTone.ok),
      _ => (Icons.inventory_2_outlined, waiting ? MmTone.wait : MmTone.ok),
    };
    final state = m.heldByReturn
        ? 'Retour en cours'
        : waiting
        ? 'En attente'
        : m.kind == 'payout' && m.payoutStatus == 'requested'
        ? 'En cours'
        : null;
    return MmPanelRow(
      key: ValueKey('move-${m.id}'),
      divider: !first,
      leading: MmToneIcon(icon, tone: tone, size: 40),
      title: Text(movementTitle(m), maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: movementDetail(m),
      trailing: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            '${m.amountFcfa > 0 ? '+' : ''}${mmF(m.amountFcfa)}',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: m.amountFcfa > 0 ? MmPillKind.ok.foreground : MmColors.ink,
            ),
          ),
          if (state != null) Text(state, style: TextStyle(fontSize: 12.5, color: MmPillKind.warn.foreground)),
        ],
      ),
      pill: const Icon(Icons.chevron_right, size: 20, color: MmColors.inkMuted),
      onTap: () => openMovement(
        context,
        m,
        m.kind.startsWith('payout')
            ? 'Retrait ${m.payoutNumber}'
            : m.orderNumber == null
            ? movementTitle(m)
            : '${m.kind == 'order'
                  ? 'Vente'
                  : m.kind == 'return'
                  ? 'Retour'
                  : 'Correction'} ${m.orderNumber}',
      ),
    );
  }
}

String movementTitle(MoneyMovement m) => switch (m.kind) {
  'payout' => 'Retrait sur ${moneyMethodLabel(m.payoutMethod ?? '')}',
  'payout_back' => 'Retrait non envoyé',
  'settlement' => 'Votre règlement à BurkiBuy',
  _ => m.title ?? m.orderNumber ?? 'Vente',
};

/// « Vente, 29/12 à 19:54 ».
String movementDetail(MoneyMovement m) {
  final at = mmDateTimeShort(m.createdAt).replaceFirst(' · ', ' à ');
  return switch (m.kind) {
    'order' => m.cashFcfa > 0 ? 'Vente en espèces, $at' : 'Vente, $at',
    'return' => 'Retour, $at',
    'correction' => 'Montant recalculé, $at',
    _ => at,
  };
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

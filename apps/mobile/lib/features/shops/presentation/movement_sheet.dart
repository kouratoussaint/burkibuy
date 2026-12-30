import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/format/date_time.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../../design_system/tokens.g.dart';
import '../../exports/payout_receipt.dart' show sharePayoutReceipt;
import '../../orders/presentation/order_parts.dart' show AmountLine, mmF;
import '../admin/market_widgets.dart' show MarketThumb;
import '../seller_money.dart';
import '../shop_options.dart';
import '../shops.dart';
import 'options/option_parts.dart';
import 'seller_order_page.dart';
import 'seller_payouts_page.dart';

const _muted = TextStyle(fontSize: 13, color: MmColors.inkMuted);

/// Détail d'un mouvement : une vente ou un retrait (maquettes L4-3 et L4-4).
Future<void> openMovement(BuildContext context, MoneyMovement m, String title) =>
    showOptionSheet<void>(context, title, (_) => _Detail(id: m.id));

class _Detail extends ConsumerWidget {
  const _Detail({required this.id});

  final int id;

  @override
  Widget build(BuildContext context, WidgetRef ref) => switch (ref.watch(movementProvider(id))) {
    AsyncValue(value: final d?) =>
      d.payout != null
          ? _Payout(d: d, p: d.payout!)
          : d.text('order_id') != null
          ? _Sale(d: d)
          : Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    mmF(d.fcfa('amount')),
                    style: const TextStyle(fontFamily: MmFonts.heading, fontSize: 28, fontWeight: FontWeight.w700),
                  ),
                  Text(mmDateTime(d.at('created_at')!), style: _muted),
                ],
              ),
            ),
    AsyncError(:final error) => MmErrorState(
      message: mmErrorMessage(error, 'Chargement impossible.'),
      onRetry: () => ref.invalidate(movementProvider(id)),
    ),
    _ => const Padding(padding: EdgeInsets.only(bottom: 24), child: MmSkeleton(height: 220, radius: 12)),
  };
}

class _Box extends StatelessWidget {
  const _Box({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    decoration: BoxDecoration(color: MmColors.surfaceMuted, borderRadius: BorderRadius.circular(MmRadius.lg)),
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 8, children: children),
  );
}

/// Étapes datées, la suivante en gris.
class _Steps extends StatelessWidget {
  const _Steps(this.steps);

  final List<({String title, String detail, bool done})> steps;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final (i, s) in steps.indexed)
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Column(
                children: [
                  Icon(
                    s.done ? Icons.check_circle : Icons.circle_outlined,
                    size: 20,
                    color: s.done ? MmColors.primary : MmColors.disabled,
                  ),
                  if (i < steps.length - 1)
                    Expanded(child: Container(width: 2, color: s.done ? MmColors.primary : MmColors.border)),
                ],
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.title,
                        style: TextStyle(fontWeight: FontWeight.w600, color: s.done ? MmColors.ink : MmColors.inkMuted),
                      ),
                      Text(s.detail, style: _muted),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
    ],
  );
}

String _methods(List<String> codes) => codes
    .map(
      (m) => switch (m) {
        'orange_money' => 'Orange Money',
        'moov_money' => 'Moov Money',
        'cash' => 'espèces',
        _ => 'mobile money',
      },
    )
    .toSet()
    .join(' et ');

class _Sale extends StatelessWidget {
  const _Sale({required this.d});

  final MovementDetail d;

  @override
  Widget build(BuildContext context) {
    final code = d.fcfa('code');
    final sale = d.kind == 'order';
    final paid = d.at('paid_at'), handed = d.at('handed_at'), free = d.at('free_at');
    final ready = d.flag('free');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        for (final i in d.items)
          Row(
            spacing: 12,
            children: [
              MarketThumb(path: i.thumb, size: 52),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(i.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text(['${i.quantity} article${i.quantity > 1 ? 's' : ''}', ?i.detail].join(', '), style: _muted),
                  ],
                ),
              ),
            ],
          ),
        _Box(
          children: [
            AmountLine(sale ? 'Prix des articles' : 'Ventes', d.fcfa('sales') + code),
            if (code > 0) AmountLine('Votre code ${d.text('code') ?? ''}', -code),
            AmountLine('Commission de BurkiBuy, ${rateLabel(d.rate)}', -d.fcfa('commission')),
            if (d.fcfa('delivery') != 0)
              AmountLine(
                d.fcfa('delivery') < 0
                    ? 'Livraison offerte, à votre charge'
                    : 'Livraison payée par BurkiBuy, pour votre livreur',
                d.fcfa('delivery'),
              ),
            if (d.fcfa('cash') > 0) AmountLine('Déjà reçu en espèces', -d.fcfa('cash')),
            const Divider(height: 1, color: MmColors.border),
            AmountLine(
              d.fcfa('cash') > 0 || !sale ? 'Sur votre compte' : 'Vous gagnez',
              d.fcfa('amount'),
              strong: true,
            ),
          ],
        ),
        if (d.fcfa('delivery_fee') > 0)
          Text('Livraison, ${mmF(d.fcfa('delivery_fee'))} : pour le livreur, hors de votre argent.', style: _muted),
        if (sale)
          _Steps([
            if (paid != null) (title: 'Payée, ${_methods(d.methods)}', detail: mmDateTime(paid), done: true),
            (
              title: 'Remise au client',
              detail: handed == null ? 'Pas encore' : mmDateTime(handed),
              done: handed != null,
            ),
            if (free != null)
              (
                title: d.flag('held_by_return') ? 'En attente : retour en cours' : 'Argent disponible',
                detail: ready
                    ? mmDateTime(free)
                    : d.flag('held_by_return')
                    ? 'Dès que le retour est réglé'
                    : d.flag('release_on_confirm')
                    ? 'Dès que le client confirme la réception, au plus tard le ${mmDate(free)}'
                    : 'Le ${mmDate(free)}',
                done: ready && !d.flag('held_by_return'),
              ),
          ]),
        MmButton(
          key: const ValueKey('movement-order'),
          label: 'Voir la commande',
          onPressed: () {
            final router = GoRouter.of(context);
            Navigator.pop(context);
            router.push(SellerOrderPage.routeFor(d.text('order_id')!));
          },
        ),
      ],
    );
  }
}

class _Payout extends ConsumerWidget {
  const _Payout({required this.d, required this.p});

  final MovementDetail d;
  final SellerPayout p;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final back = p.status == 'refused' || p.status == 'cancelled';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        Text(
          mmF(p.amountFcfa),
          textAlign: TextAlign.center,
          style: const TextStyle(fontFamily: MmFonts.heading, fontSize: 30, fontWeight: FontWeight.w700),
        ),
        Center(
          child: switch (p.status) {
            'paid' => const MmStatusPill(label: 'Envoyé', kind: MmPillKind.ok),
            'requested' => const MmStatusPill(label: 'En cours', kind: MmPillKind.warn),
            'refused' => const MmStatusPill(label: 'Refusé', kind: MmPillKind.bad),
            _ => const MmStatusPill(label: 'Annulé', kind: MmPillKind.mute),
          },
        ),
        _Box(
          children: [
            for (final (l, v) in [
              ('Compte', '${moneyMethodLabel(p.method)}, ${localPhone(p.phone)}'),
              ('Au nom de', p.holder),
              ('Numéro du retrait', p.number),
              if (p.reference != null) ('Référence', p.reference!),
              if (!back) ('Restait disponible', mmF((d.payoutJson!['left_fcfa'] as num).toInt())),
              if (p.reason != null) ('Motif', p.reason!),
            ])
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 12,
                children: [
                  Expanded(flex: 2, child: Text(l)),
                  Expanded(
                    flex: 3,
                    child: Text(
                      v,
                      textAlign: TextAlign.right,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
          ],
        ),
        _Steps([
          (title: 'Demandé', detail: mmDateTime(p.requestedAt), done: true),
          if (!back)
            (
              title: 'Envoyé',
              detail: p.status == 'paid' && p.decidedAt != null
                  ? mmDateTime(p.decidedAt!)
                  : 'Au plus tard le ${mmDateTime(p.dueAt)}',
              done: p.status == 'paid',
            )
          else if (p.decidedAt != null)
            (
              title: p.status == 'refused' ? 'Refusé, l’argent est revenu' : 'Annulé, l’argent est revenu',
              detail: mmDateTime(p.decidedAt!),
              done: true,
            ),
        ]),
        if (p.status == 'paid')
          MmButton(
            key: const ValueKey('payout-receipt'),
            label: 'Télécharger le reçu',
            icon: Icons.file_download_outlined,
            onPressed: () async {
              try {
                await sharePayoutReceipt(p, shop: ref.read(myShopProvider).value?.name ?? '');
              } catch (e) {
                if (context.mounted) {
                  MmToast.show(context, mmErrorMessage(e, 'Reçu impossible.'), kind: MmBannerKind.error);
                }
              }
            },
          )
        else
          MmButton(
            label: 'Mes retraits',
            onPressed: () {
              final router = GoRouter.of(context);
              Navigator.pop(context);
              router.push(SellerPayoutsPage.route);
            },
          ),
      ],
    );
  }
}

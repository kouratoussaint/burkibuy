import '../../admin/presentation/peek.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../payments/mobile_money_widgets.dart';
import 'checkout_page.dart' show ordersRepositoryProvider;

import '../../../core/format/date_time.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../../design_system/tokens.g.dart';
import '../../shops/presentation/shop_widgets.dart' show ShopLogo, writeToBurkiBuy;
import '../data/orders_repository.dart';

/// Éléments communs aux écrans des commandes par vendeur (maquettes V2 validées le 25/12/2026) : client, vendeur et
/// console montrent la même frise, les mêmes états et les mêmes montants.

/// « 18 000 F » (espaces insécables).
String mmF(int v) => '${v < 0 ? '−' : ''}${mmAmount(v.abs())}\u00A0F';

/// État court d'une partie de commande.
String partStatusLabel(String s) => switch (s) {
  'received' => 'À confirmer',
  'approved' || 'production_preparation' => 'Confirmée',
  'ready' => 'Prête',
  'ready_for_pickup' => 'Prête au retrait',
  'out_for_delivery' => 'En route',
  'delivery_failed' => 'À relivrer',
  _ => orderStatusLabel(s),
};

MmPillKind partStatusKind(String s) => switch (s) {
  'received' || 'delivery_failed' => MmPillKind.warn,
  'cancelled' || 'returned' => MmPillKind.bad,
  'ready' || 'ready_for_pickup' || 'delivered' || 'collected' => MmPillKind.ok,
  'closed' => MmPillKind.mute,
  _ => MmPillKind.info,
};

bool partIsDone(String s) => const {'delivered', 'collected', 'closed'}.contains(s);
bool partIsOpen(String s) => !partIsDone(s) && s != 'cancelled' && s != 'returned';

/// Heure le jour même, date les autres jours.
String partMoment(DateTime d, {DateTime? now}) =>
    DateUtils.isSameDay(d.toLocal(), now ?? DateTime.now()) ? mmTime(d) : mmDate(d).substring(0, 5);

/// « 40 min », « 1 h 40 », « 3 jours » écoulés depuis [since].
String waitingFor(DateTime since, {DateTime? now}) {
  final d = (now ?? DateTime.now()).difference(since);
  if (d.inMinutes < 60) return '${d.inMinutes < 1 ? 1 : d.inMinutes} min';
  if (d.inHours >= 48) return '${d.inDays} jours';
  final m = d.inMinutes % 60;
  return '${d.inHours} h${m == 0 ? '' : ' ${m.toString().padLeft(2, '0')}'}';
}

/// Logo, nom, précision et état d'un vendeur.
class ShopHeader extends StatelessWidget {
  const ShopHeader({
    super.key,
    required this.name,
    this.logoPath,
    this.subtitle,
    this.trailing,
    this.size = 40,
    this.shopId,
    this.side = PeekSide.client,
  });

  /// Donné : le nom ouvre l'aperçu de la boutique.
  final String? shopId;
  final PeekSide side;
  final String name;
  final String? logoPath;
  final String? subtitle;
  final Widget? trailing;
  final double size;

  @override
  Widget build(BuildContext context) => PeekScope(
    child: Row(
      children: [
        ShopLogo(name: name, path: logoPath, size: size),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PeekName(
                name,
                type: PeekType.shop,
                id: shopId,
                side: side,
                maxLines: 2,
                style: const TextStyle(fontFamily: MmFonts.heading, fontSize: 15, fontWeight: FontWeight.w600),
              ),
              if (subtitle != null)
                Text(
                  subtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, color: MmColors.inkMuted),
                ),
            ],
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: 8), trailing!],
      ],
    ),
  );
}

/// Frise horizontale : confirmée, prête, en route, livrée (ou retirée). Étape en cours en jaune.
class PartSteps extends StatelessWidget {
  const PartSteps({super.key, required this.status, required this.pickup, required this.times, this.now});

  final String status;
  final bool pickup;

  /// Date de chaque statut atteint.
  final Map<String, DateTime> times;
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    if (status == 'cancelled' || status == 'returned') return const SizedBox.shrink();
    final steps = [
      (status == 'received' ? 'À confirmer' : 'Confirmée', times['approved']),
      ('Prête', times['ready'] ?? times['ready_for_pickup']),
      if (!pickup) ('En route', times['out_for_delivery']),
      (pickup ? 'Retirée' : 'Livrée', times['delivered'] ?? times['collected']),
    ];
    final last = steps.length - 1;
    final current = partIsDone(status)
        ? last
        : switch (status) {
            'ready' || 'ready_for_pickup' => 1,
            'out_for_delivery' || 'delivery_failed' => 2,
            _ => 0,
          };
    return MmSteps(steps: steps, current: current, finished: partIsDone(status), now: now);
  }
}

/// Frise d'étapes : faites en vert, celle en cours en jaune, les suivantes en gris.
class MmSteps extends StatelessWidget {
  const MmSteps({super.key, required this.steps, required this.current, this.finished = false, this.now});

  /// Libellé et date de chaque étape.
  final List<(String, DateTime?)> steps;
  final int current;
  final bool finished;
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final last = steps.length - 1;
    bool done(int i) => i < current || finished;
    Widget line(bool visible, bool on) => Expanded(
      child: Container(height: 2, color: !visible ? Colors.transparent : (on ? MmColors.primary : MmColors.border)),
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (i, (label, at)) in steps.indexed)
          Expanded(
            child: Semantics(
              label:
                  '$label : ${done(i)
                      ? 'fait'
                      : i == current
                      ? 'en cours'
                      : 'à venir'}',
              excludeSemantics: true,
              child: Column(
                children: [
                  Row(
                    children: [
                      line(i > 0, i <= current),
                      Container(
                        width: 24,
                        height: 24,
                        margin: const EdgeInsets.symmetric(horizontal: 2),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: done(i)
                              ? MmColors.primary
                              : i == current
                              ? MmColors.brandYellow
                              : MmColors.tile,
                          border: done(i) || i == current ? null : Border.all(color: const Color(0xFFD1D5DB), width: 2),
                        ),
                        child: done(i) ? const Icon(Icons.check, size: 15, color: MmColors.onPrimary) : null,
                      ),
                      line(i < last, i < current),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    label,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: i == current ? FontWeight.w700 : FontWeight.w500,
                      color: i <= current ? MmColors.ink : MmColors.inkMuted,
                    ),
                  ),
                  if (at != null && i <= current)
                    Text(
                      partMoment(at, now: now),
                      style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Message court sur fond de couleur, avec son icône.
class PartNotice extends StatelessWidget {
  const PartNotice({super.key, required this.icon, required this.text, this.kind = MmPillKind.ok});

  final IconData icon;
  final String text;
  final MmPillKind kind;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
    decoration: BoxDecoration(color: kind.background, borderRadius: BorderRadius.circular(MmRadius.md)),
    child: Row(
      children: [
        Icon(icon, size: 18, color: kind.foreground),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, height: 1.35, color: kind.foreground),
          ),
        ),
      ],
    ),
  );
}

/// « Libellé … montant ».
class AmountLine extends StatelessWidget {
  const AmountLine(this.label, this.value, {super.key, this.strong = false, this.color, this.valueKey});

  final String label;

  /// Vide : montant pas encore connu.
  final int? value;
  final bool strong;
  final Color? color;
  final Key? valueKey;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          label,
          style: TextStyle(
            fontSize: strong ? 16 : 14,
            fontWeight: strong ? FontWeight.w700 : FontWeight.w400,
            color: color ?? (strong ? MmColors.ink : MmColors.inkMuted),
          ),
        ),
      ),
      const SizedBox(width: 12),
      Text(
        value == null ? '…' : mmF(value!),
        key: valueKey,
        style: TextStyle(fontSize: strong ? 16 : 14, fontWeight: FontWeight.w700, color: color),
      ),
    ],
  );
}

/// « Payer cette partie par mobile money » : ouvre le paiement de cette seule partie (maquette P-Capture, 29/12/2026).
class PartPayButton extends StatelessWidget {
  const PartPayButton({super.key, required this.part, required this.onPaid});

  final OrderDetail part;
  final VoidCallback onPaid;

  /// Montant restant à payer pour cette partie ; rien quand une capture est déjà en vérification.
  static int? dueOf(OrderDetail p) {
    final due = p.balanceFcfa ?? p.dueFcfa;
    if (due <= 0 || p.partProofFcfa != null || const {'cancelled', 'closed'}.contains(p.status)) return null;
    return due;
  }

  @override
  Widget build(BuildContext context) {
    final due = dueOf(part);
    if (due == null) return const SizedBox.shrink();
    return OutlinedButton.icon(
      key: ValueKey('pay-part-${part.part}'),
      style: OutlinedButton.styleFrom(
        foregroundColor: MmColors.ink,
        minimumSize: const Size.fromHeight(48),
        side: const BorderSide(color: Color(0xFFD1D5DB)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(MmRadius.md)),
        textStyle: const TextStyle(fontFamily: MmFonts.heading, fontSize: 15, fontWeight: FontWeight.w600),
      ),
      icon: const Icon(Icons.phone_android, size: 20),
      label: Text(part.awaitingPayment ? 'Payer ${mmF(due)}' : 'Payer cette partie par mobile money'),
      onPressed: () async {
        await Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => Scaffold(
              backgroundColor: MmColors.surfaceMuted,
              appBar: AppBar(title: Text('Payer ${part.shop.name}')),
              body: ListView(
                padding: const EdgeInsets.all(MmSizes.pageGutter),
                children: [
                  MobileMoneyPayment(
                    orderId: part.id,
                    amountFcfa: due,
                    orderNumber: part.number,
                    title: '${mmF(due)} à payer',
                    subtitle: part.awaitingPayment
                        ? '${part.number}, ${part.shop.name}. BurkiBuy vérifie la capture, puis envoie la commande à la boutique.'
                        : '${part.number}, ${part.shop.name}.',
                    courierFcfa: part.courierFeeFcfa,
                  ),
                  const SizedBox(height: MmSpace.s3),
                  PaymentProofsList(orderId: part.id),
                ],
              ),
            ),
          ),
        );
        onPaid();
      },
    );
  }
}

/// « Vous avez bien reçu ? » (maquette P-Recu, 29/12/2026) : confirme la réception et les espèces payées au vendeur.
class ReceiptConfirmCard extends ConsumerStatefulWidget {
  const ReceiptConfirmCard({super.key, required this.part, required this.onConfirmed});

  final OrderDetail part;
  final VoidCallback onConfirmed;

  @override
  ConsumerState<ReceiptConfirmCard> createState() => _ReceiptConfirmCardState();
}

class _ReceiptConfirmCardState extends ConsumerState<ReceiptConfirmCard> {
  bool _busy = false;

  Future<void> _confirm() async {
    setState(() => _busy = true);
    try {
      await ref.read(ordersRepositoryProvider).confirmReceived(widget.part.id);
      if (mounted) MmToast.show(context, 'Merci, c’est confirmé.', kind: MmBannerKind.success);
      widget.onConfirmed();
    } catch (e) {
      if (mounted) {
        MmToast.show(context, mmErrorMessage(e, 'Confirmation impossible. Réessayez.'), kind: MmBannerKind.error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.part;
    if (!p.canConfirmReceipt) return const SizedBox.shrink();
    final cash = p.cashToConfirmFcfa;
    return Container(
      key: ValueKey('receipt-${p.part}'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: MmColors.primary, borderRadius: BorderRadius.circular(MmRadius.tile)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          const Text(
            'Vous avez bien reçu ?',
            style: TextStyle(
              fontFamily: MmFonts.heading,
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: MmColors.highlight,
            ),
          ),
          Text(
            cash > 0
                ? 'Confirmez la réception et les ${mmF(cash)} payés en espèces. ${p.shop.name} est payé plus vite.'
                : 'Confirmez la réception : ${p.shop.name} est payé plus vite.',
            style: const TextStyle(fontSize: 13.5, color: MmColors.onPrimary),
          ),
          FilledButton(
            key: ValueKey('confirm-receipt-${p.part}'),
            style: FilledButton.styleFrom(
              backgroundColor: MmColors.brandYellow,
              foregroundColor: MmColors.ink,
              minimumSize: const Size.fromHeight(52),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(MmRadius.md)),
              textStyle: const TextStyle(fontFamily: MmFonts.heading, fontSize: 15, fontWeight: FontWeight.w700),
            ),
            onPressed: _busy ? null : _confirm,
            child: Text(cash > 0 ? 'J’ai bien reçu et payé ${mmF(cash)}' : 'J’ai bien reçu'),
          ),
          TextButton(
            key: ValueKey('receipt-problem-${p.part}'),
            style: TextButton.styleFrom(foregroundColor: MmColors.onPrimary, minimumSize: const Size.fromHeight(44)),
            onPressed: () => writeToBurkiBuy(
              context,
              ref,
              'Bonjour BurkiBuy, j’ai un problème avec la commande ${p.number} de ${p.shop.name}.',
            ),
            child: const Text('Il y a un problème', style: TextStyle(decoration: TextDecoration.underline)),
          ),
          const Text(
            'Vous pourrez encore demander un retour pendant le délai de retour, même après avoir confirmé.',
            style: TextStyle(fontSize: 12.5, color: MmColors.onPrimary),
          ),
        ],
      ),
    );
  }
}

/// Partie payée à la commande, en attente : ce que le client doit savoir.
PartNotice? partPaymentNotice(OrderDetail p) {
  if (!p.awaitingPayment) return null;
  return p.partProofFcfa != null
      ? PartNotice(
          icon: Icons.schedule,
          text:
              'BurkiBuy vérifie votre capture de ${mmF(p.partProofFcfa!)}. La boutique reçoit la commande dès qu’elle est validée.',
          kind: MmPillKind.warn,
        )
      : const PartNotice(
          icon: Icons.account_balance_wallet_outlined,
          text: 'À payer maintenant : la boutique reçoit la commande une fois votre paiement vérifié.',
          kind: MmPillKind.warn,
        );
}

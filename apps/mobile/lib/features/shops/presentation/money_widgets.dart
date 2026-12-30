import '../../admin/presentation/peek.dart';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../payments/payment_logos.dart' show MobileMoneyLogo;

import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../../design_system/tokens.g.dart';
import '../../orders/presentation/order_parts.dart' show PartNotice, mmF;
import '../../payments/mobile_money.dart';
import '../../payments/mobile_money_widgets.dart' show ProofSheet;
import '../seller_money.dart';
import '../shops.dart';

/// Bandeau vert d'un montant : somme en jaune, précision en blanc.
class MoneyHero extends StatelessWidget {
  const MoneyHero({super.key, required this.label, required this.amountFcfa, required this.detail, this.child});

  final String label;
  final int amountFcfa;
  final String detail;
  final Widget? child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
    decoration: BoxDecoration(color: MmColors.primary, borderRadius: BorderRadius.circular(MmRadius.tile)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: const TextStyle(color: MmColors.onPrimary)),
        Text(
          mmF(amountFcfa),
          key: const ValueKey('hero-amount'),
          style: const TextStyle(
            fontFamily: MmFonts.heading,
            fontSize: 34,
            height: 1.25,
            fontWeight: FontWeight.w700,
            color: MmColors.highlight,
          ),
        ),
        Text(detail, style: const TextStyle(fontSize: 13, color: MmColors.onPrimary)),
        if (child != null) ...[const SizedBox(height: 14), child!],
      ],
    ),
  );
}

/// Titre d'un groupe de lignes.
class MoneyTitle extends StatelessWidget {
  const MoneyTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 4),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: const TextStyle(fontFamily: MmFonts.heading, fontSize: 16, fontWeight: FontWeight.w600),
      ),
    ),
  );
}

/// Lignes séparées par un filet, dans une même tuile.
class MoneyRows extends StatelessWidget {
  const MoneyRows({super.key, required this.rows});

  final List<({String title, String detail, Widget trailing, String? orderId})> rows;

  @override
  Widget build(BuildContext context) => MmTile(
    padding: const EdgeInsets.symmetric(horizontal: MmSizes.tilePadding, vertical: 4),
    children: [
      Column(
        children: [
          for (final (i, r) in rows.indexed) ...[
            if (i > 0) const Divider(height: 1, color: MmColors.border),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: PeekScope(
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          PeekName(r.title, type: PeekType.order, id: r.orderId, side: PeekSide.shop, maxLines: 2),
                          Text(r.detail, style: const TextStyle(fontSize: 13, color: MmColors.inkMuted)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    r.trailing,
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    ],
  );
}

/// Opérateur, nom du compte, numéro à copier.
class PhoneToCopy extends StatelessWidget {
  const PhoneToCopy({super.key, required this.method, required this.holder, required this.number});

  final String method;
  final String holder;
  final String number;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      MobileMoneyLogo(code: method, size: 36),
      const SizedBox(width: 10),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(moneyMethodLabel(method), style: const TextStyle(fontWeight: FontWeight.w700)),
            Text('Au nom de $holder', style: const TextStyle(fontSize: 13, color: MmColors.inkMuted)),
          ],
        ),
      ),
      const SizedBox(width: 8),
      Text(number, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
      const SizedBox(width: 12),
      IconButton.outlined(
        key: ValueKey('copy-$method'),
        tooltip: 'Copier le numéro ${moneyMethodLabel(method)}',
        style: IconButton.styleFrom(
          foregroundColor: MmColors.ink,
          fixedSize: const Size.square(44),
          side: const BorderSide(color: Color(0xFFD1D5DB)),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
        onPressed: () async {
          await Clipboard.setData(ClipboardData(text: number.replaceAll(' ', '')));
          if (context.mounted) MmToast.show(context, 'Numéro copié.', kind: MmBannerKind.success);
        },
        icon: const Icon(Icons.copy, size: 18),
      ),
    ],
  );
}

/// « Régler par mobile money » : numéros de BurkiBuy, envoi de la capture, état de la dernière capture.
class SettleTile extends ConsumerWidget {
  const SettleTile({super.key, required this.money, required this.shopId});

  final SellerMoney money;
  final String shopId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final methods = (ref.watch(mobileMoneyMethodsProvider).value ?? const []).where((m) => m.enabled).toList();
    final last = money.settlement;
    return MmTile(
      title: 'Régler par mobile money',
      icon: Icons.phone_android,
      children: [
        for (final (i, m) in methods.indexed) ...[
          if (i > 0) const Divider(height: 1, color: MmColors.border),
          PhoneToCopy(method: m.code, holder: m.holder ?? 'BurkiBuy', number: m.localNumber),
        ],
        if (last != null && last.status == 'pending')
          PartNotice(icon: Icons.hourglass_top, text: 'Capture de ${mmF(last.amountFcfa)} en cours de vérification.')
        else ...[
          if (last != null && last.status == 'rejected')
            PartNotice(
              icon: Icons.warning_amber_rounded,
              kind: MmPillKind.bad,
              text: 'Capture refusée : ${last.reason ?? 'envoyez-la de nouveau'}.',
            ),
          MmButton(
            key: const ValueKey('send-settlement'),
            label: 'Envoyer la capture',
            icon: Icons.photo_camera_outlined,
            variant: MmButtonVariant.secondary,
            onPressed: methods.isEmpty
                ? null
                : () => showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    showDragHandle: true,
                    backgroundColor: MmColors.tile,
                    builder: (_) => ProofSheet(
                      orderId: '',
                      methods: methods,
                      amountFcfa: money.debtFcfa,
                      onSend: (method, amount, image) async {
                        final ext = image.extension.toLowerCase();
                        await ref
                            .read(sellerMoneyRepositoryProvider)
                            .settle(
                              shopId,
                              amountFcfa: amount,
                              method: method,
                              proof: PickedPhoto(image.bytes, const {'png', 'webp'}.contains(ext) ? ext : 'jpg'),
                            );
                        ref.invalidate(sellerMoneyProvider);
                      },
                    ),
                  ),
          ),
        ],
      ],
    );
  }
}

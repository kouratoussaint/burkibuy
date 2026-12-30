import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../payments/payment_logos.dart' show MobileMoneyLogo;

import '../../../core/format/date_time.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../../design_system/tokens.g.dart';
import '../../orders/presentation/order_parts.dart';
import '../seller_money.dart';
import 'money_widgets.dart';

/// Retrait en cours et retraits passés (maquette V3-M-MesVersements).
class SellerPayoutsPage extends ConsumerStatefulWidget {
  const SellerPayoutsPage({super.key});

  static const route = '/ma-boutique/retraits';

  @override
  ConsumerState<SellerPayoutsPage> createState() => _SellerPayoutsPageState();
}

class _SellerPayoutsPageState extends ConsumerState<SellerPayoutsPage> {
  bool _busy = false;

  Future<void> _cancel(SellerPayout p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Annuler la demande ?'),
        content: Text('${mmF(p.amountFcfa)} reviennent dans votre argent disponible.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Garder')),
          TextButton(
            key: const ValueKey('cancel-confirm'),
            style: TextButton.styleFrom(foregroundColor: MmPillKind.bad.foreground),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Annuler la demande'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(sellerMoneyRepositoryProvider).cancel(p.id);
      if (mounted) MmToast.show(context, 'Demande annulée.', kind: MmBannerKind.success);
    } catch (e) {
      if (mounted) MmToast.show(context, mmErrorMessage(e, 'Action impossible.'), kind: MmBannerKind.error);
    } finally {
      ref
        ..invalidate(sellerPayoutsProvider)
        ..invalidate(sellerMoneyProvider);
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(sellerPayoutsProvider);
    final all = data.value;
    final open = all?.where((p) => p.open).firstOrNull;
    final past = all?.where((p) => !p.open).toList() ?? const <SellerPayout>[];
    return Scaffold(
      appBar: AppBar(title: const Text('Mes retraits')),
      body: all == null
          ? (data.hasError
                ? MmErrorState(
                    message: mmErrorMessage(data.error!, 'Chargement impossible.'),
                    onRetry: () => ref.invalidate(sellerPayoutsProvider),
                  )
                : const MmListSkeleton(rows: 4, thumbnail: false))
          : all.isEmpty
          ? const MmEmptyState(
              icon: Icons.payments_outlined,
              title: 'Aucun retrait',
              message: 'Demandez-en un depuis « Mon argent ».',
            )
          : RefreshIndicator(
              color: MmColors.primary,
              onRefresh: () => ref.refresh(sellerPayoutsProvider.future).then((_) {}, onError: (_) {}),
              child: ListView(
                padding: const EdgeInsets.all(MmSizes.pageGutter),
                children: [
                  if (open != null) ...[_open(open), const SizedBox(height: 12)],
                  if (past.isNotEmpty) ...[
                    const MoneyTitle('Historique'),
                    const SizedBox(height: 12),
                    MoneyRows(
                      rows: [
                        for (final p in past)
                          (
                            orderId: null,
                            title: mmF(p.amountFcfa),
                            detail: switch (p.status) {
                              'paid' => '${mmDateTime(p.decidedAt!)}, réf. ${p.reference}',
                              'refused' => '${mmDate(p.decidedAt!)}, ${p.reason}',
                              _ => mmDate(p.decidedAt!),
                            },
                            trailing: switch (p.status) {
                              'paid' => const MmStatusPill(label: 'Envoyé', kind: MmPillKind.ok),
                              'refused' => const MmStatusPill(label: 'Refusé', kind: MmPillKind.bad),
                              _ => const MmStatusPill(label: 'Annulé'),
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (past.any((p) => p.status == 'refused'))
                      const Text(
                        'Une demande de retrait refusée revient dans votre argent disponible.',
                        style: TextStyle(fontSize: 13, color: MmColors.inkMuted),
                      ),
                  ],
                ],
              ),
            ),
    );
  }

  Widget _open(SellerPayout p) {
    final late = p.dueAt.isBefore(DateTime.now());
    return MmTile(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    mmF(p.amountFcfa),
                    style: const TextStyle(fontFamily: MmFonts.heading, fontSize: 22, fontWeight: FontWeight.w700),
                  ),
                  Row(
                    spacing: 6,
                    children: [
                      MobileMoneyLogo(code: p.method, size: 20),
                      Flexible(
                        child: Text(
                          '${moneyMethodLabel(p.method)}, ${localPhone(p.phone)}',
                          style: const TextStyle(fontSize: 13, color: MmColors.inkMuted),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const MmStatusPill(label: 'En cours', kind: MmPillKind.info),
          ],
        ),
        MmSteps(steps: [('Demandé', p.requestedAt), ('Envoyé', null)], current: 1),
        PartNotice(
          icon: Icons.schedule,
          kind: late ? MmPillKind.warn : MmPillKind.ok,
          text: late ? 'BurkiBuy est en retard : l’équipe est prévenue.' : 'Au plus tard le ${mmDateTime(p.dueAt)}.',
        ),
        if (p.canCancel)
          MmButton(
            key: const ValueKey('cancel-payout'),
            label: 'Annuler la demande',
            variant: MmButtonVariant.secondary,
            onPressed: _busy ? null : () => _cancel(p),
          )
        else
          const Text(
            'BurkiBuy prépare l’envoi : la demande ne peut plus être annulée.',
            style: TextStyle(fontSize: 13, color: MmColors.inkMuted),
          ),
      ],
    );
  }
}

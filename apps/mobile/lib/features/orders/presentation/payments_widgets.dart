import 'package:flutter/services.dart';

import '../../../core/format/date_time.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../payments/payment_logos.dart';

import '../../../core/feedback/feedback.dart';

import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/tokens.g.dart';
import '../../catalog/data/catalog_repository.dart';
import '../../../core/ids.dart';
import '../../pricing/data/pricing_repository.dart' show fcfa;
import '../data/orders_repository.dart';
import '../data/payments_repository.dart';
import '../../exports/export_widgets.dart';

final paymentsRepositoryProvider = Provider<PaymentsRepository>(
  (ref) => PaymentsRepository(ref.watch(supabaseClientProvider)),
);

String paymentDate(DateTime d) => mmDateTime(d);

/// Fenêtre « Encaisser » : montant (reste à payer proposé), moyen, référence et note facultatives.
/// Renvoie le numéro de reçu, ou null si l'encaissement n'est pas fait.
Future<String?> showRecordPaymentSheet(
  BuildContext context, {
  required String orderId,
  required String orderNumber,
  required int balanceFcfa,
}) => showModalBottomSheet<String>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  backgroundColor: MmColors.tile,
  builder: (_) => _RecordSheet(orderId: orderId, orderNumber: orderNumber, balance: balanceFcfa),
);

class _RecordSheet extends ConsumerStatefulWidget {
  const _RecordSheet({required this.orderId, required this.orderNumber, required this.balance});

  final String orderId;
  final String orderNumber;
  final int balance;

  @override
  ConsumerState<_RecordSheet> createState() => _RecordSheetState();
}

class _RecordSheetState extends ConsumerState<_RecordSheet> {
  // Même clé pour les nouveaux essais de cette fenêtre : jamais deux encaissements pour un seul paiement.
  final _key = newAssetId();
  late final _amount = TextEditingController(text: '${widget.balance}');
  final _reference = TextEditingController();
  final _note = TextEditingController();
  PaymentMethod _method = PaymentMethod.cash;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_amount, _reference, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final amount = int.tryParse(_amount.text.replaceAll(RegExp(r'\s'), ''));
    if (amount == null || amount <= 0) {
      setState(() => _error = 'Indiquez le montant reçu.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final receipt = await ref
          .read(paymentsRepositoryProvider)
          .record(
            widget.orderId,
            amountFcfa: amount,
            method: _method,
            idempotencyKey: _key,
            reference: _reference.text.trim().isEmpty ? null : _reference.text.trim(),
            note: _note.text.trim().isEmpty ? null : _note.text.trim(),
          );
      ref.read(feedbackProvider).fire(MmSound.cash, MmHaptic.success);
      if (mounted) Navigator.pop(context, receipt);
    } on CatalogFailure catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        MmSizes.pageGutter,
        0,
        MmSizes.pageGutter,
        MediaQuery.viewInsetsOf(context).bottom + MmSpace.s4,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Encaisser ${widget.orderNumber}', style: text.titleLarge),
            Text('Reste à payer : ${fcfa(widget.balance)}', style: text.bodyMedium?.copyWith(color: MmColors.inkMuted)),
            const SizedBox(height: MmSpace.s3),
            if (_error != null) ...[
              MmBanner(kind: MmBannerKind.error, message: _error!),
              const SizedBox(height: MmSpace.s3),
            ],
            TextField(
              key: const ValueKey('payment-amount'),
              controller: _amount,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(labelText: 'Montant reçu (FCFA)'),
            ),
            const SizedBox(height: MmSpace.s3),
            Wrap(
              spacing: MmSpace.s2,
              children: [
                for (final m in PaymentMethod.selectable)
                  ChoiceChip(
                    avatar: PaymentLogos.of(m.code) == null ? null : MobileMoneyLogo(code: m.code, size: 20),
                    label: Text(m.label),
                    selected: _method == m,
                    onSelected: (_) => setState(() => _method = m),
                  ),
              ],
            ),
            const SizedBox(height: MmSpace.s3),
            TextField(
              controller: _reference,
              maxLength: 80,
              decoration: const InputDecoration(labelText: 'Référence de la transaction (facultatif)'),
            ),
            TextField(
              controller: _note,
              maxLength: 300,
              decoration: const InputDecoration(labelText: 'Note (facultatif)'),
            ),
            const SizedBox(height: MmSpace.s2),
            MmButton(label: 'Enregistrer l’encaissement', loading: _saving, onPressed: _saving ? null : _save),
          ],
        ),
      ),
    );
  }
}

/// Paiements d'une commande : reçus, payé, reste à payer ; pour l'équipe, « Encaisser » et « Annuler ».
class PaymentsTile extends ConsumerWidget {
  const PaymentsTile({super.key, required this.order, this.staff = false, this.onChanged});

  final OrderDetail order;
  final bool staff;
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final muted = text.bodySmall?.copyWith(color: MmColors.inkMuted);
    final perms = staff ? (ref.watch(myPermissionsProvider).value ?? const <String>{}) : const <String>{};
    final balance = order.balanceFcfa ?? (order.dueFcfa - order.paidFcfa);
    final canRecord = perms.contains('payments.record') && balance > 0 && order.status != 'cancelled';
    final canVoid = perms.contains('payments.void');

    Future<void> record() async {
      final receipt = await showRecordPaymentSheet(
        context,
        orderId: order.id,
        orderNumber: order.number,
        balanceFcfa: balance,
      );
      if (receipt == null) return;
      onChanged?.call();
      if (context.mounted) {
        MmToast.show(context, 'Encaissement enregistré : reçu $receipt.', kind: MmBannerKind.success);
      }
    }

    Future<void> voidPayment(PaymentView p) async {
      final reason = await showDialog<String>(
        context: context,
        builder: (_) => _VoidDialog(receipt: p.receiptNumber),
      );
      if (reason == null) return;
      try {
        await ref.read(paymentsRepositoryProvider).voidPayment(p.id, reason);
        onChanged?.call();
        if (context.mounted) {
          MmToast.show(context, 'Encaissement ${p.receiptNumber} annulé.', kind: MmBannerKind.success);
        }
      } on CatalogFailure catch (e) {
        if (context.mounted) MmToast.show(context, e.message, kind: MmBannerKind.error);
      }
    }

    return MmTile(
      key: const ValueKey('payments-tile'),
      title: 'Paiements',
      icon: Icons.payments_outlined,
      children: [
        if (order.payments.isEmpty) Text('Paiement à la réception : rien n’est encore payé.', style: muted),
        for (final p in order.payments)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (PaymentLogos.of(p.method.code) != null) ...[
                MobileMoneyLogo(code: p.method.code, size: 32),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Reçu ${p.receiptNumber} · ${fcfa(p.amountFcfa)}',
                      style: text.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        decoration: p.voided ? TextDecoration.lineThrough : null,
                      ),
                    ),
                    Text(
                      [
                        p.method.label,
                        if (p.reference != null) p.reference!,
                        paymentDate(p.receivedAt),
                        if (staff && p.receivedBy != null) p.receivedBy!,
                      ].join(' · '),
                      style: muted,
                    ),
                    if (p.voided) Text('Annulé : ${p.voidReason ?? ''}', style: muted),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  ReceiptPdfButton(paymentId: p.id, receiptNumber: p.receiptNumber),
                  if (canVoid && !p.voided) TextButton(onPressed: () => voidPayment(p), child: const Text('Annuler')),
                ],
              ),
            ],
          ),
        const Divider(height: MmSpace.s4),
        Row(
          children: [
            Expanded(child: Text('Payé', style: text.bodyMedium)),
            Text(fcfa(order.paidFcfa), style: text.bodyMedium),
          ],
        ),
        Row(
          children: [
            Expanded(child: Text('Reste à payer', style: text.titleSmall)),
            Text(
              fcfa(balance < 0 ? 0 : balance),
              key: const ValueKey('payments-balance'),
              style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
          ],
        ),
        if (order.courierFeeFcfa > 0)
          Text('Livraison non comprise : ${fcfa(order.courierFeeFcfa)} en espèces au livreur.', style: muted),
        if (canRecord) MmButton(label: 'Encaisser', icon: Icons.add_card, onPressed: record),
      ],
    );
  }
}

class _VoidDialog extends StatefulWidget {
  const _VoidDialog({required this.receipt});

  final String receipt;

  @override
  State<_VoidDialog> createState() => _VoidDialogState();
}

class _VoidDialogState extends State<_VoidDialog> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Annuler le reçu ${widget.receipt}'),
    content: TextField(
      controller: _reason,
      maxLength: 300,
      decoration: const InputDecoration(labelText: 'Motif'),
      onChanged: (_) => setState(() {}),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Retour')),
      TextButton(
        onPressed: _reason.text.trim().isEmpty ? null : () => Navigator.pop(context, _reason.text.trim()),
        child: const Text('Annuler l’encaissement'),
      ),
    ],
  );
}

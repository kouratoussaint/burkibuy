import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/supabase/providers.dart';
import '../../../../design_system/components/mm_banner.dart';
import '../../../../design_system/components/mm_tile.dart';
import '../../../../design_system/components/mm_toast.dart';
import '../../../../design_system/tokens.g.dart';
import '../../../catalog/data/catalog_repository.dart';
import '../../../pricing/data/pricing_repository.dart' show fcfa;
import '../../data/orders_repository.dart';
import '../../data/payments_repository.dart';
import '../payments_widgets.dart';
import 'admin_order_page.dart';

enum JournalPeriod {
  today('Aujourd’hui', 0),
  yesterday('Hier', 1),
  week('7 jours', 6);

  const JournalPeriod(this.label, this.days);
  final String label;
  final int days;

  (DateTime, DateTime) get range {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return switch (this) {
      JournalPeriod.yesterday => (today.subtract(const Duration(days: 1)), today.subtract(const Duration(days: 1))),
      _ => (today.subtract(Duration(days: days)), today),
    };
  }
}

final journalProvider = FutureProvider.autoDispose.family<Journal, JournalPeriod>((ref, period) {
  final (from, to) = period.range;
  return ref.watch(paymentsRepositoryProvider).journal(from, to);
});

/// Administration → Paiements (lot 8.3) : journal de caisse, total et répartition par moyen, annulation.
class AdminPaymentsPage extends ConsumerStatefulWidget {
  const AdminPaymentsPage({super.key});

  static const route = '/admin/paiements';

  @override
  ConsumerState<AdminPaymentsPage> createState() => _AdminPaymentsPageState();
}

class _AdminPaymentsPageState extends ConsumerState<AdminPaymentsPage> {
  JournalPeriod _period = JournalPeriod.today;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = text.bodySmall?.copyWith(color: MmColors.inkMuted);
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    if (!perms.contains('payments.record') && !perms.contains('payments.void')) {
      return Scaffold(
        appBar: AppBar(title: const Text('Paiements')),
        body: const Padding(
          padding: EdgeInsets.all(MmSizes.pageGutter),
          child: MmBanner(kind: MmBannerKind.info, message: 'Cette page demande la permission « Paiements ».'),
        ),
      );
    }
    final journal = ref.watch(journalProvider(_period));
    return Scaffold(
      appBar: AppBar(title: const Text('Paiements')),
      body: ListView(
        padding: const EdgeInsets.all(MmSizes.pageGutter),
        children: [
          SegmentedButton<JournalPeriod>(
            segments: [for (final p in JournalPeriod.values) ButtonSegment(value: p, label: Text(p.label))],
            selected: {_period},
            onSelectionChanged: (s) => setState(() => _period = s.first),
          ),
          const SizedBox(height: MmSpace.s3),
          switch (journal) {
            AsyncError(:final error) => MmBanner(
              kind: MmBannerKind.error,
              message: error is CatalogFailure ? error.message : 'Chargement impossible.',
            ),
            AsyncData(:final value) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                MmTile(
                  highlighted: true,
                  children: [
                    Text('Encaissé', style: muted),
                    Text(
                      fcfa(value.totalFcfa),
                      key: const ValueKey('journal-total'),
                      style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      [
                        for (final m in PaymentMethod.values)
                          if (value.byMethod[m] case final v?) '${m.label} : ${fcfa(v)}',
                      ].join(' · '),
                      style: muted,
                    ),
                  ],
                ),
                const SizedBox(height: MmSpace.s3),
                if (value.items.isEmpty) const MmTile(children: [Text('Aucun encaissement sur la période.')]),
                for (final e in value.items) ...[
                  MmTile(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${e.payment.receiptNumber} · ${fcfa(e.payment.amountFcfa)}',
                              style: text.titleSmall?.copyWith(
                                decoration: e.payment.voided ? TextDecoration.lineThrough : null,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () => context.push(AdminOrderPage.routeFor(e.orderId)),
                            child: Text(e.orderNumber),
                          ),
                        ],
                      ),
                      Text(
                        [
                          e.payment.method.label,
                          if (e.payment.reference != null) e.payment.reference!,
                          paymentDate(e.payment.receivedAt),
                          if (e.payment.receivedBy != null) e.payment.receivedBy!,
                        ].join(' · '),
                        style: muted,
                      ),
                      if (e.note != null) Text(e.note!, style: text.bodySmall),
                      if (e.payment.voided)
                        Text('Annulé : ${e.payment.voidReason ?? ''}', style: muted)
                      else if (value.canVoid)
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            onPressed: () async {
                              final reason = await showDialog<String>(
                                context: context,
                                builder: (_) => _ReasonDialog(receipt: e.payment.receiptNumber),
                              );
                              if (reason == null) return;
                              try {
                                await ref.read(paymentsRepositoryProvider).voidPayment(e.payment.id, reason);
                                ref.invalidate(journalProvider);
                                if (context.mounted) {
                                  MmToast.show(
                                    context,
                                    'Encaissement ${e.payment.receiptNumber} annulé.',
                                    kind: MmBannerKind.success,
                                  );
                                }
                              } on CatalogFailure catch (err) {
                                if (context.mounted) MmToast.show(context, err.message, kind: MmBannerKind.error);
                              }
                            },
                            child: const Text('Annuler'),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: MmSpace.s2),
                ],
              ],
            ),
            _ => const Padding(
              padding: EdgeInsets.all(MmSpace.s6),
              child: Center(child: CircularProgressIndicator(color: MmColors.primary)),
            ),
          },
        ],
      ),
    );
  }
}

class _ReasonDialog extends StatefulWidget {
  const _ReasonDialog({required this.receipt});

  final String receipt;

  @override
  State<_ReasonDialog> createState() => _ReasonDialogState();
}

class _ReasonDialogState extends State<_ReasonDialog> {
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

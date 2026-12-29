import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/supabase/providers.dart';
import '../../../../design_system/components/mm_banner.dart';
import '../../../../design_system/components/mm_toast.dart';
import '../../../../design_system/tokens.g.dart';
import '../../../catalog/data/catalog_repository.dart';
import '../../../pricing/data/pricing_repository.dart' show fcfa;
import '../../data/orders_repository.dart';
import '../../data/payments_repository.dart';
import '../payments_widgets.dart';
import '../../../admin/presentation/peek_panels.dart';
import 'console_v3_widgets.dart';
import '../../../admin/data/console_repository.dart' show consoleOverviewProvider;
import '../../../../design_system/components/mm_v2.dart';
import '../../../exports/export_document.dart';
import '../../../exports/export_widgets.dart';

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
        appBar: AppBar(title: const Text('Encaissements et caisse')),
        body: const Padding(
          padding: EdgeInsets.all(MmSizes.pageGutter),
          child: MmBanner(kind: MmBannerKind.info, message: 'Cette page demande la permission « Paiements ».'),
        ),
      );
    }
    final journal = ref.watch(journalProvider(_period));
    return Scaffold(
      appBar: AppBar(
        title: const Text('Encaissements et caisse'),
        actions: [
          // Lot C2 : la caisse (espèces détenues, remises, clôture) s'ouvre d'ici, une seule entrée dans « Plus ».
          IconButton(
            key: const ValueKey('open-cash'),
            tooltip: 'Caisse et remises',
            icon: const Icon(Icons.savings_outlined),
            onPressed: () => context.push('/admin/caisse'),
          ),
          ExportAction<JournalEntry>(
            load: () async {
              final j = await ref.read(journalProvider(_period).future);
              return ExportSpec(
                title: 'Journal des encaissements',
                filename: exportName('encaissements'),
                totals: true,
                rows: j.items.where((e) => !e.payment.voided).toList(),
                columns: [
                  ExportColumn('Reçu', (e) => e.payment.receiptNumber, width: 14),
                  ExportColumn('Date', (e) => _d(e.payment.receivedAt), width: 11),
                  ExportColumn('Commande', (e) => e.orderNumber, width: 13),
                  ExportColumn('Moyen', (e) => e.payment.method.label, width: 15),
                  ExportColumn('Référence', (e) => e.payment.reference ?? '', width: 18),
                  ExportColumn('Encaissé par', (e) => e.payment.receivedBy ?? '', width: 18),
                  ExportColumn('Montant (FCFA)', (e) => e.payment.amountFcfa, money: true, width: 16),
                ],
              );
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(MmSizes.pageGutter),
        children: [
          SegmentedButton<JournalPeriod>(
            segments: [for (final p in JournalPeriod.values) ButtonSegment(value: p, label: Text(p.label))],
            showSelectedIcon: false,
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
                Row(
                  children: [
                    Expanded(
                      child: KpiCard(
                        label: 'Encaissé · ${_period.label.toLowerCase()}',
                        icon: Icons.account_balance_wallet_outlined,
                        color: const Color(0xFF047857),
                        child: Text(
                          fcfa(value.totalFcfa),
                          key: const ValueKey('journal-total'),
                          style: text.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: KpiCard(
                        label: 'À vérifier',
                        icon: Icons.receipt_long_outlined,
                        color: MmColors.primary,
                        onTap: () => context.push('/admin/captures'),
                        child: Text(
                          '${ref.watch(consoleOverviewProvider).value?.count('proofs') ?? 0} capture(s)',
                          style: text.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: MmSpace.s2),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final m in PaymentMethod.values)
                      if (value.byMethod[m] case final v?)
                        Chip(
                          avatar: PayMethodBadge(method: m.code),
                          label: Text('${m.label} : ${fcfa(v)}'),
                          visualDensity: VisualDensity.compact,
                        ),
                  ],
                ),
                const SizedBox(height: MmSpace.s3),
                if (value.items.isEmpty)
                  const MmEmptyState(
                    icon: Icons.payments_outlined,
                    title: 'Aucun encaissement',
                    message: 'Rien n’a été encaissé sur la période.',
                  ),
                for (final e in value.items) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: MmColors.tile, borderRadius: BorderRadius.circular(14)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            PayMethodBadge(method: e.payment.method.code),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    fcfa(e.payment.amountFcfa),
                                    style: text.titleMedium?.copyWith(
                                      fontWeight: FontWeight.w800,
                                      decoration: e.payment.voided ? TextDecoration.lineThrough : null,
                                    ),
                                  ),
                                  Text(
                                    [
                                      e.payment.method.label,
                                      paymentDate(e.payment.receivedAt),
                                      if (e.payment.receivedBy != null) e.payment.receivedBy!,
                                    ].join(' · '),
                                    style: muted,
                                  ),
                                ],
                              ),
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                MmStatusPill(
                                  label: e.payment.voided ? 'Annulé' : 'Encaissé',
                                  kind: e.payment.voided ? MmPillKind.bad : MmPillKind.ok,
                                ),
                                Text(e.payment.receiptNumber, style: muted),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        PeekLinks(
                          key: ValueKey('peek-pay-${e.payment.id}'),
                          customerName: e.customerName ?? 'Client',
                          customerId: e.customerId,
                          orderId: e.orderId,
                          orderNumber: e.orderNumber,
                          trailing: e.payment.reference == null
                              ? null
                              : Flexible(
                                  child: Text(
                                    'Réf. ${e.payment.reference}',
                                    style: muted,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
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

String _d(DateTime? d) =>
    d == null ? '' : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

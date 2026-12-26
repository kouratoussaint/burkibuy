import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/supabase/providers.dart';
import '../../design_system/components/mm_banner.dart';
import '../../design_system/components/mm_tile.dart';
import '../../design_system/components/mm_toast.dart';
import '../../design_system/tokens.g.dart';
import '../pricing/data/pricing_repository.dart' show fcfa;
import 'cash_repository.dart';
import '../../design_system/components/mm_v2.dart';

String _at(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')} '
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

/// Ventes › Caisse et remises (lot C4) : espèces détenues, remises à la boutique, clôture du jour.
class AdminCashPage extends ConsumerWidget {
  const AdminCashPage({super.key});

  static const route = '/admin/caisse';

  Future<void> _handover(BuildContext context, WidgetRef ref, CashPerson p) async {
    final amount = TextEditingController(text: '${p.heldFcfa}');
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Remise · ${p.name ?? 'Membre'}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Détient ${fcfa(p.heldFcfa)}.'),
            TextField(
              key: const ValueKey('handover-amount'),
              controller: amount,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Montant remis (FCFA)'),
            ),
            TextField(
              controller: note,
              maxLength: 200,
              decoration: const InputDecoration(labelText: 'Note (facultatif)'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')),
          FilledButton(
            key: const ValueKey('handover-save'),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Enregistrer'),
          ),
        ],
      ),
    );
    final value = int.tryParse(amount.text.replaceAll(' ', '').trim()) ?? 0;
    final text = note.text;
    // Contrôleurs non libérés ici : la boîte de dialogue s'anime encore en se fermant.
    if (ok != true || value <= 0) return;
    try {
      await ref.read(cashRepositoryProvider).recordHandover(p.userId, value, text);
      ref.invalidate(cashOverviewProvider);
      if (context.mounted) MmToast.show(context, 'Remise de ${fcfa(value)} enregistrée.', kind: MmBannerKind.success);
    } catch (e) {
      if (context.mounted) MmToast.show(context, e.toString(), kind: MmBannerKind.error);
    }
  }

  Future<void> _void(BuildContext context, WidgetRef ref, CashHandover h) async {
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Annuler la remise'),
        content: TextField(
          controller: reason,
          maxLength: 200,
          decoration: const InputDecoration(labelText: 'Motif'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Retour')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Annuler la remise')),
        ],
      ),
    );
    final text = reason.text;
    if (ok != true) return;
    try {
      await ref.read(cashRepositoryProvider).voidHandover(h.id, text);
      ref.invalidate(cashOverviewProvider);
    } catch (e) {
      if (context.mounted) MmToast.show(context, e.toString(), kind: MmBannerKind.error);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    if (!perms.contains('payments.record') && !perms.contains('payments.void')) {
      return Scaffold(
        appBar: AppBar(title: const Text('Caisse et remises')),
        body: const Padding(
          padding: EdgeInsets.all(MmSizes.pageGutter),
          child: MmBanner(kind: MmBannerKind.info, message: 'Cette page demande la permission « Encaisser ».'),
        ),
      );
    }
    final text = Theme.of(context).textTheme;
    final muted = text.bodySmall?.copyWith(color: MmColors.inkMuted);
    final data = ref.watch(cashOverviewProvider);
    final o = data.value;
    return Scaffold(
      appBar: AppBar(title: const Text('Caisse et remises')),
      body: RefreshIndicator(
        color: MmColors.primary,
        onRefresh: () => ref.refresh(cashOverviewProvider.future),
        child: ListView(
          padding: const EdgeInsets.all(MmSizes.pageGutter),
          children: [
            if (data.hasError)
              MmBanner(kind: MmBannerKind.error, message: mmErrorMessage(data.error!, 'Chargement impossible.')),
            if (o == null && !data.hasError) const Center(child: CircularProgressIndicator(color: MmColors.primary)),
            if (o != null) ...[
              MmTile(
                title: 'Espèces détenues',
                icon: Icons.payments_outlined,
                children: [
                  Text(
                    'Espèces encaissées − remises. Le mobile money arrive sur les comptes de la boutique.',
                    style: muted,
                  ),
                  for (final p in o.people)
                    ListTile(
                      key: ValueKey('cash-${p.userId}'),
                      contentPadding: EdgeInsets.zero,
                      title: Text(p.name ?? 'Sans nom'),
                      subtitle: Text(
                        'Aujourd’hui : espèces ${fcfa(p.dayCashFcfa)} · mobile ${fcfa(p.dayMobileFcfa)} · '
                        'remis ${fcfa(p.dayHandedFcfa)}',
                      ),
                      trailing: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            fcfa(p.heldFcfa),
                            style: text.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: p.heldFcfa > 0 ? const Color(0xFFB45309) : MmColors.ink,
                            ),
                          ),
                          if (o.canManage && p.heldFcfa > 0)
                            InkWell(
                              key: ValueKey('handover-${p.userId}'),
                              onTap: () => _handover(context, ref, p),
                              child: const Text(
                                'Remise',
                                style: TextStyle(color: MmColors.discount, fontWeight: FontWeight.w600),
                              ),
                            ),
                        ],
                      ),
                    ),
                  if (o.people.isEmpty) Text('Aucun encaissement pour le moment.', style: muted),
                ],
              ),
              const SizedBox(height: MmSpace.s3),
              MmTile(
                title: 'Remises récentes',
                icon: Icons.history,
                children: [
                  for (final h in o.handovers)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('${fcfa(h.amountFcfa)} · ${h.fromName ?? 'Membre'}'),
                      subtitle: Text(
                        [
                          _at(h.at),
                          if (h.receivedByName != null) 'reçu par ${h.receivedByName}',
                          ?h.note,
                          if (h.voided) 'annulée : ${h.voidReason ?? ''}',
                        ].join(' · '),
                      ),
                      trailing: o.canManage && !h.voided
                          ? IconButton(
                              tooltip: 'Annuler la remise',
                              icon: const Icon(Icons.undo),
                              onPressed: () => _void(context, ref, h),
                            )
                          : null,
                    ),
                  if (o.handovers.isEmpty) Text('Aucune remise enregistrée.', style: muted),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

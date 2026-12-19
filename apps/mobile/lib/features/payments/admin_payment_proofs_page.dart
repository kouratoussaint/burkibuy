import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/feedback/feedback.dart';

import '../../core/supabase/providers.dart';
import '../../design_system/components/mm_banner.dart';
import '../../design_system/components/mm_image_viewer.dart';
import '../../design_system/components/mm_toast.dart';
import '../../design_system/components/mm_v2.dart';
import '../../design_system/tokens.g.dart';
import 'mobile_money.dart';
import '../admin/presentation/peek_panels.dart';
import 'payment_logos.dart';

/// Lien signé d'une capture (remplaçable dans les tests).
final proofImageUrlProvider = FutureProvider.autoDispose.family<String?, String>((ref, path) async {
  try {
    return await ref.watch(mobileMoneyRepositoryProvider).signedUrl(path);
  } catch (_) {
    return null;
  }
});

/// Console · captures de paiement à vérifier (lot 10.5, maquette ADM-M-Capture) : capture en grand, montant,
/// commande ; valider (au montant constaté, reçu émis) ou refuser (motif envoyé au client).
class AdminPaymentProofsPage extends ConsumerWidget {
  const AdminPaymentProofsPage({super.key});

  static const route = '/admin/captures';

  Future<void> _validate(BuildContext context, WidgetRef ref, PendingProof p) => validateProof(
    context,
    ref,
    proofId: p.id,
    subtitle: 'Commande ${p.number} · ${p.customer}',
    declaredFcfa: p.amountFcfa,
    onDone: () => ref.invalidate(pendingProofsProvider),
  );

  Future<void> _reject(BuildContext context, WidgetRef ref, PendingProof p) =>
      rejectProof(context, ref, proofId: p.id, onDone: () => ref.invalidate(pendingProofsProvider));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    if (!perms.contains('payments.record')) {
      return Scaffold(
        appBar: AppBar(title: const Text('Captures de paiement')),
        body: const MmEmptyState(
          icon: Icons.lock_outline,
          title: 'Accès réservé',
          message: 'Cette page demande la permission « Encaissements ».',
        ),
      );
    }
    final pending = ref.watch(pendingProofsProvider);
    return Scaffold(
      backgroundColor: MmColors.background,
      appBar: AppBar(title: const Text('Captures à vérifier')),
      body: RefreshIndicator(
        color: MmColors.primary,
        onRefresh: () => ref.refresh(pendingProofsProvider.future),
        child: switch (pending) {
          AsyncError(:final error) when pending.value == null => ListView(
            children: [
              MmErrorState(
                message: mmErrorMessage(error, 'Chargement impossible.'),
                offline: mmIsOffline(error),
                onRetry: () => ref.invalidate(pendingProofsProvider),
              ),
            ],
          ),
          _ when pending.value == null => const MmListSkeleton(rows: 3),
          _ when pending.value!.isEmpty => ListView(
            children: const [
              MmEmptyState(
                icon: Icons.task_alt,
                title: 'Aucune capture à vérifier',
                message: 'Les captures envoyées par les clients apparaissent ici.',
              ),
            ],
          ),
          _ => ListView(
            padding: const EdgeInsets.all(12),
            children: [
              for (final p in pending.value!)
                Card(
                  color: MmColors.tile,
                  elevation: 0,
                  margin: const EdgeInsets.only(bottom: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 10,
                      children: [
                        Row(
                          children: [
                            MobileMoneyLogo(code: p.method, size: 32),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                p.method == 'orange_money' ? 'Orange Money' : 'Moov Money',
                                style: const TextStyle(fontWeight: FontWeight.w700),
                              ),
                            ),
                            Text(
                              '${mmAmount(p.amountFcfa)} FCFA',
                              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                            ),
                          ],
                        ),
                        PeekLinks(
                          key: ValueKey('peek-proof-${p.id}'),
                          customerName: p.customer,
                          orderId: p.orderId,
                          orderNumber: p.number,
                          trailing: Text(
                            'reste ${mmAmount(p.balanceFcfa)} F',
                            style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
                          ),
                        ),
                        if (p.imagePath != null) ProofImage(path: p.imagePath!),
                        Row(
                          spacing: 8,
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                key: ValueKey('reject-${p.id}'),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: MmColors.error,
                                  minimumSize: const Size.fromHeight(48),
                                  shape: const StadiumBorder(),
                                ),
                                onPressed: () => _reject(context, ref, p),
                                child: const Text('Refuser'),
                              ),
                            ),
                            Expanded(
                              child: FilledButton(
                                key: ValueKey('validate-${p.id}'),
                                style: FilledButton.styleFrom(
                                  backgroundColor: MmColors.success,
                                  foregroundColor: MmColors.ink,
                                  minimumSize: const Size.fromHeight(48),
                                  shape: const StadiumBorder(),
                                ),
                                onPressed: () => _validate(context, ref, p),
                                child: const Text('Valider', style: TextStyle(fontWeight: FontWeight.w700)),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        },
      ),
    );
  }
}

/// Capture de la transaction (bucket privé, lien signé) ; un toucher l'ouvre dans le lecteur interne.
class ProofImage extends ConsumerWidget {
  const ProofImage({super.key, required this.path, this.height = 260});

  final double height;

  final String path;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url = ref.watch(proofImageUrlProvider(path)).value;
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Container(
        height: height,
        color: MmColors.surfaceMuted,
        child: url == null
            ? const Center(child: Icon(Icons.image_outlined, color: MmColors.disabled, size: 40))
            : GestureDetector(
                onTap: () => showMmImageViewer(context, url: url, title: 'Capture de la transaction'),
                child: Image.network(url, fit: BoxFit.contain, semanticLabel: 'Capture de la transaction'),
              ),
      ),
    );
  }
}

/// Valider une capture au montant constaté sur le relevé : encaissement et reçu (écran Captures, fiche commande).
Future<void> validateProof(
  BuildContext context,
  WidgetRef ref, {
  required String proofId,
  required String subtitle,
  required int declaredFcfa,
  required VoidCallback onDone,
}) async {
  final ctrl = TextEditingController(text: '$declaredFcfa');
  final amount = await showDialog<int>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Valider le paiement'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(subtitle),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('validate-amount'),
            controller: ctrl,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Montant reçu (vérifié sur le relevé)',
              suffixText: 'FCFA',
              border: OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Annuler')),
        FilledButton(
          key: const ValueKey('validate-confirm'),
          onPressed: () => Navigator.pop(c, int.tryParse(ctrl.text.replaceAll(RegExp(r'[^0-9]'), ''))),
          child: const Text('Valider et émettre le reçu'),
        ),
      ],
    ),
  );
  // Le champ reste affiché pendant la fermeture animée de la fenêtre : libéré ensuite.
  Future<void>.delayed(const Duration(seconds: 1), ctrl.dispose);
  if (amount == null || !context.mounted) return;
  try {
    final receipt = await ref.read(mobileMoneyRepositoryProvider).review(proofId, accept: true, amountFcfa: amount);
    ref.read(feedbackProvider).fire(MmSound.cash, MmHaptic.success);
    onDone();
    if (context.mounted) {
      MmToast.show(context, 'Paiement enregistré : reçu $receipt.', kind: MmBannerKind.success);
    }
  } catch (e) {
    if (context.mounted) MmToast.show(context, mmErrorMessage(e, 'Validation impossible.'), kind: MmBannerKind.error);
  }
}

/// Refuser une capture avec un motif envoyé au client.
Future<void> rejectProof(
  BuildContext context,
  WidgetRef ref, {
  required String proofId,
  required VoidCallback onDone,
}) async {
  const reasons = [
    'Capture illisible',
    'Montant différent',
    'Transaction introuvable sur notre relevé',
    'Mauvais numéro destinataire',
  ];
  String? reason;
  final ctrl = TextEditingController();
  final ok = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    backgroundColor: MmColors.tile,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(c).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            Text('Refuser la capture', style: Theme.of(c).textTheme.titleLarge),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final r in reasons)
                  ChoiceChip(
                    label: Text(r),
                    selected: reason == r,
                    onSelected: (_) => set(() {
                      reason = r;
                      ctrl.text = r;
                    }),
                  ),
              ],
            ),
            TextField(
              key: const ValueKey('reject-reason'),
              controller: ctrl,
              maxLength: 300,
              decoration: const InputDecoration(labelText: 'Motif envoyé au client', border: OutlineInputBorder()),
            ),
            FilledButton(
              key: const ValueKey('reject-confirm'),
              style: FilledButton.styleFrom(backgroundColor: MmColors.error, minimumSize: const Size.fromHeight(48)),
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Refuser'),
            ),
          ],
        ),
      ),
    ),
  );
  final text = ctrl.text.trim();
  Future<void>.delayed(const Duration(seconds: 1), ctrl.dispose);
  if (!(ok ?? false) || !context.mounted) return;
  try {
    await ref.read(mobileMoneyRepositoryProvider).review(proofId, accept: false, reason: text);
    onDone();
    if (context.mounted) {
      MmToast.show(context, 'Capture refusée ; le client est prévenu.', kind: MmBannerKind.success);
    }
  } catch (e) {
    if (context.mounted) MmToast.show(context, mmErrorMessage(e, 'Refus impossible.'), kind: MmBannerKind.error);
  }
}

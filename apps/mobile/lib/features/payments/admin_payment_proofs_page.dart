import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/feedback/feedback.dart';
import '../../core/format/date_time.dart';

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

/// Console · captures de paiement (lot 10.5, maquette ADM-M-Capture ; correction du 19/12/2026 : toutes les
/// captures, pas seulement celles à vérifier). « À vérifier » : capture en grand, valider (au montant constaté, reçu
/// émis) ou refuser (motif envoyé au client). Les autres filtres gardent la trace : client et commande (aperçus),
/// dates et heures, vérification, reçu ou motif.
class AdminPaymentProofsPage extends ConsumerStatefulWidget {
  const AdminPaymentProofsPage({super.key});

  static const route = '/admin/captures';

  @override
  ConsumerState<AdminPaymentProofsPage> createState() => _AdminPaymentProofsPageState();
}

class _AdminPaymentProofsPageState extends ConsumerState<AdminPaymentProofsPage> {
  /// pending (par défaut), validated, rejected, ou null : toutes.
  String? _status = 'pending';

  void _refresh() => ref
    ..invalidate(pendingProofsProvider)
    ..invalidate(proofListProvider);

  Future<void> _validate(PendingProof p) => validateProof(
    context,
    ref,
    proofId: p.id,
    subtitle: 'Commande ${p.number} · ${p.customer}',
    declaredFcfa: p.amountFcfa,
    onDone: _refresh,
    parts: p.groupWide ? p.parts : const [],
  );

  Future<void> _reject(PendingProof p) => rejectProof(context, ref, proofId: p.id, onDone: _refresh);

  @override
  Widget build(BuildContext context) {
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
    final list = ref.watch(proofListProvider(_status));
    final counts = list.value?.counts ?? const <String, int>{};
    String label(String text, String key) => counts[key] == null ? text : '$text (${counts[key]})';
    return Scaffold(
      backgroundColor: MmColors.background,
      appBar: AppBar(title: const Text('Captures de paiement')),
      body: RefreshIndicator(
        color: MmColors.primary,
        onRefresh: () => ref.refresh(proofListProvider(_status).future),
        child: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                spacing: 6,
                children: [
                  for (final (code, text, key) in [
                    ('pending', 'À vérifier', 'pending'),
                    ('validated', 'Validées', 'validated'),
                    ('rejected', 'Refusées', 'rejected'),
                    (null, 'Toutes', 'all'),
                  ])
                    ChoiceChip(
                      key: ValueKey('proofs-filter-${code ?? 'all'}'),
                      label: Text(label(text, key)),
                      selected: _status == code,
                      onSelected: (_) => setState(() => _status = code),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            switch (list) {
              AsyncError(:final error) when list.value == null => MmErrorState(
                message: mmErrorMessage(error, 'Chargement impossible.'),
                offline: mmIsOffline(error),
                onRetry: () => ref.invalidate(proofListProvider(_status)),
              ),
              _ when list.value == null => const MmListSkeleton(rows: 3),
              _ when list.value!.items.isEmpty => MmEmptyState(
                icon: Icons.task_alt,
                title: _status == 'pending' ? 'Aucune capture à vérifier' : 'Aucune capture',
                message: 'Les captures envoyées par les clients apparaissent ici.',
              ),
              _ => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final p in list.value!.items) _ProofCard(proof: p, onValidate: _validate, onReject: _reject),
                ],
              ),
            },
          ],
        ),
      ),
    );
  }
}

class _ProofCard extends StatelessWidget {
  const _ProofCard({required this.proof, required this.onValidate, required this.onReject});

  final PendingProof proof;
  final void Function(PendingProof) onValidate;
  final void Function(PendingProof) onReject;

  @override
  Widget build(BuildContext context) {
    final p = proof;
    const muted = TextStyle(fontSize: 12.5, color: MmColors.inkMuted);
    final (pill, kind) = switch (p.status) {
      'validated' => ('Validée', MmPillKind.ok),
      'rejected' => ('Refusée', MmPillKind.bad),
      _ => ('À vérifier', MmPillKind.warn),
    };
    return Card(
      key: ValueKey('proof-${p.id}'),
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
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        p.method == 'orange_money' ? 'Orange Money' : 'Moov Money',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      Text('Envoyée le ${mmDateTime(p.createdAt)}', style: muted),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '${mmAmount(p.amountFcfa)} F',
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                    ),
                    MmStatusPill(label: pill, kind: kind),
                  ],
                ),
              ],
            ),
            PeekLinks(
              key: ValueKey('peek-proof-${p.id}'),
              customerName: p.customer,
              customerId: p.customerId,
              orderId: p.orderId,
              orderNumber: p.number,
              trailing: p.pending
                  ? Text(
                      'reste ${mmAmount(p.balanceFcfa)} F',
                      style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
                    )
                  : null,
            ),
            if (p.status == 'validated')
              Text(
                [
                  'Validée${p.reviewedAt == null ? '' : ' le ${mmDateTime(p.reviewedAt!)}'}'
                      '${p.reviewedBy == null ? '' : ' par ${p.reviewedBy}'}',
                  if (p.receiptNumber != null) 'reçu ${p.receiptNumber}',
                  if (p.validatedFcfa != null && p.validatedFcfa != p.amountFcfa)
                    'montant constaté ${mmAmount(p.validatedFcfa!)} F',
                ].join(' · '),
                key: ValueKey('proof-review-${p.id}'),
                style: muted,
              ),
            if (p.status == 'rejected')
              Text(
                'Refusée${p.reviewedAt == null ? '' : ' le ${mmDateTime(p.reviewedAt!)}'}'
                '${p.reviewedBy == null ? '' : ' par ${p.reviewedBy}'} : ${p.rejectReason ?? ''}',
                key: ValueKey('proof-review-${p.id}'),
                style: muted,
              ),
            if (p.imagePath != null)
              ProofImage(path: p.imagePath!, height: p.pending ? 260 : 140)
            else
              const Text('Capture effacée (délai de conservation).', style: muted),
            if (p.pending)
              Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: OutlinedButton(
                      key: ValueKey('reject-${p.id}'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: MmColors.error,
                        minimumSize: const Size.fromHeight(48),
                      ),
                      onPressed: () => onReject(p),
                      child: const Text('Refuser'),
                    ),
                  ),
                  Expanded(
                    child: FilledButton(
                      key: ValueKey('validate-${p.id}'),
                      style: FilledButton.styleFrom(
                        backgroundColor: MmColors.success,
                        foregroundColor: MmColors.onPrimary,
                        minimumSize: const Size.fromHeight(48),
                      ),
                      onPressed: () => onValidate(p),
                      child: const Text('Valider', style: TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ),
                ],
              ),
          ],
        ),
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
/// Capture commune (maquette P-W-Capture, 29/12/2026) : l'équipe coche les parties payées, qui doivent faire
/// exactement le montant lu ; chaque boutique cochée ne voit que sa part.
Future<void> validateProof(
  BuildContext context,
  WidgetRef ref, {
  required String proofId,
  required String subtitle,
  required int declaredFcfa,
  required VoidCallback onDone,
  List<ProofPart> parts = const [],
}) async {
  final choice = await showDialog<(int, List<String>?)>(
    context: context,
    builder: (_) => _ValidateDialog(subtitle: subtitle, declaredFcfa: declaredFcfa, parts: parts),
  );
  if (choice == null || !context.mounted) return;
  try {
    final receipt = await ref
        .read(mobileMoneyRepositoryProvider)
        .review(proofId, accept: true, amountFcfa: choice.$1, parts: choice.$2);
    ref.read(feedbackProvider).fire(MmSound.cash, MmHaptic.success);
    onDone();
    if (context.mounted) {
      MmToast.show(context, 'Paiement enregistré : reçu $receipt.', kind: MmBannerKind.success);
    }
  } catch (e) {
    if (context.mounted) MmToast.show(context, mmErrorMessage(e, 'Validation impossible.'), kind: MmBannerKind.error);
  }
}

class _ValidateDialog extends StatefulWidget {
  const _ValidateDialog({required this.subtitle, required this.declaredFcfa, required this.parts});

  final String subtitle;
  final int declaredFcfa;
  final List<ProofPart> parts;

  @override
  State<_ValidateDialog> createState() => _ValidateDialogState();
}

class _ValidateDialogState extends State<_ValidateDialog> {
  late final _ctrl = TextEditingController(text: '${widget.declaredFcfa}');
  late final _checked = {
    for (final p in widget.parts)
      if (p.intended && p.dueFcfa > 0) p.id,
  };

  bool get _choose => widget.parts.length > 1;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  int? get _amount => int.tryParse(_ctrl.text.replaceAll(RegExp(r'[^0-9]'), ''));

  void _submit() {
    final amount = _amount;
    if (amount == null || amount <= 0) return;
    final sum = widget.parts.where((p) => _checked.contains(p.id)).fold<int>(0, (n, p) => n + p.dueFcfa);
    if (_choose && (_checked.isEmpty || sum != amount)) return setState(() {});
    Navigator.pop(context, (amount, _choose ? _checked.toList() : null));
  }

  @override
  Widget build(BuildContext context) {
    final amount = _amount;
    final sum = widget.parts.where((p) => _checked.contains(p.id)).fold<int>(0, (n, p) => n + p.dueFcfa);
    final ok = amount != null && amount > 0 && (!_choose || (_checked.isNotEmpty && sum == amount));
    return AlertDialog(
      title: const Text('Valider le paiement'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.subtitle),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('validate-amount'),
              controller: _ctrl,
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'Montant lu sur la capture',
                suffixText: 'FCFA',
                border: OutlineInputBorder(),
              ),
            ),
            if (_choose) ...[
              const SizedBox(height: 12),
              const Text('Parties payées par cette capture', style: TextStyle(fontWeight: FontWeight.w700)),
              const Text(
                'Cochez les parties que le client a voulu payer.',
                style: TextStyle(fontSize: 13, color: MmColors.inkMuted),
              ),
              for (final p in widget.parts)
                CheckboxListTile(
                  key: ValueKey('proof-part-${p.number}'),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  activeColor: MmColors.primary,
                  value: _checked.contains(p.id),
                  onChanged: p.dueFcfa <= 0
                      ? null
                      : (v) => setState(() => v == true ? _checked.add(p.id) : _checked.remove(p.id)),
                  title: Text(p.number, style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text('${p.shop}${p.awaitingPayment ? ', payée à la commande' : ''}'),
                  secondary: Text('${mmAmount(p.dueFcfa)} F', style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: ok ? const Color(0xFFECFDF5) : const Color(0xFFFEF3C7),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  ok
                      ? 'Parties cochées : ${mmAmount(sum)} F, égal au montant lu'
                      : 'Parties cochées : ${mmAmount(sum)} F. Cochez les parties qui font exactement le montant lu.',
                  key: const ValueKey('proof-parts-sum'),
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: ok ? const Color(0xFF065F46) : const Color(0xFF92400E),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
        FilledButton(
          key: const ValueKey('validate-confirm'),
          // Montant relu à l'appui : le champ peut avoir changé depuis le dernier affichage.
          onPressed: ok ? _submit : null,
          child: Text(_choose ? 'Valider et envoyer les reçus' : 'Valider et émettre le reçu'),
        ),
      ],
    );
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

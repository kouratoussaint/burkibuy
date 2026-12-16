import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../design_system/components/mm_v2.dart';
import '../../../../design_system/tokens.g.dart';
import '../../../payments/admin_payment_proofs_page.dart' show ProofImage, rejectProof, validateProof;
import '../../../payments/payment_logos.dart';
import '../../../pricing/data/pricing_repository.dart' show fcfa;
import '../../data/admin_orders_repository.dart';

/// Changement d'étape avec un message facultatif pour le client (maquette ADM5-Etape-message validée le
/// 16/12/2026). Renvoie le message (chaîne vide sans message), ou null si la personne annule.
class StepMessageSheet extends StatefulWidget {
  const StepMessageSheet({
    super.key,
    required this.title,
    required this.subtitle,
    required this.statusLabel,
    this.quickMessages = const [],
  });

  final String title;
  final String subtitle;
  final String statusLabel;
  final List<String> quickMessages;

  @override
  State<StepMessageSheet> createState() => _StepMessageSheetState();
}

class _StepMessageSheetState extends State<StepMessageSheet> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final message = _text.text.trim();
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: const Color(0xFFE8F0FE), borderRadius: BorderRadius.circular(12)),
                  child: const Icon(Icons.inventory_2_outlined, color: Color(0xFF1D4ED8), size: 20),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(widget.subtitle, style: const TextStyle(fontSize: 12, color: MmColors.inkMuted)),
                      Text(
                        widget.title,
                        style: const TextStyle(fontFamily: MmFonts.heading, fontWeight: FontWeight.w700, fontSize: 17),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            const Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: 'Message pour le client ',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  TextSpan(
                    text: '(facultatif)',
                    style: TextStyle(color: MmColors.inkMuted),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            TextField(
              key: const ValueKey('step-message'),
              controller: _text,
              maxLines: 3,
              minLines: 2,
              maxLength: 200,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                hintText: 'Ex. Votre article part en impression, il sera prêt demain matin.',
                helperText: 'Visible par le client, dans le suivi et la notification',
                border: OutlineInputBorder(),
              ),
            ),
            if (widget.quickMessages.isNotEmpty) ...[
              const SizedBox(height: 8),
              const Text(
                'Messages rapides',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: MmColors.inkMuted),
              ),
              const SizedBox(height: 6),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final (i, q) in widget.quickMessages.indexed)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ActionChip(
                          key: ValueKey('quick-$i'),
                          label: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 220),
                            child: Text(q, maxLines: 2, style: const TextStyle(fontSize: 12)),
                          ),
                          backgroundColor: MmColors.background,
                          side: BorderSide.none,
                          onPressed: () => setState(() => _text.text = q),
                        ),
                      ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),
            const Text(
              'Aperçu côté client',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: MmColors.inkMuted),
            ),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: MmColors.navDark, borderRadius: BorderRadius.circular(12)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.statusLabel.toUpperCase(),
                    style: const TextStyle(
                      color: MmColors.primary,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: .6,
                    ),
                  ),
                  if (message.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(message, style: const TextStyle(color: Color(0xFFD1D5DB), fontSize: 12)),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: MmColors.ink,
                      minimumSize: const Size.fromHeight(48),
                      shape: const StadiumBorder(),
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Annuler'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.icon(
                    key: const ValueKey('step-confirm'),
                    style: FilledButton.styleFrom(
                      backgroundColor: MmColors.primary,
                      foregroundColor: MmColors.ink,
                      minimumSize: const Size.fromHeight(48),
                      shape: const StadiumBorder(),
                    ),
                    onPressed: () => Navigator.of(context).pop(message),
                    icon: const Icon(Icons.check),
                    label: const Text('Valider', style: TextStyle(fontWeight: FontWeight.w700)),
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

/// Message de l'équipe vu par le client (historique de la fiche commande).
class ClientMessageBox extends StatelessWidget {
  const ClientMessageBox({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(top: 5),
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
    decoration: BoxDecoration(color: const Color(0xFFFFF7ED), borderRadius: BorderRadius.circular(8)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Row(
          children: [
            Icon(Icons.chat_bubble_outline, size: 12, color: Color(0xFF9A3412)),
            SizedBox(width: 4),
            Text(
              'Vu par le client',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF9A3412)),
            ),
          ],
        ),
        Text(message, style: const TextStyle(fontSize: 12)),
      ],
    ),
  );
}

/// Captures de paiement envoyées par le client pour cette commande : image, montant déclaré, état ; valider au
/// montant constaté ou refuser avec un motif, sans quitter la fiche.
class OrderProofsCard extends ConsumerWidget {
  const OrderProofsCard({super.key, required this.detail, required this.onChanged});

  final AdminOrderDetail detail;
  final VoidCallback onChanged;

  static String _date(DateTime d) {
    final l = d.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(l.day)}/${two(l.month)} à ${two(l.hour)} h ${two(l.minute)}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pending = detail.proofs.where((p) => p.status == 'pending').length;
    return Container(
      key: const ValueKey('order-proofs'),
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      decoration: BoxDecoration(
        color: MmColors.tile,
        borderRadius: BorderRadius.circular(14),
        border: pending > 0 ? Border.all(color: MmColors.primary, width: 1.5) : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.receipt_long_outlined, size: 20, color: MmColors.inkMuted),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Captures de paiement',
                  style: TextStyle(fontFamily: MmFonts.heading, fontWeight: FontWeight.w600, fontSize: 15),
                ),
              ),
              if (pending > 0) MmStatusPill(label: '$pending à vérifier', kind: MmPillKind.orange),
            ],
          ),
          for (final p in detail.proofs) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                MobileMoneyLogo(code: p.method, size: 32),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${fcfa(p.amountFcfa)} déclarés', style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text(
                        [
                          'envoyée le ${_date(p.createdAt)}',
                          if (p.reviewer != null) 'vérifiée par ${p.reviewer}',
                        ].join(' · '),
                        style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
                      ),
                    ],
                  ),
                ),
                MmStatusPill(
                  label: switch (p.status) {
                    'validated' => 'Validée',
                    'rejected' => 'Refusée',
                    _ => 'À vérifier',
                  },
                  kind: switch (p.status) {
                    'validated' => MmPillKind.ok,
                    'rejected' => MmPillKind.bad,
                    _ => MmPillKind.orange,
                  },
                ),
              ],
            ),
            if (p.rejectReason != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Motif : ${p.rejectReason}',
                  style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
                ),
              ),
            if (p.imagePath != null) ...[
              const SizedBox(height: 8),
              ProofImage(path: p.imagePath!, height: p.status == 'pending' ? 260 : 120),
            ],
            if (p.status == 'pending' && detail.canReviewProofs) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      key: ValueKey('order-reject-${p.id}'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: MmColors.error,
                        minimumSize: const Size.fromHeight(46),
                        shape: const StadiumBorder(),
                      ),
                      onPressed: () => rejectProof(context, ref, proofId: p.id, onDone: onChanged),
                      child: const Text('Refuser'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton(
                      key: ValueKey('order-validate-${p.id}'),
                      style: FilledButton.styleFrom(
                        backgroundColor: MmColors.success,
                        foregroundColor: MmColors.ink,
                        minimumSize: const Size.fromHeight(46),
                        shape: const StadiumBorder(),
                      ),
                      onPressed: () => validateProof(
                        context,
                        ref,
                        proofId: p.id,
                        subtitle: 'Commande ${detail.order.number} · ${detail.customerName ?? 'Client'}',
                        declaredFcfa: p.amountFcfa,
                        onDone: onChanged,
                      ),
                      child: const Text('Valider', style: TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }
}

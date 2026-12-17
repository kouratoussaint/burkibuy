import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/tokens.g.dart';
import '../../admin/data/client_email_repository.dart';

/// Fiche client › E-mails (D96, maquette EC-W-Client) : adresse, choix du client, e-mails envoyés ou non.
class CustomerEmailsTile extends ConsumerWidget {
  const CustomerEmailsTile({super.key, required this.userId});

  final String userId;

  String _at(DateTime d) {
    final l = d.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(l.day)}/${two(l.month)} · ${two(l.hour)}:${two(l.minute)}';
  }

  Future<void> _edit(BuildContext context, WidgetRef ref, String? current) async {
    final c = TextEditingController(text: current ?? '');
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('E-mail du client'),
        content: TextField(
          key: const ValueKey('customer-email-field'),
          controller: c,
          autofocus: true,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(labelText: 'E-mail (facultatif)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
          TextButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Enregistrer')),
        ],
      ),
    );
    c.dispose();
    if (value == null) return;
    try {
      await ref.read(clientEmailRepositoryProvider).setCustomerEmail(userId, value);
      ref.invalidate(customerEmailsProvider(userId));
      if (context.mounted) MmToast.show(context, 'Adresse enregistrée.', kind: MmBannerKind.success);
    } catch (e) {
      if (context.mounted) MmToast.show(context, e.toString(), kind: MmBannerKind.error);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = ref.watch(customerEmailsProvider(userId)).value;
    if (d == null || (d.email == null && d.items.isEmpty && !d.canEdit)) return const SizedBox.shrink();
    const muted = TextStyle(fontSize: 12, color: MmColors.inkMuted);
    return MmTile(
      key: const ValueKey('customer-emails'),
      title: 'E-mails',
      icon: Icons.mail_outline,
      children: [
        Text(
          d.email == null
              ? 'Pas d’adresse e-mail.'
              : '${d.email} · Commandes : ${d.orders ? 'oui' : 'non'} · Promotions : ${d.promotions ? 'oui' : 'non'}',
          style: const TextStyle(fontSize: 14),
        ),
        if (d.canEdit)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const ValueKey('customer-email-edit'),
              onPressed: () => _edit(context, ref, d.email),
              child: Text(d.email == null ? 'Ajouter une adresse' : 'Modifier l’adresse'),
            ),
          ),
        for (final i in d.items.take(10))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(i.subject, style: const TextStyle(fontSize: 13.5)),
                      Text(_at(i.at), style: muted),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    emailStatusLabel(i.status, i.reason),
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: switch (i.status) {
                        'sent' => MmColors.successInk,
                        'failed' => MmColors.error,
                        _ => MmColors.inkMuted,
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        const Text('L’équipe ne peut pas activer les promotions à la place du client : c’est son choix.', style: muted),
      ],
    );
  }
}

import 'package:material_ui/material_ui.dart';

import '../../../design_system/components/mm_tone.dart';
import '../../../design_system/tokens.g.dart';

/// « Comment ces chiffres sont calculés » (lot C1, maquette C1-3) : les mêmes définitions que la console Web.
class ConsoleDefinitionsPage extends StatelessWidget {
  const ConsoleDefinitionsPage({super.key});

  static const route = '/admin/definitions';

  static const items = <(IconData, MmTone, String, String)>[
    (MmIcons.sales, MmTone.ok, 'Ventes', 'Commandes non annulées de toutes les boutiques, à la date de la commande.'),
    (
      MmIcons.cashedPlatform,
      MmTone.ok,
      'Encaissé par BurkiBuy',
      'Mobile money vérifié par l\'équipe, et espèces reçues par un livreur de BurkiBuy, à la date de réception.',
    ),
    (
      MmIcons.cashedSellers,
      MmTone.ok,
      'Encaissé par les vendeurs',
      'Espèces reçues par les vendeurs à la livraison ou au retrait, à la date de réception.',
    ),
    (
      MmIcons.forSellers,
      MmTone.ok,
      'Pour les vendeurs',
      'Aujourd\'hui : argent disponible des vendeurs et retraits demandés, pas encore envoyés.',
    ),
    (
      MmIcons.toCollect,
      MmTone.wait,
      'Reste à encaisser',
      'Commandes déjà livrées ou retirées, pas encore payées entièrement.',
    ),
    (
      MmIcons.lowStock,
      MmTone.wait,
      'Stock bas',
      'Articles de la boutique BurkiBuy au seuil d\'alerte ou en rupture. Les ruptures des vendeurs sont sur leur fiche.',
    ),
  ];

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: MmColors.background,
    appBar: AppBar(title: const Text('Comment c\'est calculé')),
    body: ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          decoration: BoxDecoration(color: MmColors.tile, borderRadius: BorderRadius.circular(16)),
          child: Column(
            children: [
              for (final (i, (icon, tone, title, text)) in items.indexed)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  decoration: BoxDecoration(
                    border: i == items.length - 1 ? null : const Border(bottom: BorderSide(color: MmColors.border)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      MmToneIcon(icon, tone: tone),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
                            const SizedBox(height: 2),
                            Text(text, style: const TextStyle(fontSize: 13.5, color: MmColors.inkMuted)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        const Row(
          children: [
            Icon(Icons.check, size: 18, color: MmColors.inkMuted),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Les mêmes définitions servent sur la console Web.',
                style: TextStyle(fontSize: 13, color: MmColors.inkMuted),
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

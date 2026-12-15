import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/tokens.g.dart';
import '../../personalization/data/models_3d.dart';
import '../../personalization/domain/editor_fonts.dart';

/// Crédits des modèles 3D déposés par l'atelier (produits publiés), pour les licences qui
/// exigent de citer l'auteur (CC BY…).
final modelCreditsProvider = FutureProvider.autoDispose<List<({String product, Map<String, String> credit})>>((
  ref,
) async {
  final rows = await ref
      .watch(supabaseClientProvider)
      .from('product_3d_models')
      .select('credit, products(name)')
      .not('credit', 'is', null);
  return [
    for (final r in rows)
      (
        product: ((r['products'] as Map<String, dynamic>?)?['name'] as String?) ?? '',
        credit: (r['credit'] as Map<String, dynamic>).map((k, v) => MapEntry(k, '$v')),
      ),
  ];
});

/// « Crédits » (profil) : œuvres de tiers utilisées par l'application et leurs licences (lot 5.7).
class CreditsPage extends ConsumerWidget {
  const CreditsPage({super.key});

  static const route = '/profil/credits';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final muted = text.bodySmall?.copyWith(color: MmColors.inkMuted);
    final models = ref.watch(modelCreditsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Crédits')),
      body: ListView(
        padding: const EdgeInsets.all(MmSizes.pageGutter),
        children: [
          MmTile(
            title: 'Modèles 3D',
            icon: Icons.view_in_ar,
            children: [
              ...switch (models) {
                AsyncData(:final value) when value.isNotEmpty => [
                  for (final m in value) ...[
                    Text(creditLine(m.credit), style: text.bodyMedium),
                    Text(
                      [
                        if (m.product.isNotEmpty) 'Article : ${m.product}',
                        'modifié par MON MOOD.',
                        if (m.credit['source'] != null) m.credit['source']!,
                      ].join(' · '),
                      style: muted,
                    ),
                    const SizedBox(height: MmSpace.s2),
                  ],
                ],
                AsyncLoading() => [const LinearProgressIndicator(color: MmColors.primary)],
                _ => [Text('Modèles 3D créés pour MON MOOD.', style: muted)],
              },
            ],
          ),
          const SizedBox(height: MmSpace.s4),
          MmTile(
            title: 'Polices de caractères',
            icon: Icons.text_fields,
            children: [
              Text({'Poppins', 'Inter', for (final f in editorFonts) f.family}.join(', '), style: text.bodyMedium),
              Text('Licence SIL Open Font License 1.1.', style: muted),
            ],
          ),
          const SizedBox(height: MmSpace.s4),
          MmTile(
            title: 'Composants',
            icon: Icons.extension_outlined,
            children: [
              Text('Aperçu 3D : <model-viewer> (Google), licence Apache 2.0.', style: text.bodyMedium),
              const SizedBox(height: MmSpace.s3),
              MmButton(
                label: 'Licences des composants open source',
                variant: MmButtonVariant.secondary,
                onPressed: () => showLicensePage(context: context, applicationName: 'MON MOOD.'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

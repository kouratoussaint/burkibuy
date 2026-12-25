import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/config/contact.dart';
import '../../design_system/components/mm_banner.dart';
import '../../design_system/components/mm_tile.dart';
import '../../design_system/tokens.g.dart';
import 'legal_document.dart';

/// Lecture d'un texte juridique (accessible avec ou sans compte).
class LegalPage extends ConsumerWidget {
  const LegalPage({required this.id, super.key});

  final String id;

  static const route = '/legal/:id';
  static String routeFor(String id) => '/legal/$id';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final doc = ref.watch(legalDocumentProvider(id));
    return Scaffold(
      appBar: AppBar(title: Text(doc.value?.title ?? 'Informations légales')),
      body: switch (doc) {
        AsyncData(:final value) => LegalDocumentView(value),
        AsyncError() => const Padding(
          padding: EdgeInsets.all(MmSizes.pageGutter),
          child: MmBanner(kind: MmBannerKind.error, message: 'Document introuvable.'),
        ),
        _ => const Center(child: CircularProgressIndicator(color: MmColors.primary)),
      },
    );
  }
}

class LegalDocumentView extends StatelessWidget {
  const LegalDocumentView(this.doc, {super.key});

  final LegalDocument doc;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final body = text.bodyMedium?.copyWith(height: 1.5);
    Widget rich(String s, {TextStyle? style}) => Text.rich(
      TextSpan(
        children: [
          for (final (t, bold) in legalSpans(s))
            TextSpan(
              text: t,
              style: bold ? const TextStyle(fontWeight: FontWeight.w700) : null,
            ),
        ],
      ),
      style: style ?? body,
    );
    Widget bullet(String marker, String s, {double indent = 0}) => Padding(
      padding: EdgeInsets.only(left: indent, bottom: MmSpace.s1),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 22, child: Text(marker, style: body)),
          Expanded(child: rich(s)),
        ],
      ),
    );
    return ListView(
      padding: const EdgeInsets.all(MmSizes.pageGutter),
      children: [
        MmTile(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(color: MmColors.iconTint, borderRadius: BorderRadius.circular(12)),
              child: Icon(switch (doc.id) {
                LegalIds.privacy => Icons.privacy_tip_outlined,
                LegalIds.deletion => Icons.person_remove_outlined,
                LegalIds.sellers => Icons.storefront_outlined,
                _ => Icons.gavel_outlined,
              }, color: MmColors.ink),
            ),
            Text(doc.title, style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            Text(
              'Version du ${legalVersionDate(doc.version)}',
              style: text.bodySmall?.copyWith(color: MmColors.inkMuted),
            ),
            for (final b in doc.blocks)
              switch (b.type) {
                'h2' => Padding(
                  padding: const EdgeInsets.only(top: MmSpace.s2),
                  child: Text(b.text!, style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                ),
                'ul' || 'ol' => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (i, item) in b.items.indexed) ...[
                      bullet(b.type == 'ol' ? '${i + 1}.' : '•', item.text),
                      for (final c in item.children) bullet('–', c, indent: 22),
                    ],
                  ],
                ),
                'table' => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final r in b.rows)
                      Container(
                        padding: const EdgeInsets.symmetric(vertical: MmSpace.s2),
                        decoration: const BoxDecoration(
                          border: Border(bottom: BorderSide(color: MmColors.border)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            rich(r.first, style: body?.copyWith(fontWeight: FontWeight.w600)),
                            for (final (i, cell) in r.indexed.skip(1))
                              rich('${b.header.length > i ? '${b.header[i]} : ' : ''}$cell'),
                          ],
                        ),
                      ),
                  ],
                ),
                _ => rich(b.text ?? ''),
              },
          ],
        ),
      ],
    );
  }
}

/// Compte → « Conditions et confidentialité ».
class LegalIndexPage extends ConsumerWidget {
  const LegalIndexPage({super.key});

  static const route = '/legal';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final contact = ref.watch(shopContactProvider).value ?? const ShopContact();
    const docs = [
      (LegalIds.terms, 'Conditions générales d’utilisation et de vente', Icons.gavel_outlined),
      (LegalIds.privacy, 'Politique de confidentialité', Icons.privacy_tip_outlined),
      (LegalIds.deletion, 'Suppression de compte', Icons.person_remove_outlined),
      (LegalIds.sellers, 'Conditions des vendeurs', Icons.storefront_outlined),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('Conditions et confidentialité')),
      body: ListView(
        padding: const EdgeInsets.all(MmSizes.pageGutter),
        children: [
          MmTile(
            padding: const EdgeInsets.symmetric(vertical: MmSpace.s2),
            children: [
              for (final (id, label, icon) in docs)
                ListTile(
                  leading: Icon(icon),
                  title: Text(label),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push(LegalPage.routeFor(id)),
                ),
            ],
          ),
          const SizedBox(height: MmSpace.s3),
          Text(
            [
              'Une question sur vos données ?',
              [contact.email, contact.phone].where((s) => s.isNotEmpty).join(' · '),
            ].join('\n'),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

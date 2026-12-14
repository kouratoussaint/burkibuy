import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/tokens.g.dart';
import '../../catalog/presentation/shop/product_page.dart';
import '../data/templates_repository.dart';
import 'creation_thumbnail.dart';
import 'templates_providers.dart';

/// « Nos collections » (planche 06, Accueil → Voir tout ; Créer → Utiliser un modèle) :
/// les collections publiées et leurs modèles. [collectionId] : une seule collection.
class CollectionsPage extends ConsumerWidget {
  const CollectionsPage({super.key, this.collectionId});

  static const route = '/collections';
  static String routeFor([String? collectionId]) =>
      Uri(path: route, queryParameters: {'collection': ?collectionId}).toString();

  final String? collectionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalog = ref.watch(templateCatalogProvider);
    final text = Theme.of(context).textTheme;
    final title = catalog.value?.collections.where((c) => c.id == collectionId).firstOrNull?.name ?? 'Nos collections';
    return Scaffold(
      appBar: AppBar(title: Text(collectionId == null ? 'Nos collections' : title)),
      body: RefreshIndicator(
        color: MmColors.primary,
        onRefresh: () => ref.refresh(templateCatalogProvider.future),
        child: switch (catalog) {
          AsyncData(:final value) => _content(context, value, text),
          AsyncError(:final error) => ListView(
            padding: const EdgeInsets.all(MmSizes.pageGutter),
            children: [
              MmBanner(
                kind: MmBannerKind.error,
                message: error is TemplateFailure ? error.message : 'Collections indisponibles. Tirez pour réessayer.',
              ),
            ],
          ),
          _ => const Center(child: CircularProgressIndicator(color: MmColors.primary)),
        },
      ),
    );
  }

  Widget _content(BuildContext context, TemplateCatalog catalog, TextTheme text) {
    final collections = collectionId == null
        ? catalog.visibleCollections
        : catalog.visibleCollections.where((c) => c.id == collectionId).toList();
    final loose = collectionId == null ? catalog.of(null) : const <DesignTemplate>[];
    if (collections.isEmpty && loose.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(MmSizes.pageGutter),
        children: [
          const SizedBox(height: MmSpace.s8),
          const Icon(Icons.auto_awesome_mosaic_outlined, size: 48, color: MmColors.disabled),
          const SizedBox(height: MmSpace.s3),
          Text('Les collections arrivent bientôt.', textAlign: TextAlign.center, style: text.titleMedium),
        ],
      );
    }
    return ListView(
      padding: const EdgeInsets.all(MmSizes.pageGutter),
      children: [
        for (final c in collections) ...[
          if (collectionId == null) Text(c.name, style: text.titleMedium),
          if (c.description != null) ...[
            const SizedBox(height: MmSpace.s1),
            Text(c.description!, style: text.bodySmall?.copyWith(color: MmColors.inkMuted)),
          ],
          const SizedBox(height: MmSpace.s3),
          _Grid(templates: catalog.of(c.id)),
          const SizedBox(height: MmSpace.s6),
        ],
        if (loose.isNotEmpty) ...[
          Text('Autres modèles', style: text.titleMedium),
          const SizedBox(height: MmSpace.s3),
          _Grid(templates: loose),
        ],
      ],
    );
  }
}

class _Grid extends StatelessWidget {
  const _Grid({required this.templates});
  final List<DesignTemplate> templates;

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 200,
        mainAxisSpacing: MmSpace.s3,
        crossAxisSpacing: MmSpace.s3,
        childAspectRatio: 0.72,
      ),
      itemCount: templates.length,
      itemBuilder: (_, i) => TemplateCard(template: templates[i]),
    );
  }
}

/// Carte d'un modèle : aperçu de la version publiée, nom, article. Ouvre la fiche produit
/// avec le modèle choisi (boutons selon D12).
class TemplateCard extends StatelessWidget {
  const TemplateCard({super.key, required this.template});
  final DesignTemplate template;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Material(
      color: MmColors.tile,
      borderRadius: BorderRadius.circular(MmRadius.tile),
      child: InkWell(
        borderRadius: BorderRadius.circular(MmRadius.tile),
        onTap: () => context.push(ProductPage.routeFor(template.productId, templateId: template.id)),
        child: Padding(
          padding: const EdgeInsets.all(MmSpace.s2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: DocumentThumbnail(document: template.current!.document)),
              const SizedBox(height: MmSpace.s2),
              Text(template.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: text.titleSmall),
              Text(
                template.customizable ? (template.productName ?? '') : '${template.productName ?? ''} · tel quel',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.bodySmall?.copyWith(color: MmColors.inkMuted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Section « Nos collections » de l'Accueil (maquette) : une carte par collection.
/// Masquée tant qu'aucune collection n'est publiée.
class HomeCollectionsSection extends ConsumerWidget {
  const HomeCollectionsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalog = ref.watch(templateCatalogProvider).value;
    final collections = catalog?.visibleCollections ?? const [];
    if (catalog == null || collections.isEmpty) return const SizedBox.shrink();
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: MmSpace.s4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text('Nos collections', style: text.titleMedium)),
              TextButton(onPressed: () => context.push(CollectionsPage.route), child: const Text('Voir tout')),
            ],
          ),
          const SizedBox(height: MmSpace.s2),
          SizedBox(
            height: 150,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: collections.length,
              separatorBuilder: (_, _) => const SizedBox(width: MmSpace.s3),
              itemBuilder: (_, i) {
                final c = collections[i];
                final cover = catalog.of(c.id).first.current!.document;
                return Semantics(
                  button: true,
                  label: 'Collection ${c.name}',
                  excludeSemantics: true,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(MmRadius.tile),
                    onTap: () => context.push(CollectionsPage.routeFor(c.id)),
                    child: SizedBox(
                      width: 150,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: DocumentThumbnail(document: cover, background: MmColors.tile),
                          ),
                          const SizedBox(height: MmSpace.s1),
                          Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: text.labelMedium),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

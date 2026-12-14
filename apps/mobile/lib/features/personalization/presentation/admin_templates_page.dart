import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/tokens.g.dart';
import '../../catalog/domain/catalog_helpers.dart';
import '../../catalog/presentation/admin/catalog_admin_providers.dart';
import '../data/templates_repository.dart';
import 'admin_zones_page.dart';
import 'creation_thumbnail.dart';
import 'editor/design_editor_page.dart';
import 'templates_providers.dart';

/// Module admin « Personnalisation » : zones (zones.manage) et modèles (templates.manage).
/// Avec une seule de ces permissions, la page correspondante s'ouvre directement.
class AdminPersonalizationPage extends ConsumerWidget {
  const AdminPersonalizationPage({super.key});

  static const route = '/admin/personnalisation';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    final zones = perms.contains('zones.manage');
    final templates = perms.contains('templates.manage');
    if (zones && !templates) return const AdminZonesPage();
    if (templates && !zones) return const AdminTemplatesPage();
    final text = Theme.of(context).textTheme;
    Widget entry(IconData icon, String title, String subtitle, String route) => Padding(
      padding: const EdgeInsets.only(bottom: MmSpace.s3),
      child: Material(
        color: MmColors.tile,
        borderRadius: BorderRadius.circular(MmRadius.tile),
        child: InkWell(
          borderRadius: BorderRadius.circular(MmRadius.tile),
          onTap: () => context.push(route),
          child: Padding(
            padding: const EdgeInsets.all(MmSizes.tilePadding),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(color: MmColors.iconTint, borderRadius: BorderRadius.circular(MmRadius.lg)),
                  child: Icon(icon, color: MmColors.ink),
                ),
                const SizedBox(width: MmSpace.s3),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: text.titleSmall),
                      Text(subtitle, style: text.bodySmall?.copyWith(color: MmColors.inkMuted)),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right, color: MmColors.inkMuted),
              ],
            ),
          ),
        ),
      ),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Personnalisation')),
      body: ListView(
        padding: const EdgeInsets.all(MmSizes.pageGutter),
        children: [
          if (zones)
            entry(
              Icons.crop_free,
              'Zones de personnalisation',
              'Où et sur quelle taille le client peut créer, par produit.',
              AdminZonesPage.route,
            ),
          if (templates)
            entry(
              Icons.auto_awesome_mosaic_outlined,
              'Modèles prédéfinis',
              'Collections et modèles proposés aux clients.',
              AdminTemplatesPage.route,
            ),
          if (!zones && !templates)
            const MmBanner(kind: MmBannerKind.info, message: 'Aucune permission de personnalisation.'),
        ],
      ),
    );
  }
}

/// Modèles prédéfinis (Lot 07 §5 ; D12) : collections, modèles, conception dans l'atelier,
/// publication de versions (templates.publish), archivage.
class AdminTemplatesPage extends ConsumerWidget {
  const AdminTemplatesPage({super.key});

  static const route = '/admin/personnalisation/modeles';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final templates = ref.watch(adminTemplatesProvider);
    final collections = ref.watch(adminCollectionsProvider);
    final text = Theme.of(context).textTheme;
    final cols = collections.value ?? const <TemplateCollection>[];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Modèles prédéfinis'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: MmSpace.s2),
            child: IconButton.filled(
              tooltip: 'Nouveau modèle',
              style: IconButton.styleFrom(backgroundColor: MmColors.primary, foregroundColor: MmColors.onPrimary),
              icon: const Icon(Icons.add),
              onPressed: () => _editTemplate(context, ref, null, cols),
            ),
          ),
        ],
      ),
      body: RefreshIndicator(
        color: MmColors.primary,
        onRefresh: () async {
          ref.invalidate(adminTemplatesProvider);
          ref.invalidate(adminCollectionsProvider);
          await ref.read(adminTemplatesProvider.future);
        },
        child: ListView(
          padding: const EdgeInsets.all(MmSizes.pageGutter),
          children: [
            Text('Collections', style: text.titleMedium),
            const SizedBox(height: MmSpace.s2),
            Wrap(
              spacing: MmSpace.s2,
              runSpacing: MmSpace.s2,
              children: [
                for (final c in cols)
                  ActionChip(
                    avatar: Icon(
                      c.status == PublicationStatus.published ? Icons.public : Icons.visibility_off_outlined,
                      size: 16,
                      color: c.status == PublicationStatus.published ? MmColors.success : MmColors.inkMuted,
                    ),
                    label: Text(c.name),
                    tooltip: c.status.label,
                    onPressed: () => _editCollection(context, ref, c),
                  ),
                ActionChip(
                  avatar: const Icon(Icons.add, size: 16),
                  label: const Text('Collection'),
                  onPressed: () => _editCollection(context, ref, null),
                ),
              ],
            ),
            const SizedBox(height: MmSpace.s6),
            Text('Modèles', style: text.titleMedium),
            const SizedBox(height: MmSpace.s2),
            switch (templates) {
              AsyncData(:final value) when value.isEmpty => Text(
                'Aucun modèle : touchez « + » pour en créer un.',
                style: text.bodyMedium?.copyWith(color: MmColors.inkMuted),
              ),
              AsyncData(:final value) => Column(
                children: [
                  for (final t in value)
                    Padding(
                      padding: const EdgeInsets.only(bottom: MmSpace.s3),
                      child: _TemplateRow(template: t, collections: cols),
                    ),
                ],
              ),
              AsyncError(:final error) => MmBanner(
                kind: MmBannerKind.error,
                message: error is TemplateFailure ? error.message : 'Modèles indisponibles. Tirez pour réessayer.',
              ),
              _ => const Padding(
                padding: EdgeInsets.all(MmSpace.s6),
                child: Center(child: CircularProgressIndicator(color: MmColors.primary)),
              ),
            },
          ],
        ),
      ),
    );
  }
}

class _TemplateRow extends ConsumerWidget {
  const _TemplateRow({required this.template, required this.collections});
  final DesignTemplate template;
  final List<TemplateCollection> collections;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = template;
    final text = Theme.of(context).textTheme;
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    final canPublish = perms.contains('templates.publish');
    final collection = collections.where((c) => c.id == t.collectionId).firstOrNull?.name;
    final doc = t.draftDocument ?? t.current?.document;
    final badge = switch (t.status) {
      PublicationStatus.published => ('Publié · v${t.current?.versionNo ?? '?'}', MmColors.success),
      PublicationStatus.archived => ('Archivé', MmColors.inkMuted),
      PublicationStatus.draft => ('Brouillon', MmColors.warning),
    };
    Future<void> run(Future<void> Function() op, String done) async {
      try {
        await op();
        ref.invalidate(adminTemplatesProvider);
        ref.invalidate(templateCatalogProvider);
        if (context.mounted) MmToast.show(context, done, kind: MmBannerKind.success);
      } on TemplateFailure catch (e) {
        if (context.mounted) MmToast.show(context, e.message, kind: MmBannerKind.error);
      }
    }

    final repo = ref.read(templatesRepositoryProvider);
    return Material(
      color: MmColors.tile,
      borderRadius: BorderRadius.circular(MmRadius.tile),
      child: InkWell(
        borderRadius: BorderRadius.circular(MmRadius.tile),
        onTap: () => context.push(DesignEditorPage.routeForTemplate(t.id)),
        child: Padding(
          padding: const EdgeInsets.all(MmSpace.s3),
          child: Row(
            children: [
              SizedBox(
                width: 64,
                height: 76,
                child: doc == null
                    ? const DecoratedBox(
                        decoration: BoxDecoration(color: MmColors.background),
                        child: Icon(Icons.brush_outlined, color: MmColors.disabled),
                      )
                    : DocumentThumbnail(document: doc),
              ),
              const SizedBox(width: MmSpace.s3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(t.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: text.titleSmall),
                    Text(
                      [t.productName ?? 'Produit', ?collection].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodySmall?.copyWith(color: MmColors.inkMuted),
                    ),
                    const SizedBox(height: MmSpace.s1),
                    Wrap(
                      spacing: MmSpace.s1,
                      runSpacing: MmSpace.s1,
                      children: [
                        _Badge(badge.$1, badge.$2),
                        if (!t.customizable) const _Badge('Commander seul', MmColors.inkMuted),
                      ],
                    ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                tooltip: 'Actions',
                onSelected: (a) async {
                  switch (a) {
                    case 'design':
                      await context.push(DesignEditorPage.routeForTemplate(t.id));
                      ref.invalidate(adminTemplatesProvider);
                    case 'info':
                      await _editTemplate(context, ref, t, collections);
                    case 'publish':
                      await run(() => repo.publish(t.id), 'Nouvelle version publiée.');
                    case 'archive':
                      await run(() => repo.setStatus(t.id, PublicationStatus.archived), 'Modèle archivé.');
                    case 'restore':
                      await run(() => repo.setStatus(t.id, PublicationStatus.published), 'Modèle de nouveau publié.');
                    case 'delete':
                      await run(() async {
                        if (!await repo.delete(t.id)) {
                          throw const TemplateFailure('Un modèle déjà publié s\'archive.');
                        }
                      }, 'Modèle supprimé.');
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'design', child: Text('Concevoir dans l\'atelier')),
                  const PopupMenuItem(value: 'info', child: Text('Informations')),
                  if (canPublish && t.draftDocument != null)
                    const PopupMenuItem(value: 'publish', child: Text('Publier le brouillon')),
                  if (t.status == PublicationStatus.published)
                    const PopupMenuItem(value: 'archive', child: Text('Archiver')),
                  if (t.status == PublicationStatus.archived && t.current != null && canPublish)
                    const PopupMenuItem(value: 'restore', child: Text('Publier à nouveau')),
                  if (t.current == null)
                    const PopupMenuItem(
                      value: 'delete',
                      child: Text('Supprimer', style: TextStyle(color: MmColors.error)),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.label, this.color);
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: MmSpace.s2, vertical: 2),
    decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(MmRadius.sm)),
    child: Text(
      label,
      style: Theme.of(context).textTheme.labelSmall?.copyWith(color: MmColors.ink, fontWeight: FontWeight.w600),
    ),
  );
}

Future<void> _editCollection(BuildContext context, WidgetRef ref, TemplateCollection? c) async {
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: MmColors.tile,
    builder: (_) => _CollectionSheet(collection: c),
  );
  if (saved == true) {
    ref.invalidate(adminCollectionsProvider);
    ref.invalidate(templateCatalogProvider);
  }
}

class _CollectionSheet extends ConsumerStatefulWidget {
  const _CollectionSheet({this.collection});
  final TemplateCollection? collection;

  @override
  ConsumerState<_CollectionSheet> createState() => _CollectionSheetState();
}

class _CollectionSheetState extends ConsumerState<_CollectionSheet> {
  late final _name = TextEditingController(text: widget.collection?.name);
  late final _description = TextEditingController(text: widget.collection?.description);
  late PublicationStatus _status = widget.collection?.status ?? PublicationStatus.draft;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(templatesRepositoryProvider)
          .saveCollection(
            id: widget.collection?.id,
            name: _name.text,
            description: _description.text,
            status: _status,
            position: widget.collection?.position ?? 0,
          );
      if (mounted) Navigator.pop(context, true);
    } on TemplateFailure catch (e) {
      if (mounted) MmToast.show(context, e.message, kind: MmBannerKind.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    setState(() => _busy = true);
    try {
      await ref.read(templatesRepositoryProvider).deleteCollection(widget.collection!.id);
      if (mounted) Navigator.pop(context, true);
    } on TemplateFailure catch (e) {
      if (mounted) MmToast.show(context, e.message, kind: MmBannerKind.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(MmSizes.pageGutter, 0, MmSizes.pageGutter, MmSpace.s4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(widget.collection == null ? 'Nouvelle collection' : 'Collection', style: text.titleMedium),
              const SizedBox(height: MmSpace.s3),
              TextField(
                key: const Key('collection-name'),
                controller: _name,
                maxLength: 60,
                decoration: const InputDecoration(labelText: 'Nom (ex. : Africa Style)'),
              ),
              TextField(
                controller: _description,
                maxLength: 300,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Description (facultatif)'),
              ),
              const SizedBox(height: MmSpace.s2),
              SegmentedButton<PublicationStatus>(
                showSelectedIcon: false,
                segments: [for (final s in PublicationStatus.values) ButtonSegment(value: s, label: Text(s.label))],
                selected: {_status},
                onSelectionChanged: (s) => setState(() => _status = s.first),
              ),
              const SizedBox(height: MmSpace.s2),
              Text(
                'Seules les collections publiées apparaissent dans « Nos collections ».',
                style: text.bodySmall?.copyWith(color: MmColors.inkMuted),
              ),
              const SizedBox(height: MmSpace.s4),
              Row(
                children: [
                  if (widget.collection != null) ...[
                    Expanded(
                      child: MmButton(
                        label: 'Supprimer',
                        variant: MmButtonVariant.secondary,
                        onPressed: _busy ? null : _delete,
                      ),
                    ),
                    const SizedBox(width: MmSpace.s3),
                  ],
                  Expanded(
                    child: MmButton(label: 'Enregistrer', onPressed: _busy ? null : _save),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Création ([template] null) ou informations d'un modèle : produit, nom, collection,
/// description, réglage D12.
Future<void> _editTemplate(
  BuildContext context,
  WidgetRef ref,
  DesignTemplate? template,
  List<TemplateCollection> collections,
) async {
  final createdId = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: MmColors.tile,
    builder: (_) => _TemplateSheet(template: template, collections: collections),
  );
  if (createdId == null) return;
  ref.invalidate(adminTemplatesProvider);
  ref.invalidate(templateCatalogProvider);
  if (template == null && context.mounted) {
    await context.push(DesignEditorPage.routeForTemplate(createdId));
    ref.invalidate(adminTemplatesProvider);
  }
}

class _TemplateSheet extends ConsumerStatefulWidget {
  const _TemplateSheet({required this.template, required this.collections});
  final DesignTemplate? template;
  final List<TemplateCollection> collections;

  @override
  ConsumerState<_TemplateSheet> createState() => _TemplateSheetState();
}

class _TemplateSheetState extends ConsumerState<_TemplateSheet> {
  late final _name = TextEditingController(text: widget.template?.name);
  late final _description = TextEditingController(text: widget.template?.description);
  late String? _productId = widget.template?.productId;
  late String? _collectionId = widget.template?.collectionId;
  late bool _customizable = widget.template?.customizable ?? true;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty || _productId == null) {
      MmToast.show(context, 'Choisissez un produit et un nom.', kind: MmBannerKind.warning);
      return;
    }
    setState(() => _busy = true);
    final repo = ref.read(templatesRepositoryProvider);
    try {
      final t = widget.template;
      if (t == null) {
        final id = await repo.createTemplate(
          productId: _productId!,
          name: _name.text,
          collectionId: _collectionId,
          description: _description.text,
          customizable: _customizable,
        );
        if (mounted) Navigator.pop(context, id);
      } else {
        await repo.updateTemplate(
          t.id,
          name: _name.text,
          collectionId: _collectionId,
          description: _description.text,
          customizable: _customizable,
        );
        if (mounted) Navigator.pop(context, t.id);
      }
    } on TemplateFailure catch (e) {
      if (mounted) MmToast.show(context, e.message, kind: MmBannerKind.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final products = ref.watch(adminProductsProvider((search: '', status: null))).value ?? const [];
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(MmSizes.pageGutter, 0, MmSizes.pageGutter, MmSpace.s4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(widget.template == null ? 'Nouveau modèle' : 'Informations du modèle', style: text.titleMedium),
              const SizedBox(height: MmSpace.s3),
              DropdownButtonFormField<String>(
                key: const Key('template-product'),
                initialValue: _productId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Produit'),
                items: [
                  for (final p in products.where((p) => p.status != PublicationStatus.archived))
                    DropdownMenuItem(
                      value: p.id,
                      child: Text(p.name, overflow: TextOverflow.ellipsis),
                    ),
                ],
                // Le produit d'un modèle ne change plus (ses zones et ses versions en dépendent).
                onChanged: widget.template == null ? (v) => setState(() => _productId = v) : null,
              ),
              const SizedBox(height: MmSpace.s3),
              TextField(
                key: const Key('template-name'),
                controller: _name,
                maxLength: 80,
                decoration: const InputDecoration(labelText: 'Nom (ex. : Drapeau et prénom)'),
              ),
              DropdownButtonFormField<String?>(
                initialValue: _collectionId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Collection'),
                items: [
                  const DropdownMenuItem(value: null, child: Text('Aucune')),
                  for (final c in widget.collections) DropdownMenuItem(value: c.id, child: Text(c.name)),
                ],
                onChanged: (v) => setState(() => _collectionId = v),
              ),
              const SizedBox(height: MmSpace.s3),
              TextField(
                controller: _description,
                maxLength: 500,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Description (facultatif)'),
              ),
              SwitchListTile(
                key: const Key('template-customizable'),
                contentPadding: EdgeInsets.zero,
                value: _customizable,
                activeThumbColor: MmColors.primary,
                onChanged: (v) => setState(() => _customizable = v),
                title: const Text('Personnalisable par le client'),
                subtitle: Text(
                  _customizable ? 'Boutons « Commander » et « Personnaliser »' : 'Bouton « Commander » seul',
                  style: text.bodySmall,
                ),
              ),
              const SizedBox(height: MmSpace.s3),
              MmButton(
                label: widget.template == null ? 'Créer et concevoir' : 'Enregistrer',
                onPressed: _busy ? null : _save,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

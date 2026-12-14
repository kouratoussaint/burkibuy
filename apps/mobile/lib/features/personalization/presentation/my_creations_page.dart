import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/tokens.g.dart';
import '../data/creation_store.dart';
import '../data/creations_repository.dart';
import 'collections_page.dart';
import 'creation_thumbnail.dart';
import 'creations_providers.dart';
import 'editor/design_editor_page.dart';

const _withdrawnMessage =
    'Cet article a été retiré du catalogue : la création ne peut plus être modifiée. Vous pouvez la supprimer.';

String _date(DateTime d) {
  final l = d.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(l.day)}/${two(l.month)}/${l.year} à ${two(l.hour)}:${two(l.minute)}';
}

/// « Mes créations » (planche 12 n° 8 « Voir tout », n° 13 Profil) : toutes les créations,
/// la plus récente d'abord, avec leur état (enregistrée, sur ce téléphone, conflit).
class MyCreationsPage extends ConsumerWidget {
  const MyCreationsPage({super.key});

  static const route = '/creations';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final creations = ref.watch(myCreationsProvider);
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Mes créations')),
      body: RefreshIndicator(
        color: MmColors.primary,
        onRefresh: () => ref.read(myCreationsProvider.notifier).reload(),
        child: switch (creations) {
          AsyncData(:final value) when value.isEmpty => ListView(
            padding: const EdgeInsets.all(MmSizes.pageGutter),
            children: [
              const SizedBox(height: MmSpace.s8),
              const Icon(Icons.brush_outlined, size: 48, color: MmColors.disabled),
              const SizedBox(height: MmSpace.s3),
              Text('Aucune création pour l\'instant', textAlign: TextAlign.center, style: text.titleMedium),
              const SizedBox(height: MmSpace.s2),
              Text(
                'Choisissez un article dans la Boutique puis touchez « Personnaliser ».',
                textAlign: TextAlign.center,
                style: text.bodyMedium?.copyWith(color: MmColors.inkMuted),
              ),
            ],
          ),
          AsyncData(:final value) => ListView.separated(
            padding: const EdgeInsets.all(MmSizes.pageGutter),
            itemCount: value.length,
            separatorBuilder: (_, _) => const SizedBox(height: MmSpace.s3),
            itemBuilder: (_, i) => CreationRow(creation: value[i]),
          ),
          AsyncError() => ListView(
            padding: const EdgeInsets.all(MmSizes.pageGutter),
            children: const [
              MmBanner(kind: MmBannerKind.error, message: 'Impossible de lire vos créations. Tirez pour réessayer.'),
            ],
          ),
          _ => const Center(child: CircularProgressIndicator(color: MmColors.primary)),
        },
      ),
    );
  }
}

/// Ligne d'une création : vignette, titre, produit, date, état, actions.
class CreationRow extends ConsumerWidget {
  const CreationRow({super.key, required this.creation});
  final LocalCreation creation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = creation;
    final text = Theme.of(context).textTheme;
    final (String? badge, Color badgeColor) = c.withdrawn
        ? ('Article retiré', MmColors.inkMuted)
        : switch (c.state) {
            SyncState.conflict => ('Modifiée ailleurs', MmColors.error),
            SyncState.pending => ('Sur ce téléphone', MmColors.warning),
            SyncState.synced => (c.lastVersionNo == null ? null : 'Version ${c.lastVersionNo}', MmColors.success),
          };
    return Material(
      color: MmColors.tile,
      borderRadius: BorderRadius.circular(MmRadius.tile),
      elevation: 0,
      child: InkWell(
        borderRadius: BorderRadius.circular(MmRadius.tile),
        onTap: () => _open(context, ref),
        child: Padding(
          padding: const EdgeInsets.all(MmSpace.s3),
          child: Row(
            children: [
              SizedBox(width: 72, height: 72, child: CreationThumbnail(creation: c)),
              const SizedBox(width: MmSpace.s3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: text.titleSmall),
                    if (c.productName != null)
                      Text(
                        c.productName!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodySmall?.copyWith(color: MmColors.inkMuted),
                      ),
                    Text('Modifiée le ${_date(c.updatedAt)}', style: text.bodySmall),
                    if (badge != null) ...[
                      const SizedBox(height: MmSpace.s1),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: MmSpace.s2, vertical: 2),
                        decoration: BoxDecoration(
                          color: badgeColor.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(MmRadius.sm),
                        ),
                        child: Text(
                          badge,
                          style: text.labelSmall?.copyWith(color: MmColors.ink, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              PopupMenuButton<String>(
                tooltip: 'Actions',
                icon: const Icon(Icons.more_vert),
                onSelected: (action) => _act(context, ref, action),
                itemBuilder: (_) => [
                  if (!c.withdrawn) ...[
                    if (c.state == SyncState.conflict)
                      const PopupMenuItem(value: 'conflict', child: Text('Choisir la version')),
                    const PopupMenuItem(value: 'open', child: Text('Ouvrir')),
                    const PopupMenuItem(value: 'rename', child: Text('Renommer')),
                    const PopupMenuItem(value: 'duplicate', child: Text('Dupliquer')),
                  ],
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

  Future<void> _open(BuildContext context, WidgetRef ref) async {
    if (creation.withdrawn) {
      MmToast.show(context, _withdrawnMessage);
      return;
    }
    if (creation.state == SyncState.conflict) {
      final choice = await showConflictDialog(context, creation);
      if (choice == null || !context.mounted) return;
      await ref.read(myCreationsProvider.notifier).resolve(creation.id, choice);
      return;
    }
    context.push(DesignEditorPage.routeForCreation(creation.id));
  }

  Future<void> _act(BuildContext context, WidgetRef ref, String action) async {
    final notifier = ref.read(myCreationsProvider.notifier);
    switch (action) {
      case 'open' || 'conflict':
        await _open(context, ref);
      case 'rename':
        final title = await _askTitle(context, creation.title);
        if (title != null) await notifier.rename(creation.id, title);
      case 'duplicate':
        await notifier.duplicate(creation.id);
        if (context.mounted) MmToast.show(context, 'Copie créée.', kind: MmBannerKind.success);
      case 'delete':
        final ok = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Supprimer la création ?'),
            content: Text('« ${creation.title} » et ses versions seront supprimées définitivement.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annuler')),
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                style: TextButton.styleFrom(foregroundColor: MmColors.error),
                child: const Text('Supprimer'),
              ),
            ],
          ),
        );
        if (ok != true) return;
        try {
          await notifier.delete(creation.id);
          if (context.mounted) MmToast.show(context, 'Création supprimée.');
        } on CreationOffline {
          if (context.mounted) {
            MmToast.show(context, 'Connexion nécessaire pour supprimer cette création.', kind: MmBannerKind.warning);
          }
        } on CreationRejected catch (e) {
          if (context.mounted) MmToast.show(context, e.message, kind: MmBannerKind.error);
        }
    }
  }
}

Future<String?> _askTitle(BuildContext context, String current) {
  final controller = TextEditingController(text: current);
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Renommer'),
      content: TextField(
        key: const Key('creation-title'),
        controller: controller,
        autofocus: true,
        maxLength: 80,
        decoration: const InputDecoration(labelText: 'Titre'),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
        TextButton(
          onPressed: () {
            final t = controller.text.trim();
            if (t.isNotEmpty) Navigator.pop(context, t);
          },
          child: const Text('Renommer'),
        ),
      ],
    ),
  ).whenComplete(controller.dispose);
}

/// Onglet « Créer » (planche 12 n° 8 « Créer mon article ») : utiliser un modèle (lot 4.6),
/// créer librement (choix de l'article dans la Boutique), puis « Mes créations ».
class CreateTab extends ConsumerWidget {
  const CreateTab({super.key, required this.onCreateFree});

  /// Créer librement : ouvre la Boutique pour choisir l'article.
  final VoidCallback onCreateFree;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final creations = ref.watch(myCreationsProvider);
    return RefreshIndicator(
      color: MmColors.primary,
      onRefresh: () => ref.read(myCreationsProvider.notifier).reload(),
      child: ListView(
        padding: const EdgeInsets.all(MmSizes.pageGutter),
        children: [
          Text('Créer mon article', style: text.headlineMedium),
          const SizedBox(height: MmSpace.s4),
          _ModeTile(
            icon: Icons.auto_awesome_mosaic_outlined,
            title: 'Utiliser un modèle',
            subtitle: 'Choisissez un design parmi nos collections et personnalisez-le.',
            onTap: () => context.push(CollectionsPage.route),
          ),
          const SizedBox(height: MmSpace.s3),
          _ModeTile(
            icon: Icons.edit_outlined,
            title: 'Créer librement',
            subtitle: 'Laissez libre cours à votre créativité avec notre éditeur.',
            onTap: onCreateFree,
          ),
          const SizedBox(height: MmSpace.s6),
          Row(
            children: [
              Expanded(child: Text('Mes créations', style: text.titleMedium)),
              TextButton(onPressed: () => context.push(MyCreationsPage.route), child: const Text('Voir tout')),
            ],
          ),
          const SizedBox(height: MmSpace.s2),
          switch (creations) {
            AsyncData(:final value) when value.isEmpty => Text(
              'Vos créations apparaîtront ici.',
              style: text.bodyMedium?.copyWith(color: MmColors.inkMuted),
            ),
            AsyncData(:final value) => SizedBox(
              height: 112,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: value.take(10).length,
                separatorBuilder: (_, _) => const SizedBox(width: MmSpace.s3),
                itemBuilder: (_, i) {
                  final c = value[i];
                  return Semantics(
                    button: true,
                    label: c.title,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(MmRadius.lg),
                      onTap: () => c.withdrawn
                          ? MmToast.show(context, _withdrawnMessage)
                          : context.push(
                              c.state == SyncState.conflict
                                  ? MyCreationsPage.route
                                  : DesignEditorPage.routeForCreation(c.id),
                            ),
                      child: SizedBox(
                        width: 104,
                        child: Stack(
                          children: [
                            Positioned.fill(child: CreationThumbnail(creation: c)),
                            if (c.state != SyncState.synced && !c.withdrawn)
                              Positioned(
                                right: 6,
                                top: 6,
                                child: Icon(
                                  c.state == SyncState.conflict ? Icons.sync_problem : Icons.cloud_off_outlined,
                                  size: 16,
                                  color: c.state == SyncState.conflict ? MmColors.error : MmColors.warning,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            AsyncError() => const MmBanner(kind: MmBannerKind.error, message: 'Impossible de lire vos créations.'),
            _ => const Padding(
              padding: EdgeInsets.all(MmSpace.s4),
              child: Center(child: CircularProgressIndicator(color: MmColors.primary)),
            ),
          },
        ],
      ),
    );
  }
}

class _ModeTile extends StatelessWidget {
  const _ModeTile({required this.icon, required this.title, required this.subtitle, required this.onTap});
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Material(
      color: MmColors.tile,
      borderRadius: BorderRadius.circular(MmRadius.tile),
      child: InkWell(
        borderRadius: BorderRadius.circular(MmRadius.tile),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(MmSizes.tilePadding),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(color: MmColors.primary, borderRadius: BorderRadius.circular(MmRadius.lg)),
                child: Icon(icon, color: MmColors.onPrimary),
              ),
              const SizedBox(width: MmSpace.s3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: text.titleSmall),
                    const SizedBox(height: 2),
                    Text(subtitle, style: text.bodySmall?.copyWith(color: MmColors.inkMuted)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: MmColors.inkMuted),
            ],
          ),
        ),
      ),
    );
  }
}

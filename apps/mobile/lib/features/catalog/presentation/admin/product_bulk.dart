import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../design_system/components/mm_banner.dart';
import '../../../../design_system/components/mm_lists.dart';
import '../../../../design_system/components/mm_toast.dart';
import '../../../../design_system/tokens.g.dart';
import '../../data/catalog_repository.dart';
import 'catalog_admin_providers.dart';

/// Actions sur les articles choisis (lot 2), communes à la console et à « Mes articles ».
/// Renvoie vrai si l'action a été faite : la page vide alors sa sélection et recharge sa liste.
Future<bool> runProductBulk(
  BuildContext context,
  WidgetRef ref,
  List<String> ids,
  String action, {
  String? categoryId,
}) async {
  final repo = ref.read(catalogRepositoryProvider);
  try {
    if (action == 'delete') {
      final p = await repo.deletePreview(ids);
      if (!context.mounted || !await _confirmDelete(context, p)) return false;
    }
    final r = await repo.bulkProducts(ids, action, categoryId: categoryId);
    if (context.mounted) MmToast.show(context, _done(action, r), kind: MmBannerKind.success);
    return true;
  } on CatalogFailure catch (e) {
    if (context.mounted) MmToast.show(context, e.message, kind: MmBannerKind.error);
    return false;
  }
}

String _n(int n) => '$n article${n > 1 ? 's' : ''}';

String _done(String action, ({int done, int archived, List<String> skipped}) r) {
  final s = r.done > 1 ? 's' : '';
  final text = switch (action) {
    'delete' => [
      if (r.done > 0) '${_n(r.done)} supprimé$s',
      if (r.archived > 0) '${_n(r.archived)} archivé${r.archived > 1 ? 's' : ''}',
    ].join(', '),
    'publish' => '${_n(r.done)} mis en ligne',
    'draft' => '${_n(r.done)} en brouillon',
    'archive' => '${_n(r.done)} archivé$s',
    'restore' => '${_n(r.done)} restauré$s',
    'duplicate' => '${_n(r.done)} dupliqué$s, en brouillon',
    _ => '${_n(r.done)} changé$s',
  };
  if (r.skipped.isEmpty) return '$text.';
  return '$text. ${action == 'publish' ? 'Prix ou catégorie à compléter' : 'Laissé'} : ${r.skipped.join(', ')}.';
}

Future<bool> _confirmDelete(BuildContext context, ({int deleted, int archived, int kept}) p) async {
  final total = p.deleted + p.archived + p.kept;
  return await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text('Supprimer ${_n(total)} ?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (p.deleted > 0)
                Text(
                  '${p.deleted > 1 ? '${p.deleted} articles jamais vendus seront supprimés' : '1 article jamais vendu sera supprimé'}. '
                  'C\'est définitif.',
                ),
              if (p.archived > 0)
                Container(
                  margin: EdgeInsets.only(top: p.deleted > 0 ? 12 : 0),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF3C7),
                    borderRadius: BorderRadius.circular(MmRadius.md),
                  ),
                  child: Text(
                    p.archived > 1
                        ? '${p.archived} articles déjà vendus ou achetés seront archivés : leurs commandes en ont besoin.'
                        : '1 article déjà vendu ou acheté sera archivé : ses commandes en ont besoin.',
                  ),
                ),
              if (p.kept > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    p.kept > 1
                        ? '${p.kept} articles retirés par BurkiBuy restent dans la liste.'
                        : '1 article retiré par BurkiBuy reste dans la liste.',
                  ),
                ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')),
            if (p.deleted + p.archived > 0)
              FilledButton(
                key: const ValueKey('confirm-delete'),
                style: FilledButton.styleFrom(backgroundColor: mmDanger, foregroundColor: Colors.white),
                onPressed: () => Navigator.pop(c, true),
                child: Text(p.deleted > 0 ? 'Supprimer' : 'Archiver'),
              ),
          ],
        ),
      ) ??
      false;
}

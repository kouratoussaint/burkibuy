import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/supabase/providers.dart';
import '../../../../design_system/components/mm_banner.dart';
import '../../../../design_system/components/mm_toast.dart';
import '../../../../design_system/components/mm_v2.dart';
import '../../../../design_system/tokens.g.dart';
import '../../data/catalog_repository.dart';
import '../../domain/shop_models.dart';
import '../shop/product_v2_widgets.dart' show SizeGuideTable;
import '../shop/shop_providers.dart';

/// Guides des tailles côté équipe (catalog.manage, RLS).
class SizeGuidesRepository {
  SizeGuidesRepository(this._client);

  final SupabaseClient _client;

  Future<T> _guard<T>(Future<T> Function() op) async {
    try {
      return await op();
    } catch (e) {
      throw mapCatalogError(e);
    }
  }

  Future<void> save(SizeGuide g, {String? id}) => _guard(() async {
    if (id == null || id.isEmpty) {
      await _client.from('size_guides').insert(g.toRow());
    } else {
      await _client.from('size_guides').update(g.toRow()).eq('id', id);
    }
  });

  Future<void> delete(String id) => _guard(() async => _client.from('size_guides').delete().eq('id', id));
}

final sizeGuidesRepositoryProvider = Provider<SizeGuidesRepository>(
  (ref) => SizeGuidesRepository(ref.watch(supabaseClientProvider)),
);

/// Console · « Guides des tailles » (lot 10.4) : guide général et guides par catégorie, affichés sur la fiche.
class AdminSizeGuidesPage extends ConsumerWidget {
  const AdminSizeGuidesPage({super.key});

  static const route = '/admin/guides-tailles';

  Future<void> _edit(BuildContext context, WidgetRef ref, {SizeGuide? guide}) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: MmColors.tile,
      builder: (_) => _GuideSheet(guide: guide),
    );
    if (saved ?? false) {
      ref.invalidate(sizeGuidesProvider);
      if (context.mounted) MmToast.show(context, 'Guide enregistré.', kind: MmBannerKind.success);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    if (!perms.contains('catalog.manage')) {
      return Scaffold(
        appBar: AppBar(title: const Text('Guides des tailles')),
        body: const MmEmptyState(
          icon: Icons.lock_outline,
          title: 'Accès réservé',
          message: 'Cette page demande la permission « Catalogue ».',
        ),
      );
    }
    final guides = ref.watch(sizeGuidesProvider);
    final catalog = ref.watch(shopCatalogProvider).value;
    final list = [...?guides.value]..sort((a, b) => a.scope == 'default' ? -1 : (b.scope == 'default' ? 1 : 0));
    String scopeLabel(SizeGuide g) => switch (g.scope) {
      'default' => 'Guide général (tous les articles sans guide propre)',
      'category' => 'Catégorie : ${catalog?.categoryById(g.categoryId)?.name ?? '—'}',
      _ => 'Article : ${catalog?.productById(g.productId ?? '')?.name ?? '—'}',
    };
    return Scaffold(
      backgroundColor: MmColors.background,
      appBar: AppBar(title: const Text('Guides des tailles')),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: MmColors.primary,
        foregroundColor: MmColors.onPrimary,
        icon: const Icon(Icons.add),
        label: const Text('Guide de catégorie', style: TextStyle(fontWeight: FontWeight.w700)),
        onPressed: () => _edit(context, ref),
      ),
      body: guides.value == null
          ? const MmListSkeleton(rows: 2, thumbnail: false)
          : ListView(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
              children: [
                for (final g in list)
                  Card(
                    color: MmColors.tile,
                    elevation: 0,
                    margin: const EdgeInsets.only(bottom: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(scopeLabel(g), style: const TextStyle(fontWeight: FontWeight.w700)),
                              ),
                              IconButton(
                                tooltip: 'Modifier',
                                onPressed: () => _edit(context, ref, guide: g),
                                icon: const Icon(Icons.edit_outlined),
                              ),
                              if (g.scope != 'default')
                                IconButton(
                                  tooltip: 'Supprimer',
                                  onPressed: () async {
                                    try {
                                      await ref.read(sizeGuidesRepositoryProvider).delete(g.id);
                                      ref.invalidate(sizeGuidesProvider);
                                    } catch (e) {
                                      if (context.mounted) {
                                        MmToast.show(
                                          context,
                                          mmErrorMessage(e, 'Suppression impossible.'),
                                          kind: MmBannerKind.error,
                                        );
                                      }
                                    }
                                  },
                                  icon: const Icon(Icons.delete_outline),
                                ),
                            ],
                          ),
                          SizeGuideTable(guide: g),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _GuideSheet extends ConsumerStatefulWidget {
  const _GuideSheet({this.guide});

  final SizeGuide? guide;

  @override
  ConsumerState<_GuideSheet> createState() => _GuideSheetState();
}

class _GuideSheetState extends ConsumerState<_GuideSheet> {
  late final _title = TextEditingController(text: widget.guide?.title ?? 'Guide des tailles');
  late final _columns = TextEditingController(
    text: (widget.guide?.columns ?? const ['Taille', 'Tour de poitrine (cm)', 'Longueur (cm)']).join(', '),
  );
  late final _rows = TextEditingController(text: (widget.guide?.rows ?? const []).map((r) => r.join(' ; ')).join('\n'));
  late final _note = TextEditingController(text: widget.guide?.note);
  late String? _categoryId = widget.guide?.categoryId;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_title, _columns, _rows, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final columns = _columns.text.split(',').map((c) => c.trim()).where((c) => c.isNotEmpty).toList();
    final rows = [
      for (final line in _rows.text.split('\n'))
        if (line.trim().isNotEmpty) line.split(';').map((c) => c.trim()).toList(),
    ];
    final scope = widget.guide?.scope ?? 'category';
    if (_title.text.trim().isEmpty || columns.isEmpty || columns.length > 8 || rows.length > 20) {
      return setState(() => _error = 'Titre, 1 à 8 colonnes et 20 lignes au plus.');
    }
    if (scope == 'category' && _categoryId == null) return setState(() => _error = 'Choisissez la catégorie.');
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(sizeGuidesRepositoryProvider)
          .save(
            SizeGuide(
              id: widget.guide?.id ?? '',
              scope: scope,
              title: _title.text.trim(),
              columns: columns,
              rows: rows,
              categoryId: scope == 'category' ? _categoryId : null,
              productId: widget.guide?.productId,
              note: _note.text.trim().isEmpty ? null : _note.text.trim(),
            ),
            id: widget.guide?.id,
          );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      setState(() => _error = mmErrorMessage(e, 'Enregistrement impossible.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final categories = ref.watch(shopCatalogProvider).value?.categories ?? const <ShopCategory>[];
    final isCategory = (widget.guide?.scope ?? 'category') == 'category';
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Text('Guide des tailles', style: Theme.of(context).textTheme.titleLarge),
            if (isCategory)
              DropdownButtonFormField<String>(
                initialValue: categories.any((c) => c.id == _categoryId) ? _categoryId : null,
                decoration: const InputDecoration(labelText: 'Catégorie', border: OutlineInputBorder()),
                items: [for (final c in categories) DropdownMenuItem(value: c.id, child: Text(c.name))],
                onChanged: (v) => setState(() => _categoryId = v),
              ),
            TextField(
              controller: _title,
              decoration: const InputDecoration(labelText: 'Titre', border: OutlineInputBorder()),
            ),
            TextField(
              controller: _columns,
              decoration: const InputDecoration(
                labelText: 'Colonnes (séparées par des virgules)',
                border: OutlineInputBorder(),
              ),
            ),
            TextField(
              key: const ValueKey('guide-rows'),
              controller: _rows,
              minLines: 4,
              maxLines: 10,
              decoration: const InputDecoration(
                labelText: 'Une taille par ligne, valeurs séparées par « ; »',
                hintText: 'M ; 94 – 100 ; 71',
                border: OutlineInputBorder(),
              ),
            ),
            TextField(
              controller: _note,
              decoration: const InputDecoration(labelText: 'Note (facultatif)', border: OutlineInputBorder()),
            ),
            if (_error != null) MmBanner(kind: MmBannerKind.error, message: _error!),
            FilledButton(
              key: const ValueKey('guide-save'),
              style: FilledButton.styleFrom(
                backgroundColor: MmColors.primary,
                foregroundColor: MmColors.onPrimary,
                minimumSize: const Size.fromHeight(48),
                shape: const StadiumBorder(),
              ),
              onPressed: _busy ? null : _save,
              child: const Text('Enregistrer', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ),
    );
  }
}

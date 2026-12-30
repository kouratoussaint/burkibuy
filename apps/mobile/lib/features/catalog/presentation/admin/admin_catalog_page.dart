import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../design_system/components/mm_pinned_search.dart';
import '../../../../design_system/components/mm_v2.dart';
import '../../../../design_system/components/mm_banner.dart';
import '../../../../design_system/components/mm_button.dart';
import '../../../../design_system/components/mm_lists.dart';
import '../../../../design_system/components/mm_text_field.dart';
import '../../../admin/presentation/peek.dart';
import '../../../../design_system/components/mm_tile.dart';
import '../../../../design_system/components/mm_toast.dart';
import '../../../../design_system/tokens.g.dart';
import '../../data/catalog_repository.dart';
import '../../domain/catalog_helpers.dart';
import '../../../../core/supabase/providers.dart';
import 'admin_product_editor_page.dart';
import 'admin_stock_list.dart';
import 'category_template_page.dart';
import 'catalog_admin_providers.dart';
import 'product_bulk.dart';
import '../../../exports/export_document.dart';
import '../../../exports/export_widgets.dart';
import '../../../pricing/data/pricing_repository.dart' show fcfa;

/// Catalogue du module admin Android (lot 3.2). Motifs des maquettes ADM-06 et ADM-08 :
/// bouton « Article » / « Catégorie » flottant, filtres en pastilles, catégories en tuiles (console v3).
class AdminCatalogPage extends ConsumerStatefulWidget {
  const AdminCatalogPage({super.key, this.openStock = false});

  static const route = '/admin/catalogue';

  /// Ouvre directement la section Stocks (tuile « Stock » du menu Plus).
  static const stockRoute = '/admin/catalogue?section=stock';

  final bool openStock;

  @override
  ConsumerState<AdminCatalogPage> createState() => _AdminCatalogPageState();
}

enum _Section { products, categories, stock }

class _AdminCatalogPageState extends ConsumerState<AdminCatalogPage> {
  late _Section? _section = widget.openStock ? _Section.stock : null;
  bool _selecting = false;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    final canCatalog = perms.contains('catalog.manage');
    final canStock = perms.contains('stock.read');
    // Sans catalog.manage (ex. responsable production), seule la section Stocks est proposée.
    final sections = [
      if (canCatalog) ...[_Section.products, _Section.categories],
      if (canStock) _Section.stock,
    ];
    final section = sections.contains(_section) ? _section! : (sections.isEmpty ? null : sections.first);
    const labels = {_Section.products: 'Articles', _Section.categories: 'Catégories', _Section.stock: 'Stocks'};

    return Scaffold(
      appBar: AppBar(
        title: Text(section == _Section.products ? 'Articles' : 'Catalogue', style: text.titleLarge),
        actions: [
          if (section == _Section.products)
            ExportAction<ProductSummary>(
              load: () async => ExportSpec(
                title: 'Articles',
                filename: exportName('articles'),
                rows: await ref.read(
                  adminProductsProvider((search: '', status: null, sort: 'recent', platform: false)).future,
                ),
                columns: [
                  ExportColumn('Article', (p) => p.name, width: 30),
                  ExportColumn('Boutique', (p) => p.shopName, width: 18),
                  ExportColumn('Catégorie', (p) => p.categoryName ?? '', width: 16),
                  ExportColumn('Statut', (p) => p.status.label, width: 12),
                  ExportColumn('Couleurs et tailles', (p) => p.optionsLabel, width: 22),
                  ExportColumn('Prix (FCFA)', (p) => p.priceFcfa, money: true),
                  ExportColumn('Promotion (FCFA)', (p) => p.promoFcfa, money: true, width: 16),
                  ExportColumn('Stock', (p) => p.stock, width: 9),
                ],
              ),
            ),
          if (section == _Section.stock)
            ExportAction<StockRow>(
              load: () async => ExportSpec(
                title: 'Stock',
                filename: exportName('stock'),
                rows: await ref.read(stockOverviewProvider((search: '', alertOnly: false)).future),
                columns: [
                  ExportColumn('Article', (r) => r.productName, width: 26),
                  ExportColumn('Couleurs et tailles', (r) => r.optionsLabel, width: 22),
                  ExportColumn('En stock', (r) => r.onHand, width: 10),
                  ExportColumn('Réservé', (r) => r.reserved, width: 10),
                  ExportColumn('Disponible', (r) => r.available, width: 11),
                  ExportColumn('Seuil', (r) => r.threshold, width: 8),
                  ExportColumn('État', (r) => r.alert.label, width: 20),
                ],
              ),
            ),
        ],
      ),
      floatingActionButton: (section == _Section.products && !_selecting) || section == _Section.categories
          ? FloatingActionButton.extended(
              tooltip: section == _Section.categories ? 'Ajouter une catégorie' : 'Ajouter un produit',
              backgroundColor: MmColors.primary,
              foregroundColor: MmColors.onPrimary,
              icon: const Icon(Icons.add),
              label: Text(section == _Section.categories ? 'Catégorie' : 'Article'),
              onPressed: () => section == _Section.categories
                  ? showCategorySheet(context, ref, null)
                  : context.push(AdminProductEditorPage.routeFor(null)),
            )
          : null,
      body: section == null
          ? const Padding(
              padding: EdgeInsets.all(MmSizes.pageGutter),
              child: MmBanner(kind: MmBannerKind.info, message: 'Ce compte n\'a pas accès au catalogue.'),
            )
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(MmSizes.pageGutter, MmSpace.s2, MmSizes.pageGutter, 0),
                  // Wrap : jamais de débordement sur un écran étroit (Itel 360 dp).
                  child: Wrap(
                    spacing: MmSpace.s2,
                    runSpacing: MmSpace.s2,
                    children: [
                      for (final s in sections)
                        _Segment(
                          label: labels[s]!,
                          selected: s == section,
                          onTap: () => setState(() {
                            _section = s;
                            _selecting = false;
                          }),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: switch (section) {
                    _Section.products => _ProductsList(
                      onSelecting: (on) {
                        if (on != _selecting) setState(() => _selecting = on);
                      },
                    ),
                    _Section.categories => const _CategoriesList(),
                    _Section.stock => AdminStockList(canManage: perms.contains('stock.manage')),
                  },
                ),
              ],
            ),
    );
  }
}

class _Segment extends StatelessWidget {
  const _Segment({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(label: Text(label), selected: selected, onSelected: (_) => onTap());
  }
}

// -----------------------------------------------------------------------------
class _ProductsList extends ConsumerStatefulWidget {
  const _ProductsList({required this.onSelecting});

  /// Le bouton « Article » laisse la place à la barre d'actions.
  final ValueChanged<bool> onSelecting;

  @override
  ConsumerState<_ProductsList> createState() => _ProductsListState();
}

class _ProductsListState extends ConsumerState<_ProductsList> {
  final _search = TextEditingController();
  Timer? _debounce;
  String _query = '';
  PublicationStatus? _status;
  // Lot C6 : sélection (appui long) pour les actions groupées.
  final _selected = <String>{};
  MmOrganized _organized = const {};
  bool _bulkBusy = false;

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  ProductFilter get _filter =>
      (search: _query, status: _status, sort: _organized.one('sort', 'recent'), platform: false);

  void _toggle(String id) => setState(() => _selected.contains(id) ? _selected.remove(id) : _selected.add(id));

  Future<void> _bulk(String action, List<ProductSummary> list) async {
    String? category;
    if (action == 'category') {
      final cats = await ref.read(adminCategoriesProvider.future);
      if (!mounted) return;
      category = await showDialog<String>(
        context: context,
        builder: (c) => SimpleDialog(
          title: const Text('Nouvelle catégorie'),
          children: [
            for (final (:item, :depth) in treeOrder(cats, id: (c) => c.id, parent: (c) => c.parentId))
              SimpleDialogOption(
                onPressed: () => Navigator.pop(c, item.id),
                child: Padding(
                  padding: EdgeInsets.only(left: depth * 16),
                  child: Text(item.name),
                ),
              ),
          ],
        ),
      );
      if (category == null || !mounted) return;
    }
    setState(() => _bulkBusy = true);
    final done = await runProductBulk(context, ref, [for (final p in list) p.id], action, categoryId: category);
    if (!mounted) return;
    setState(() {
      _bulkBusy = false;
      if (done) _selected.clear();
    });
    if (done) ref.invalidate(adminProductsProvider);
  }

  static ExportSpec<ProductSummary> _spec(List<ProductSummary> rows) => ExportSpec(
    title: 'Articles',
    filename: exportName('articles'),
    rows: rows,
    columns: [
      ExportColumn('Article', (p) => p.name, width: 30),
      ExportColumn('Boutique', (p) => p.shopName, width: 18),
      ExportColumn('Catégorie', (p) => p.categoryName ?? '', width: 16),
      ExportColumn('Statut', (p) => p.status.label, width: 12),
      ExportColumn('Prix (FCFA)', (p) => p.priceFcfa, money: true),
      ExportColumn('Stock', (p) => p.stock, width: 9),
    ],
  );

  /// Un article géré par son vendeur se choisit pour l'exporter, pas pour le changer.
  List<MmBarAction> _actions(List<ProductSummary> picked) {
    final mine = [
      for (final p in picked)
        if (p.canEdit) p,
    ];
    bool has(PublicationStatus s) => mine.any((p) => p.status == s);
    return [
      if (has(PublicationStatus.draft))
        MmBarAction(
          'publish',
          Icons.toggle_on_outlined,
          'En ligne',
          () => _bulk('publish', mine),
          color: MmColors.primary,
        )
      else if (has(PublicationStatus.published))
        MmBarAction('draft', Icons.toggle_off_outlined, 'Brouillon', () => _bulk('draft', mine))
      else if (has(PublicationStatus.archived))
        MmBarAction(
          'restore',
          Icons.unarchive_outlined,
          'Restaurer',
          () => _bulk('restore', mine),
          color: MmColors.primary,
        ),
      if (mine.isNotEmpty) MmBarAction('duplicate', Icons.copy, 'Dupliquer', () => _bulk('duplicate', mine)),
      if (has(PublicationStatus.published) || has(PublicationStatus.draft))
        MmBarAction('archive', Icons.archive_outlined, 'Archiver', () => _bulk('archive', mine), color: mmAmber),
      if (mine.isNotEmpty)
        MmBarAction('delete', Icons.delete_outline, 'Supprimer', () => _bulk('delete', mine), color: mmDanger),
      if (mine.isNotEmpty)
        MmBarAction('category', Icons.sell_outlined, 'Changer de catégorie', () => _bulk('category', mine)),
      if (has(PublicationStatus.draft) && has(PublicationStatus.published))
        MmBarAction('draft', Icons.toggle_off_outlined, 'Brouillon', () => _bulk('draft', mine)),
      MmBarAction(
        'export',
        Icons.file_download_outlined,
        'Exporter',
        () => showExportSheet(context, () async => _spec(picked)),
      ),
      MmBarAction('copy', Icons.content_copy, 'Copier', () => copyRows(context, _spec(picked))),
    ];
  }

  Future<void> _organize(List<ProductSummary> all) async {
    final shops = {for (final p in all) p.shopId: p.shopName};
    final v = await showMmOrganize(
      context,
      sections: [
        const MmOrganizeSection('group', 'Regrouper par', [
          ('none', 'Aucun'),
          ('category', 'Catégorie'),
          ('shop', 'Boutique'),
        ]),
        const MmOrganizeSection('sort', 'Trier', [
          ('recent', 'Modifiés récemment'),
          ('name', 'Nom'),
          ('price_desc', 'Plus chers'),
          ('price_asc', 'Moins chers'),
          ('stock', 'Stock le plus bas'),
        ]),
        MmOrganizeSection('shop', 'Boutique', [for (final e in shops.entries) (e.key, e.value)], multiple: true),
      ],
      value: {
        'group': {'none'},
        'sort': {'recent'},
        ..._organized,
      },
      result: (v) {
        final n = all.where((p) => v.keeps('shop', p.shopId)).length;
        return 'Voir $n article${n > 1 ? 's' : ''}';
      },
    );
    if (v != null && mounted) setState(() => _organized = v);
  }

  @override
  Widget build(BuildContext context) {
    final products = ref.watch(adminProductsProvider(_filter));
    final all = products.value ?? const <ProductSummary>[];
    final rows = [
      for (final p in all)
        if (_organized.keeps('shop', p.shopId)) p,
    ];
    final picked = [
      for (final p in rows)
        if (_selected.contains(p.id)) p,
    ];
    final group = _organized.one('group', 'none');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onSelecting(picked.isNotEmpty);
    });

    return Column(
      children: [
        if (picked.isNotEmpty)
          Material(
            key: const ValueKey('bulk-bar'),
            color: MmColors.primary,
            child: Row(
              children: [
                IconButton(
                  key: const ValueKey('selection-close'),
                  tooltip: 'Fermer la sélection',
                  color: MmColors.onPrimary,
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(_selected.clear),
                ),
                Expanded(
                  child: Text(
                    '${picked.length} article${picked.length > 1 ? 's' : ''}',
                    style: const TextStyle(
                      fontFamily: MmFonts.heading,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: MmColors.onPrimary,
                    ),
                  ),
                ),
                IconButton(
                  key: const ValueKey('selection-all'),
                  tooltip: 'Tout sélectionner',
                  color: MmColors.highlight,
                  icon: const Icon(Icons.checklist),
                  onPressed: () => setState(
                    () => picked.length == rows.length ? _selected.clear() : _selected.addAll(rows.map((p) => p.id)),
                  ),
                ),
              ],
            ),
          ),
        Expanded(
          child: MmPinnedSearch(
            search: MmSearchRow(
              field: TextField(
                key: const ValueKey('admin-products-search'),
                controller: _search,
                textInputAction: TextInputAction.search,
                decoration: const InputDecoration(hintText: 'Chercher un article', prefixIcon: Icon(Icons.search)),
                onChanged: (v) {
                  _debounce?.cancel();
                  _debounce = Timer(const Duration(milliseconds: 400), () => setState(() => _query = v.trim()));
                },
              ),
              organize: MmOrganizeButton(
                filters: (_organized['shop']?.isNotEmpty ?? false) ? 1 : 0,
                onPressed: () => _organize(all),
              ),
            ),
            child: RefreshIndicator(
              color: MmColors.primary,
              onRefresh: () => ref.refresh(adminProductsProvider(_filter).future),
              child: ListView(
                padding: const EdgeInsets.all(MmSizes.pageGutter),
                children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final s in <PublicationStatus?>[null, ...PublicationStatus.values]) ...[
                          _Segment(
                            label: s == null ? 'Tous' : '${s.label}s',
                            selected: _status == s,
                            onTap: () => setState(() => _status = s),
                          ),
                          const SizedBox(width: MmSpace.s2),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: MmSpace.s3),
                  ...switch (products) {
                    AsyncValue(hasValue: true) when rows.isEmpty => [
                      const MmTile(
                        title: 'Aucun article',
                        icon: Icons.inventory_2_outlined,
                        children: [Text('Appuyez sur « Article » pour ajouter votre premier article.')],
                      ),
                    ],
                    AsyncValue(hasValue: true) when group != 'none' => [
                      MmGroupedList<ProductSummary>(
                        groups: mmGroupRows(
                          rows,
                          (p) => group == 'shop'
                              ? (id: p.shopId, label: p.shopName)
                              : (id: p.categoryId ?? '', label: p.categoryName ?? 'Sans catégorie'),
                        ),
                        detail: (g) => '${g.rows.length} article${g.rows.length > 1 ? 's' : ''}',
                        expandAll: picked.isNotEmpty || _query.isNotEmpty,
                        row: _tile,
                      ),
                    ],
                    AsyncValue(hasValue: true) => [
                      for (final p in rows) ...[_tile(p), const SizedBox(height: MmSpace.s3)],
                    ],
                    AsyncError(:final error) => [
                      MmBanner(
                        kind: MmBannerKind.error,
                        message: error is CatalogFailure ? error.message : 'Chargement impossible.',
                      ),
                    ],
                    _ => [
                      const Padding(
                        padding: EdgeInsets.all(MmSpace.s6),
                        child: Center(child: CircularProgressIndicator(color: MmColors.primary)),
                      ),
                    ],
                  },
                ],
              ),
            ),
          ),
        ),
        if (picked.isNotEmpty) MmSelectionBar(actions: _actions(picked), busy: _bulkBusy),
      ],
    );
  }

  Widget _tile(ProductSummary p) => _ProductTile(
    product: p,
    imageUrl: p.thumbPath == null ? null : ref.read(catalogRepositoryProvider).publicUrl(p.thumbPath!),
    selected: _selected.contains(p.id),
    selecting: _selected.isNotEmpty,
    onLongPress: () => _toggle(p.id),
    onTap: _selected.isNotEmpty
        ? () => _toggle(p.id)
        : !p.canEdit
        ? () => showPeek(context, PeekType.product, p.id, side: PeekSide.team)
        : () async {
            await context.push(AdminProductEditorPage.routeFor(p.id));
            ref.invalidate(adminProductsProvider);
          },
  );
}

class _ProductTile extends StatelessWidget {
  const _ProductTile({
    required this.product,
    required this.imageUrl,
    required this.onTap,
    this.onLongPress,
    this.selected = false,
    this.selecting = false,
  });

  final ProductSummary product;
  final String? imageUrl;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool selected;
  final bool selecting;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(MmRadius.tile),
        boxShadow: MmShadows.light,
        border: selected ? Border.all(color: MmColors.primary, width: 2) : null,
      ),
      child: Material(
        color: selected ? MmColors.iconTint : MmColors.tile,
        borderRadius: BorderRadius.circular(MmRadius.tile),
        child: InkWell(
          borderRadius: BorderRadius.circular(MmRadius.tile),
          onTap: onTap,
          onLongPress: onLongPress,
          child: Padding(
            padding: const EdgeInsets.all(MmSpace.s3),
            child: Row(
              children: [
                if (selecting) ...[MmPick(on: selected), const SizedBox(width: 10)],
                ProductThumb(url: imageUrl, size: 56),
                const SizedBox(width: MmSpace.s3),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        product.name,
                        style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [product.shopName, product.categoryName ?? 'Sans catégorie'].join(', '),
                        style: text.bodySmall?.copyWith(color: MmColors.inkMuted),
                      ),
                      const SizedBox(height: 4),
                      if (product.priceFcfa != null)
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: fcfa(product.promoFcfa ?? product.priceFcfa!),
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: product.promoFcfa != null ? MmColors.discount : MmColors.ink,
                                ),
                              ),
                              if (product.promoFcfa != null)
                                TextSpan(
                                  text: '  ${fcfa(product.priceFcfa!)}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: MmColors.inkMuted,
                                    decoration: TextDecoration.lineThrough,
                                  ),
                                ),
                            ],
                          ),
                        )
                      else
                        Text('Prix à renseigner', style: text.bodySmall?.copyWith(color: MmColors.warning)),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          StatusBadge(status: product.status),
                          if (product.stock case final st?)
                            MmStatusPill(
                              label: st <= 0 ? 'Rupture' : (st <= 3 ? 'Stock bas · $st' : 'Stock $st'),
                              kind: st <= 0 ? MmPillKind.bad : (st <= 3 ? MmPillKind.warn : MmPillKind.ok),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (!selecting) const Icon(Icons.chevron_right, color: MmColors.inkMuted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Vignette produit (photo publique ou emplacement neutre).
class ProductThumb extends StatelessWidget {
  const ProductThumb({super.key, required this.url, this.size = 56});

  final String? url;
  final double size;

  @override
  Widget build(BuildContext context) {
    final placeholder = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: MmColors.background, borderRadius: BorderRadius.circular(MmRadius.md)),
      child: const Icon(Icons.image_outlined, color: MmColors.inkMuted),
    );
    if (url == null) return placeholder;
    return ClipRRect(
      borderRadius: BorderRadius.circular(MmRadius.md),
      child: Image.network(
        url!,
        width: size,
        height: size,
        fit: BoxFit.cover,
        cacheWidth: (size * 3).round(),
        errorBuilder: (_, _, _) => placeholder,
      ),
    );
  }
}

/// Pastille de statut (même code couleur que l'admin Web).
class StatusBadge extends StatelessWidget {
  const StatusBadge({super.key, required this.status});

  final PublicationStatus status;

  @override
  Widget build(BuildContext context) => MmStatusPill(
    label: status.label,
    kind: switch (status) {
      PublicationStatus.published => MmPillKind.ok,
      PublicationStatus.draft => MmPillKind.warn,
      PublicationStatus.archived => MmPillKind.mute,
    },
  );
}

// -----------------------------------------------------------------------------
class _CategoriesList extends ConsumerWidget {
  const _CategoriesList();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final categories = ref.watch(adminCategoriesProvider);
    final products =
        ref.watch(adminProductsProvider((search: '', status: null, sort: 'recent', platform: false))).value ??
        const <ProductSummary>[];
    return RefreshIndicator(
      color: MmColors.primary,
      onRefresh: () => ref.refresh(adminCategoriesProvider.future),
      child: ListView(
        padding: const EdgeInsets.all(MmSizes.pageGutter),
        children: [
          Text(
            'Une catégorie en brouillon masque aux clients tous ses produits.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: MmSpace.s3),
          ...switch (categories) {
            AsyncData(:final value) when value.isEmpty => [
              const MmTile(
                title: 'Aucune catégorie',
                icon: Icons.category_outlined,
                children: [Text('Appuyez sur « Catégorie » pour créer une catégorie (ex. Mode, Maison).')],
              ),
            ],
            AsyncData(:final value) => [
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 1.05,
                children: [
                  for (final c in value.where((c) => !value.any((x) => x.id == c.parentId)))
                    _CategoryCard(
                      category: c,
                      types: value.where((x) => x.parentId == c.id).length,
                      products: [
                        for (final p in products)
                          if (_under(value, p.categoryId, c.id)) p,
                      ],
                      onTap: () => showCategorySheet(context, ref, c),
                    ),
                  Material(
                    color: MmColors.iconTint,
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => showCategorySheet(context, ref, null),
                      child: const Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.add_circle_outline, size: 32, color: MmColors.primary),
                          SizedBox(height: 6),
                          Text('Catégorie', style: TextStyle(fontWeight: FontWeight.w700)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 80),
            ],
            AsyncError(:final error) => [
              MmBanner(
                kind: MmBannerKind.error,
                message: error is CatalogFailure ? error.message : 'Chargement impossible.',
              ),
            ],
            _ => [const MmListSkeleton()],
          },
        ],
      ),
    );
  }
}

/// [id] est la catégorie [root] ou un de ses types.
bool _under(List<CatalogCategory> all, String? id, String root) {
  var current = id;
  for (var i = 0; i < 6 && current != null; i++) {
    if (current == root) return true;
    current = all.where((c) => c.id == current).firstOrNull?.parentId;
  }
  return false;
}

/// Tuile de catégorie : photo du premier article, nombre d'articles, statut.
class _CategoryCard extends ConsumerWidget {
  const _CategoryCard({required this.category, required this.products, required this.types, required this.onTap});

  final CatalogCategory category;
  final int types;
  final List<ProductSummary> products;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final thumb = products.map((p) => p.thumbPath).nonNulls.firstOrNull;
    final repo = ref.read(catalogRepositoryProvider);
    return Material(
      color: MmColors.tile,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey('category-${category.id}'),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (thumb != null)
                    Image.network(
                      repo.publicUrl(thumb),
                      fit: BoxFit.cover,
                      cacheWidth: 360,
                      errorBuilder: (_, _, _) => const ColoredBox(color: MmColors.iconTint),
                    )
                  else
                    const ColoredBox(
                      color: MmColors.iconTint,
                      child: Icon(Icons.category_outlined, size: 36, color: MmColors.primary),
                    ),
                  Positioned(top: 6, right: 6, child: StatusBadge(status: category.status)),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    category.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  Text(
                    [
                      '${products.length} article${products.length > 1 ? 's' : ''}',
                      if (types > 0) '$types type${types > 1 ? 's' : ''}',
                    ].join(' · '),
                    style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Création ou modification d'une catégorie (feuille du bas).
/// [parent] : catégorie dans laquelle ajouter un type de produits.
Future<void> showCategorySheet(
  BuildContext context,
  WidgetRef ref,
  CatalogCategory? category, {
  CatalogCategory? parent,
}) async {
  final saved = await showModalBottomSheet<Object>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: MmColors.tile,
    builder: (_) => _CategorySheet(category: category, parent: parent),
  );
  if (!context.mounted) return;
  // Depuis une catégorie : ouvrir un de ses types, ou en ajouter un.
  if (saved is CatalogCategory) return showCategorySheet(context, ref, saved);
  if (saved == _addType) return showCategorySheet(context, ref, null, parent: category);
  if (saved == _template && category != null) {
    final parent = (ref.read(adminCategoriesProvider).value ?? const <CatalogCategory>[])
        .where((c) => c.id == category.parentId)
        .firstOrNull;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CategoryTemplatePage(category: category, parentName: parent?.name),
      ),
    );
    return;
  }
  if (saved == true) {
    ref.invalidate(adminCategoriesProvider);
    if (context.mounted) MmToast.show(context, 'Catégorie enregistrée', kind: MmBannerKind.success);
  }
}

const _addType = 'type';
const _template = 'template';

class _CategorySheet extends ConsumerStatefulWidget {
  const _CategorySheet({required this.category, this.parent});

  final CatalogCategory? category;
  final CatalogCategory? parent;

  @override
  ConsumerState<_CategorySheet> createState() => _CategorySheetState();
}

class _CategorySheetState extends ConsumerState<_CategorySheet> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.category?.name);
  late final _slug = TextEditingController(text: widget.category?.slug);
  late final _position = TextEditingController(text: '${widget.category?.position ?? 0}');
  late bool _slugTouched = widget.category != null;
  late PublicationStatus _status =
      widget.category?.status ?? (widget.parent == null ? PublicationStatus.draft : PublicationStatus.published);
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _slug.dispose();
    _position.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(catalogRepositoryProvider)
          .saveCategory(
            id: widget.category?.id,
            name: _name.text,
            slug: _slug.text,
            status: _status,
            parentId: widget.category?.parentId ?? widget.parent?.id,
            description: widget.category?.description,
            position: int.tryParse(_position.text) ?? 0,
          );
      if (mounted) Navigator.pop(context, true);
    } on CatalogFailure catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final types = [
      for (final c in ref.watch(adminCategoriesProvider).value ?? const <CatalogCategory>[])
        if (c.parentId != null && c.parentId == widget.category?.id) c,
    ];
    return Padding(
      padding: EdgeInsets.fromLTRB(
        MmSizes.pageGutter,
        0,
        MmSizes.pageGutter,
        MediaQuery.viewInsetsOf(context).bottom + MmSpace.s4,
      ),
      child: Form(
        key: _form,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.category != null
                    ? 'Modifier la catégorie'
                    : widget.parent != null
                    ? 'Nouveau type : ${widget.parent!.name}'
                    : 'Nouvelle catégorie',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: MmSpace.s4),
              if (_error != null) ...[
                MmBanner(kind: MmBannerKind.error, message: _error!),
                const SizedBox(height: MmSpace.s3),
              ],
              MmTextField(
                label: 'Nom',
                hint: 'Ex. Beauté et santé',
                controller: _name,
                showLabelAbove: true,
                onChanged: (v) {
                  if (!_slugTouched) _slug.text = slugify(v);
                },
                validator: (v) => (v == null || v.trim().isEmpty) ? 'Indiquez un nom.' : null,
              ),
              const SizedBox(height: MmSpace.s3),
              MmTextField(
                label: 'Adresse web',
                controller: _slug,
                showLabelAbove: true,
                onChanged: (_) => _slugTouched = true,
                validator: (v) => RegExp(r'^[a-z0-9]+(-[a-z0-9]+)*$').hasMatch(v ?? '')
                    ? null
                    : 'Lettres minuscules, chiffres et tirets uniquement.',
              ),
              const SizedBox(height: MmSpace.s3),
              MmTextField(
                label: 'Ordre d\'affichage',
                controller: _position,
                showLabelAbove: true,
                keyboardType: TextInputType.number,
              ),
              const SizedBox(height: MmSpace.s3),
              Wrap(
                spacing: MmSpace.s2,
                children: [
                  for (final s in PublicationStatus.values)
                    _Segment(label: s.label, selected: _status == s, onTap: () => setState(() => _status = s)),
                ],
              ),
              const SizedBox(height: MmSpace.s4),
              MmButton(label: 'Enregistrer', loading: _saving, onPressed: _saving ? null : _save),
              if (widget.category != null) ...[
                const SizedBox(height: MmSpace.s2),
                OutlinedButton.icon(
                  key: const ValueKey('category-template'),
                  onPressed: () => Navigator.pop(context, _template),
                  icon: const Icon(Icons.tune, size: 18),
                  label: const Text('Choix et caractéristiques proposés'),
                ),
              ],
              if (widget.category case final c? when c.parentId == null) ...[
                const SizedBox(height: MmSpace.s5),
                Text('Types de produits', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: MmSpace.s2),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final t in types)
                      ActionChip(
                        label: Text(
                          t.status == PublicationStatus.published
                              ? t.name
                              : '${t.name} (${t.status.label.toLowerCase()})',
                        ),
                        onPressed: () => Navigator.pop(context, t),
                      ),
                    ActionChip(
                      key: const ValueKey('add-type'),
                      avatar: const Icon(Icons.add, size: 18),
                      label: const Text('Ajouter un type'),
                      onPressed: () => Navigator.pop(context, _addType),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

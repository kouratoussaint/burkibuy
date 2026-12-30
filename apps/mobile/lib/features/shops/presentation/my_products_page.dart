import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/components/mm_lists.dart';
import '../../../design_system/components/mm_pinned_search.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../../design_system/tokens.g.dart';
import '../../catalog/data/catalog_repository.dart' show CatalogFailure;
import '../../catalog/presentation/admin/admin_product_editor_page.dart';
import '../../catalog/presentation/admin/product_bulk.dart';
import '../../exports/export_document.dart';
import '../../exports/export_widgets.dart';
import '../../catalog/presentation/shop/shop_providers.dart' show shopCatalogProvider;
import '../../catalog/presentation/shop/shop_widgets.dart' show CatalogImage;
import '../shops.dart';
import 'shop_widgets.dart';

/// « Mes articles » (maquette V1-M-MesArticles) : état, stock, publication, motif d'un retrait.
class MyProductsPage extends ConsumerStatefulWidget {
  const MyProductsPage({super.key, this.filter = 'all'});

  static const route = '/ma-boutique/articles';
  static String routeFor(String filter) => '$route?filtre=$filter';

  final String filter;

  @override
  ConsumerState<MyProductsPage> createState() => _MyProductsPageState();
}

class _MyProductsPageState extends ConsumerState<MyProductsPage> {
  static const _filters = [
    ('all', 'Tous'),
    ('published', 'En ligne'),
    ('draft', 'Brouillons'),
    ('withdrawn', 'Retirés'),
    ('low_stock', 'Stock bas'),
    ('archived', 'Archivés'),
  ];
  late String _filter = _filters.any((f) => f.$1 == widget.filter) ? widget.filter : 'all';
  final _search = TextEditingController();
  Timer? _debounce;
  String _query = '';
  String? _publishing;
  String _sort = 'recent';

  /// Lot 2 : appui long sur un article, ou « Sélectionner ».
  bool _selecting = false;
  final _selected = <String>{};
  bool _busy = false;

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _publish(SellerProduct p) async {
    setState(() => _publishing = p.id);
    try {
      await ref.read(shopsRepositoryProvider).publish(p.id);
      ref.invalidate(myShopProductsProvider);
      ref.read(shopCatalogProvider.notifier).refresh().ignore();
      if (mounted) MmToast.show(context, '« ${p.name} » est en vente.', kind: MmBannerKind.success);
    } on CatalogFailure catch (e) {
      if (mounted) MmToast.show(context, e.message, kind: MmBannerKind.error);
    } finally {
      if (mounted) setState(() => _publishing = null);
    }
  }

  void _toggle(String id) => setState(() {
    _selecting = true;
    _selected.contains(id) ? _selected.remove(id) : _selected.add(id);
  });

  void _close() => setState(() {
    _selecting = false;
    _selected.clear();
  });

  Future<void> _bulk(String action, List<SellerProduct> list) async {
    setState(() => _busy = true);
    final done = await runProductBulk(context, ref, [for (final p in list) p.id], action);
    if (!mounted) return;
    setState(() => _busy = false);
    if (!done) return;
    _close();
    ref.invalidate(myShopProductsProvider);
    ref.read(shopCatalogProvider.notifier).refresh().ignore();
  }

  static ExportSpec<SellerProduct> _spec(List<SellerProduct> rows) => ExportSpec(
    title: 'Mes articles',
    filename: exportName('mes-articles'),
    rows: rows,
    columns: [
      ExportColumn('Article', (p) => p.name, width: 30),
      ExportColumn('Catégorie', (p) => p.category ?? '', width: 18),
      ExportColumn('Prix (FCFA)', (p) => p.promoFcfa ?? p.priceFcfa, money: true),
      ExportColumn('Stock', (p) => p.available, width: 9),
      ExportColumn('Vendus', (p) => p.sold, width: 9),
      ExportColumn(
        'État',
        (p) => switch (p.state) {
          'published' => 'En ligne',
          'withdrawn' => 'Retiré par BurkiBuy',
          'archived' => 'Archivé',
          _ => 'Brouillon',
        },
        width: 16,
      ),
    ],
  );

  List<MmBarAction> _actions(List<SellerProduct> picked) {
    // Un article retiré par BurkiBuy ne se remet pas en vente et ne s'efface pas.
    final mine = [
      for (final p in picked)
        if (p.state != 'withdrawn') p,
    ];
    bool has(String state) => mine.any((p) => p.state == state);
    return [
      if (has('draft') || has('archived'))
        MmBarAction(
          'publish',
          Icons.toggle_on_outlined,
          'En ligne',
          () => _bulk('publish', mine),
          color: MmColors.primary,
        )
      else if (has('published'))
        MmBarAction('draft', Icons.toggle_off_outlined, 'Hors vente', () => _bulk('draft', mine)),
      if (mine.isNotEmpty) MmBarAction('duplicate', Icons.copy, 'Dupliquer', () => _bulk('duplicate', mine)),
      if (has('published') || has('draft'))
        MmBarAction('archive', Icons.archive_outlined, 'Archiver', () => _bulk('archive', mine), color: mmAmber),
      if (mine.isNotEmpty)
        MmBarAction('delete', Icons.delete_outline, 'Supprimer', () => _bulk('delete', mine), color: mmDanger),
      if ((has('draft') || has('archived')) && has('published'))
        MmBarAction('draft', Icons.toggle_off_outlined, 'Hors vente', () => _bulk('draft', mine)),
      MmBarAction(
        'export',
        Icons.file_download_outlined,
        'Exporter',
        () => showExportSheet(context, () async => _spec(picked)),
      ),
      MmBarAction('copy', Icons.content_copy, 'Copier', () => copyRows(context, _spec(picked))),
    ];
  }

  Future<void> _organize() async {
    final v = await showMmOrganize(
      context,
      sections: const [
        MmOrganizeSection('sort', 'Trier', [
          ('recent', 'Plus récents'),
          ('sold', 'Plus vendus'),
          ('stock', 'Stock le plus bas'),
          ('price_asc', 'Moins chers'),
        ]),
      ],
      value: {
        'sort': {_sort},
      },
      result: (_) => 'Voir la liste',
    );
    if (v != null && mounted) setState(() => _sort = v.one('sort', 'recent'));
  }

  void _open(String? id) => context.push(AdminProductEditorPage.sellerRouteFor(id));

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(myShopProductsProvider((filter: _filter, search: _query, sort: _sort)));
    final counts = list.value;
    final shop = ref.watch(myShopProvider).value;
    final canAdd = shop != null && !shop.suspended;
    final items = list.value?.items ?? const <SellerProduct>[];
    final picked = [
      for (final p in items)
        if (_selected.contains(p.id)) p,
    ];
    return PopScope(
      // Retour quitte d'abord la sélection.
      canPop: !_selecting,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _close();
      },
      child: Scaffold(
        appBar: _selecting
            ? mmSelectionAppBar(
                title: '${picked.length} article${picked.length > 1 ? 's' : ''}',
                onClose: _close,
                onAll: () => setState(
                  () => picked.length == items.length ? _selected.clear() : _selected.addAll(items.map((p) => p.id)),
                ),
              )
            : AppBar(
                title: const Text('Mes articles'),
                actions: [
                  if (items.isNotEmpty) ...[
                    IconButton(
                      key: const ValueKey('select'),
                      tooltip: 'Sélectionner',
                      icon: const Icon(Icons.checklist),
                      onPressed: () => setState(() => _selecting = true),
                    ),
                    IconButton(
                      key: const ValueKey('organize'),
                      tooltip: 'Trier',
                      icon: const Icon(Icons.swap_vert),
                      onPressed: _organize,
                    ),
                  ],
                ],
              ),
        body: MmPinnedSearch(
          search: (counts?.count('all') ?? 0) > 8 || _query.isNotEmpty
              ? TextField(
                  key: const ValueKey('my-products-search'),
                  controller: _search,
                  decoration: const InputDecoration(hintText: 'Rechercher un article', prefixIcon: Icon(Icons.search)),
                  onChanged: (v) {
                    _debounce?.cancel();
                    _debounce = Timer(const Duration(milliseconds: 400), () => setState(() => _query = v.trim()));
                  },
                )
              : null,
          child: RefreshIndicator(
            color: MmColors.primary,
            onRefresh: () async {
              ref.invalidate(myShopProductsProvider);
            },
            child: ListView(
              padding: const EdgeInsets.all(MmSizes.pageGutter),
              children: [
                Wrap(
                  spacing: MmSpace.s2,
                  runSpacing: MmSpace.s2,
                  children: [
                    for (final (id, label) in _filters)
                      if (id == 'all' || id == _filter || (counts?.count(id) ?? 0) > 0)
                        ChoiceChip(
                          key: ValueKey('filter-$id'),
                          label: Text(counts == null ? label : '$label ${counts.count(id)}'),
                          selected: _filter == id,
                          onSelected: (_) => setState(() => _filter = id),
                        ),
                  ],
                ),
                const SizedBox(height: MmSpace.s3),
                ...switch (list) {
                  AsyncValue(value: final v?) when v.items.isEmpty => [
                    MmEmptyState(
                      icon: Icons.shopping_bag_outlined,
                      title: _query.isNotEmpty || _filter != 'all'
                          ? 'Aucun article ici'
                          : 'Ajoutez votre premier article',
                      message: _query.isNotEmpty || _filter != 'all'
                          ? null
                          : 'Une photo, un prix, une quantité : il est en vente dès que vous le publiez.',
                    ),
                  ],
                  AsyncValue(value: final v?) => [
                    for (final p in v.items) ...[
                      if (_selecting)
                        _PickRow(product: p, on: _selected.contains(p.id), onTap: () => _toggle(p.id))
                      else
                        _ProductCard(
                          product: p,
                          onLongPress: () => _toggle(p.id),
                          publishing: _publishing == p.id,
                          onOpen: () => _open(p.id),
                          onPublish: canAdd && _publishing == null ? () => _publish(p) : null,
                          onWrite: () => writeToBurkiBuy(
                            context,
                            ref,
                            'Bonjour BurkiBuy, mon article « ${p.name} » a été retiré.',
                          ),
                        ),
                      const SizedBox(height: 10),
                    ],
                  ],
                  AsyncError(:final error) => [
                    MmErrorState(
                      message: error is CatalogFailure ? error.message : 'Chargement impossible.',
                      onRetry: () => ref.invalidate(myShopProductsProvider),
                    ),
                  ],
                  _ => const [MmListSkeleton(rows: 4, padding: EdgeInsets.zero)],
                },
              ],
            ),
          ),
        ),
        bottomNavigationBar: _selecting
            ? (picked.isEmpty ? null : MmSelectionBar(actions: _actions(picked), busy: _busy))
            : canAdd
            ? MmActionBar(
                children: [
                  MmButton(
                    key: const ValueKey('add-product'),
                    label: 'Ajouter un article',
                    icon: Icons.add,
                    onPressed: () => _open(null),
                  ),
                ],
              )
            : null,
      ),
    );
  }
}

/// Ligne serrée pendant la sélection (maquette L2-9).
class _PickRow extends StatelessWidget {
  const _PickRow({required this.product, required this.on, required this.onTap});

  final SellerProduct product;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = product;
    final price = p.promoFcfa ?? p.priceFcfa;
    return Semantics(
      checked: on,
      child: Material(
        key: ValueKey('pick-${p.id}'),
        color: on ? MmColors.iconTint : MmColors.tile,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                MmPick(on: on),
                const SizedBox(width: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox.square(dimension: 54, child: CatalogImage(path: p.thumbPath, decodeWidth: 160)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(p.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: price == null ? 'Sans prix' : '${mmAmount(price)} F',
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            TextSpan(
                              text: p.available <= 0 ? '  épuisé' : '  ${p.available} en stock',
                              style: const TextStyle(fontSize: 13, color: MmColors.inkMuted),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ProductCard extends StatelessWidget {
  const _ProductCard({
    required this.product,
    required this.publishing,
    required this.onOpen,
    required this.onPublish,
    required this.onWrite,
    required this.onLongPress,
  });

  final SellerProduct product;
  final bool publishing;
  final VoidCallback onOpen;
  final VoidCallback? onPublish;
  final VoidCallback onWrite;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final p = product;
    final withdrawn = p.state == 'withdrawn';
    final (label, kind) = switch (p.state) {
      'published' => ('En ligne', MmPillKind.ok),
      'withdrawn' => ('Retiré par BurkiBuy', MmPillKind.bad),
      'archived' => ('Archivé', MmPillKind.mute),
      _ => ('Brouillon', MmPillKind.mute),
    };
    final price = p.promoFcfa ?? p.priceFcfa;
    return Material(
      key: ValueKey('my-product-${p.id}'),
      color: MmColors.tile,
      borderRadius: BorderRadius.circular(MmRadius.lg),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: withdrawn ? null : onOpen,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: SizedBox.square(dimension: 72, child: CatalogImage(path: p.thumbPath, decodeWidth: 200)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(p.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                        Text(
                          '${price == null ? 'Sans prix' : '${mmAmount(price)} F'}, ${p.available} en stock',
                          style: const TextStyle(fontSize: 13, color: MmColors.inkMuted),
                        ),
                        const SizedBox(height: 5),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            MmStatusPill(label: label, kind: kind),
                            if (p.lowStock && !withdrawn) const MmStatusPill(label: 'Stock bas', kind: MmPillKind.warn),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (withdrawn) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: const Color(0xFFFEF2F2), borderRadius: BorderRadius.circular(8)),
                  child: Text.rich(
                    TextSpan(
                      children: [
                        const TextSpan(
                          text: 'Motif : ',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        TextSpan(
                          text:
                              '${(p.withdrawnReason ?? 'non précisé').replaceAll(RegExp(r'\.$'), '')}. Cet article ne peut '
                              'pas être remis en ligne.',
                        ),
                      ],
                    ),
                    style: const TextStyle(fontSize: 13, color: Color(0xFF991B1B)),
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton(onPressed: onWrite, child: const Text('Écrire à BurkiBuy')),
              ] else if (p.state == 'draft') ...[
                const SizedBox(height: 10),
                const Text(
                  'Visible par vous seul. Publiez-le pour le mettre en vente.',
                  style: TextStyle(fontSize: 13, color: MmColors.inkMuted),
                ),
                const SizedBox(height: 8),
                MmButton(key: ValueKey('publish-${p.id}'), label: 'Publier', loading: publishing, onPressed: onPublish),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

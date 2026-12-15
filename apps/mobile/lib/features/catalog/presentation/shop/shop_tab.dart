import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/features.dart';
import '../../../../design_system/components/mm_banner.dart';
import '../../../../design_system/components/mm_button.dart';
import '../../../../design_system/tokens.g.dart';
import '../../data/catalog_repository.dart';
import '../../domain/shop_models.dart';
import 'product_page.dart';
import 'shop_providers.dart';
import 'shop_widgets.dart';

/// Boutique (maquette planche 01, écran « Boutique ») : titre et loupe, pastilles de
/// catégories, grille de produits sur 2 colonnes avec cœur. Recherche et filtres
/// appliqués sur le téléphone : ils fonctionnent aussi hors connexion.
class ShopTab extends ConsumerStatefulWidget {
  const ShopTab({super.key});

  @override
  ConsumerState<ShopTab> createState() => _ShopTabState();
}

class _ShopTabState extends ConsumerState<ShopTab> {
  late final _search = TextEditingController(text: ref.read(shopFilterProvider).query);
  late bool _searching = _search.text.isNotEmpty;
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _update(ShopFilter f) => ref.read(shopFilterProvider.notifier).set(f);

  @override
  Widget build(BuildContext context) {
    final catalog = ref.watch(shopCatalogProvider);
    final filter = ref.watch(shopFilterProvider);
    final text = Theme.of(context).textTheme;

    return RefreshIndicator(
      color: MmColors.primary,
      onRefresh: () => ref.read(shopCatalogProvider.notifier).refresh(),
      child: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(MmSizes.pageGutter, MmSpace.s2, MmSizes.pageGutter, 0),
            sliver: SliverList.list(
              children: [
                Row(
                  children: [
                    Expanded(child: Text('Boutique', style: text.headlineSmall)),
                    PopupMenuButton<ShopSort>(
                      tooltip: 'Trier',
                      initialValue: filter.sort,
                      icon: const Icon(Icons.sort, color: MmColors.ink),
                      onSelected: (v) => _update(filter.copyWith(sort: v)),
                      itemBuilder: (_) => [
                        for (final s in ShopSort.values)
                          CheckedPopupMenuItem(value: s, checked: s == filter.sort, child: Text(s.label)),
                      ],
                    ),
                    IconButton(
                      tooltip: 'Filtres',
                      icon: Badge(
                        isLabelVisible: filter.hasExtraFilters,
                        backgroundColor: MmColors.primary,
                        child: const Icon(Icons.tune, color: MmColors.ink),
                      ),
                      onPressed: catalog.hasValue ? () => _openFilters(catalog.requireValue, filter) : null,
                    ),
                    IconButton(
                      tooltip: _searching ? 'Fermer la recherche' : 'Rechercher',
                      icon: Icon(_searching ? Icons.close : Icons.search, color: MmColors.ink),
                      onPressed: () => setState(() {
                        _searching = !_searching;
                        if (!_searching) {
                          _search.clear();
                          _update(filter.copyWith(query: ''));
                        }
                      }),
                    ),
                  ],
                ),
                if (_searching) ...[
                  const SizedBox(height: MmSpace.s2),
                  TextField(
                    controller: _search,
                    autofocus: true,
                    textInputAction: TextInputAction.search,
                    decoration: const InputDecoration(
                      hintText: 'T-shirt, mug, casquette…',
                      prefixIcon: Icon(Icons.search, color: MmColors.inkMuted),
                    ),
                    onChanged: (v) {
                      _debounce?.cancel();
                      _debounce = Timer(
                        const Duration(milliseconds: 250),
                        () => _update(ref.read(shopFilterProvider).copyWith(query: v)),
                      );
                    },
                  ),
                ],
                const SizedBox(height: MmSpace.s3),
                if (catalog.value case final c?) ...[
                  _CategoryChips(
                    catalog: c,
                    selected: filter.categoryId,
                    onSelect: (id) => _update(filter.copyWith(categoryId: () => id)),
                  ),
                  if (filter.sort != ShopSort.relevance || filter.promoOnly) ...[
                    const SizedBox(height: MmSpace.s2),
                    Wrap(
                      spacing: MmSpace.s2,
                      children: [
                        if (filter.promoOnly)
                          InputChip(
                            label: const Text('Promotions'),
                            onDeleted: () => _update(filter.copyWith(promoOnly: false)),
                          ),
                        if (filter.sort != ShopSort.relevance)
                          InputChip(
                            label: Text('Tri : ${filter.sort.label}'),
                            onDeleted: () => _update(filter.copyWith(sort: ShopSort.relevance)),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: MmSpace.s3),
                  if (c.fromCache) ...[OfflineBanner(catalog: c), const SizedBox(height: MmSpace.s3)],
                ],
              ],
            ),
          ),
          ...switch (catalog) {
            AsyncData(:final value) => _results(context, value, filter),
            AsyncError(:final error) => [
              SliverPadding(
                padding: const EdgeInsets.all(MmSizes.pageGutter),
                sliver: SliverToBoxAdapter(
                  child: MmBanner(
                    kind: MmBannerKind.error,
                    message: error is CatalogFailure ? error.message : 'Catalogue indisponible. Tirez pour réessayer.',
                  ),
                ),
              ),
            ],
            _ => [
              const SliverFillRemaining(
                child: Center(child: CircularProgressIndicator(color: MmColors.primary)),
              ),
            ],
          },
        ],
      ),
    );
  }

  List<Widget> _results(BuildContext context, ShopCatalog catalog, ShopFilter filter) {
    final products = filter.apply(catalog, forSaleOnly: !personalizationEnabled(ref));
    if (products.isEmpty) {
      return [
        SliverPadding(
          padding: const EdgeInsets.all(MmSpace.s6),
          sliver: SliverToBoxAdapter(
            child: Column(
              children: [
                const Icon(Icons.search_off, size: 40, color: MmColors.disabled),
                const SizedBox(height: MmSpace.s3),
                Text(
                  catalog.products.isEmpty ? 'Le catalogue arrive bientôt.' : 'Aucun produit ne correspond.',
                  textAlign: TextAlign.center,
                ),
                if (catalog.products.isNotEmpty) ...[
                  const SizedBox(height: MmSpace.s3),
                  MmButton(
                    label: 'Effacer les filtres',
                    variant: MmButtonVariant.secondary,
                    onPressed: () {
                      _search.clear();
                      _update(const ShopFilter());
                    },
                  ),
                ],
              ],
            ),
          ),
        ),
      ];
    }
    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(MmSizes.pageGutter, 0, MmSizes.pageGutter, MmSpace.s6),
        sliver: ProductGrid(products: products, onOpen: (p) => context.push(ProductPage.routeFor(p.id))),
      ),
    ];
  }

  Future<void> _openFilters(ShopCatalog catalog, ShopFilter filter) async {
    final result = await showModalBottomSheet<ShopFilter>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: MmColors.tile,
      builder: (_) => _FilterSheet(catalog: catalog, filter: filter),
    );
    if (result != null) _update(result);
  }
}

class _CategoryChips extends StatelessWidget {
  const _CategoryChips({required this.catalog, required this.selected, required this.onSelect});

  final ShopCatalog catalog;
  final String? selected;
  final ValueChanged<String?> onSelect;

  @override
  Widget build(BuildContext context) {
    Widget chip(String label, String? id) {
      final on = selected == id;
      return Padding(
        padding: const EdgeInsets.only(right: MmSpace.s2),
        child: ChoiceChip(
          label: Text(label),
          selected: on,
          showCheckmark: false,
          onSelected: (_) => onSelect(id),
          selectedColor: MmColors.primary,
          backgroundColor: MmColors.tile,
          side: BorderSide(color: on ? MmColors.primary : MmColors.border),
          labelStyle: TextStyle(color: MmColors.ink, fontWeight: on ? FontWeight.w600 : FontWeight.w500),
        ),
      );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(children: [chip('Tous', null), for (final c in catalog.usedCategories) chip(c.name, c.id)]),
    );
  }
}

class _FilterSheet extends StatefulWidget {
  const _FilterSheet({required this.catalog, required this.filter});

  final ShopCatalog catalog;
  final ShopFilter filter;

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late ShopFilter _f = widget.filter;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final sizes = <String>{for (final p in widget.catalog.products) ...p.sizes}.toList();
    final colors = <String, String?>{
      for (final p in widget.catalog.products)
        for (final c in p.colors) c.name: c.hex,
    };

    return Padding(
      padding: const EdgeInsets.fromLTRB(MmSizes.pageGutter, 0, MmSizes.pageGutter, MmSpace.s4),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Filtres', style: text.titleLarge),
            if (sizes.isNotEmpty) ...[
              const SizedBox(height: MmSpace.s4),
              Text('Taille', style: text.titleSmall),
              const SizedBox(height: MmSpace.s2),
              Wrap(
                spacing: MmSpace.s2,
                runSpacing: MmSpace.s2,
                children: [
                  for (final s in sizes)
                    ChoiceChip(
                      label: Text(s),
                      selected: _f.size == s,
                      showCheckmark: false,
                      selectedColor: MmColors.primary,
                      onSelected: (on) => setState(() => _f = _f.copyWith(size: () => on ? s : null)),
                    ),
                ],
              ),
            ],
            if (colors.isNotEmpty) ...[
              const SizedBox(height: MmSpace.s4),
              Text('Couleur', style: text.titleSmall),
              const SizedBox(height: MmSpace.s2),
              Wrap(
                spacing: MmSpace.s2,
                runSpacing: MmSpace.s2,
                children: [
                  for (final e in colors.entries)
                    ChoiceChip(
                      avatar: ColorDot(hex: e.value, size: 14),
                      label: Text(e.key),
                      selected: _f.color == e.key,
                      showCheckmark: false,
                      selectedColor: MmColors.primary,
                      onSelected: (on) => setState(() => _f = _f.copyWith(color: () => on ? e.key : null)),
                    ),
                ],
              ),
            ],
            const SizedBox(height: MmSpace.s3),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('En promotion'),
              value: _f.promoOnly,
              activeTrackColor: MmColors.success,
              onChanged: (v) => setState(() => _f = _f.copyWith(promoOnly: v)),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Disponibles uniquement'),
              value: _f.availableOnly,
              activeTrackColor: MmColors.success,
              onChanged: (v) => setState(() => _f = _f.copyWith(availableOnly: v)),
            ),
            const SizedBox(height: MmSpace.s3),
            MmButton(label: 'Appliquer', onPressed: () => Navigator.pop(context, _f)),
            const SizedBox(height: MmSpace.s2),
            MmButton(
              label: 'Réinitialiser',
              variant: MmButtonVariant.text,
              onPressed: () => Navigator.pop(
                context,
                _f.copyWith(size: () => null, color: () => null, availableOnly: false, promoOnly: false),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

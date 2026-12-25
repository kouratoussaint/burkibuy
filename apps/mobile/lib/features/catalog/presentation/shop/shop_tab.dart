import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/features.dart';
import '../../../../design_system/components/mm_button.dart';
import '../../../../design_system/tokens.g.dart';
import '../../domain/shop_models.dart';
import 'product_page.dart';
import 'shop_providers.dart';
import 'shop_widgets.dart';
import '../../../../design_system/components/mm_v2.dart';

/// Boutique, design A (D21) : recherche toujours visible, onglets de catégories, pastilles de tri et de
/// filtres (promotion, taille, couleur), nombre d'articles, grille sur fond gris clair. Recherche et filtres
/// appliqués sur le téléphone : ils fonctionnent aussi hors connexion.
class ShopTab extends ConsumerStatefulWidget {
  const ShopTab({super.key, this.onSearch, this.onCategories});

  /// Ouvre la recherche plein écran (lot 10.3) ; sans elle, le champ se tape directement.
  final VoidCallback? onSearch;

  /// Revient à la page des catégories.
  final VoidCallback? onCategories;

  @override
  ConsumerState<ShopTab> createState() => _ShopTabState();
}

class _ShopTabState extends ConsumerState<ShopTab> {
  late final _search = TextEditingController(text: ref.read(shopFilterProvider).query);
  final _searchFocus = FocusNode();
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    // Ouverte depuis la recherche de l'accueil : curseur dans le champ.
    if (ref.read(shopSearchFocusProvider) > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _searchFocus.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchFocus.dispose();
    _search.dispose();
    super.dispose();
  }

  void _update(ShopFilter f) => ref.read(shopFilterProvider.notifier).set(f);

  @override
  Widget build(BuildContext context) {
    final catalog = ref.watch(shopCatalogProvider);
    final filter = ref.watch(shopFilterProvider);
    final text = Theme.of(context).textTheme;
    ref.listen(shopSearchFocusProvider, (_, _) => _searchFocus.requestFocus());
    // Terme choisi dans la recherche plein écran : affiché dans le champ.
    ref.listen(shopFilterProvider, (_, f) {
      if (_search.text != f.query) _search.text = f.query;
    });

    final c = catalog.value;
    final popularity = ref.watch(salesCountsProvider).value;
    final count = c == null
        ? 0
        : filter.apply(c, forSaleOnly: !personalizationEnabled(ref), popularity: popularity).length;
    Widget pill(String label, {required bool on, VoidCallback? onTap, bool dropdown = false, String? tooltip}) {
      final chip = Material(
        color: on ? MmColors.ink : MmColors.tile,
        shape: StadiumBorder(side: BorderSide(color: on ? MmColors.ink : MmColors.border)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            alignment: Alignment.center,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: text.labelLarge?.copyWith(
                    color: on ? Colors.white : MmColors.ink,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (dropdown) Icon(Icons.expand_more, size: 18, color: on ? Colors.white : MmColors.ink),
              ],
            ),
          ),
        ),
      );
      return Padding(
        padding: const EdgeInsets.only(right: MmSpace.s2),
        child: tooltip == null ? chip : Tooltip(message: tooltip, child: chip),
      );
    }

    return ColoredBox(
      color: MmColors.surfaceMuted,
      child: RefreshIndicator(
        color: MmColors.primary,
        onRefresh: () => ref.read(shopCatalogProvider.notifier).refresh(),
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Container(
                color: MmColors.tile,
                padding: EdgeInsets.fromLTRB(widget.onCategories == null ? 12 : 0, MmSpace.s2, 4, MmSpace.s2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        if (widget.onCategories != null)
                          IconButton(
                            key: const ValueKey('back-categories'),
                            tooltip: 'Catégories',
                            icon: const Icon(Icons.arrow_back, color: MmColors.ink),
                            onPressed: widget.onCategories,
                          ),
                        Expanded(
                          child: TextField(
                            key: const ValueKey('shop-search'),
                            controller: _search,
                            focusNode: _searchFocus,
                            // Recherche plein écran (10.3) quand la coque la fournit.
                            readOnly: widget.onSearch != null,
                            onTap: widget.onSearch,
                            textInputAction: TextInputAction.search,
                            decoration: InputDecoration(
                              hintText: 'Article, marque ou boutique',
                              isDense: true,
                              filled: true,
                              fillColor: MmColors.tile,
                              prefixIcon: const Icon(Icons.search, color: MmColors.inkMuted),
                              suffixIcon: _search.text.isEmpty
                                  ? null
                                  : IconButton(
                                      tooltip: 'Effacer la recherche',
                                      icon: const Icon(Icons.close, color: MmColors.ink),
                                      onPressed: () {
                                        _search.clear();
                                        _update(filter.copyWith(query: ''));
                                        setState(() {});
                                      },
                                    ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(999),
                                borderSide: const BorderSide(color: MmColors.primary, width: 2),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(999),
                                borderSide: const BorderSide(color: MmColors.primary, width: 2),
                              ),
                            ),
                            onChanged: (v) {
                              setState(() {});
                              _debounce?.cancel();
                              _debounce = Timer(
                                const Duration(milliseconds: 250),
                                () => _update(ref.read(shopFilterProvider).copyWith(query: v)),
                              );
                            },
                          ),
                        ),
                        IconButton(
                          tooltip: 'Filtres',
                          icon: Badge(
                            isLabelVisible: filter.hasExtraFilters,
                            label: Text('${filter.extraFilterCount}'),
                            backgroundColor: MmColors.brandYellow,
                            textColor: MmColors.ink,
                            child: const Icon(Icons.tune, color: MmColors.ink),
                          ),
                          onPressed: c != null ? () => _openFilters(c, filter) : null,
                        ),
                      ],
                    ),
                    if (c != null) ...[
                      const SizedBox(height: MmSpace.s1),
                      _CategoryChips(
                        catalog: c,
                        selected: filter.categoryId,
                        onSelect: (id) => _update(filter.copyWith(categoryId: () => id)),
                      ),
                      const SizedBox(height: MmSpace.s2),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            if (filter.brand case final b?)
                              pill(
                                '$b  ×',
                                on: true,
                                tooltip: 'Retirer la marque',
                                onTap: () => _update(filter.copyWith(brand: () => null)),
                              ),
                            if (filter.city case final c?)
                              pill(
                                'Livré vite à $c  ×',
                                on: true,
                                tooltip: 'Retirer',
                                onTap: () => _update(filter.copyWith(city: () => null)),
                              ),
                            if (filter.maxPrice != null || filter.minPrice != null)
                              pill(
                                filter.minPrice == null ? 'Moins de ${mmAmount(filter.maxPrice!)} F  ×' : 'Prix  ×',
                                on: true,
                                tooltip: 'Retirer le prix',
                                onTap: () => _update(filter.copyWith(minPrice: () => null, maxPrice: () => null)),
                              ),
                            pill(
                              filter.sort == ShopSort.relevance ? 'Trier' : 'Tri : ${filter.sort.label}',
                              on: filter.sort != ShopSort.relevance,
                              dropdown: true,
                              tooltip: 'Trier',
                              onTap: () => _openSort(filter),
                            ),
                            pill(
                              'En promotion',
                              on: filter.promoOnly,
                              onTap: () => _update(filter.copyWith(promoOnly: !filter.promoOnly)),
                            ),
                            pill(
                              filter.size == null ? 'Taille' : 'Taille : ${filter.size}',
                              on: filter.size != null,
                              dropdown: true,
                              onTap: () => _openFilters(c, filter),
                            ),
                            pill(
                              filter.color == null ? 'Couleur' : 'Couleur : ${filter.color}',
                              on: filter.color != null,
                              dropdown: true,
                              onTap: () => _openFilters(c, filter),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (c != null)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(14, MmSpace.s3, 14, MmSpace.s2),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (c.fromCache) ...[OfflineBanner(catalog: c), const SizedBox(height: MmSpace.s2)],
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: '$count article${count > 1 ? 's' : ''}',
                              style: const TextStyle(fontWeight: FontWeight.w700, color: MmColors.ink),
                            ),
                            if (filter.query.trim().isNotEmpty) TextSpan(text: ' pour « ${filter.query.trim()} »'),
                          ],
                        ),
                        style: text.bodySmall?.copyWith(color: MmColors.inkMuted),
                      ),
                    ],
                  ),
                ),
              ),
            ...switch (catalog) {
              AsyncData(:final value) => _results(context, value, filter),
              AsyncError(:final error) => [
                SliverToBoxAdapter(
                  child: MmErrorState(
                    message: mmErrorMessage(error, 'Catalogue indisponible.'),
                    offline: mmIsOffline(error),
                    onRetry: () => ref.invalidate(shopCatalogProvider),
                  ),
                ),
              ],
              _ => [
                const SliverPadding(
                  padding: EdgeInsets.all(MmSizes.pageGutter),
                  sliver: ProductGridSkeleton(count: 6, sliver: true),
                ),
              ],
            },
          ],
        ),
      ),
    );
  }

  Future<void> _openSort(ShopFilter filter) async {
    final picked = await showModalBottomSheet<ShopSort>(
      context: context,
      showDragHandle: true,
      backgroundColor: MmColors.tile,
      builder: (context) => SafeArea(
        child: RadioGroup<ShopSort>(
          groupValue: filter.sort,
          onChanged: (v) => Navigator.pop(context, v),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: MmSizes.pageGutter),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text('Trier par', style: Theme.of(context).textTheme.titleLarge),
                ),
              ),
              for (final s in ShopSort.values)
                RadioListTile<ShopSort>(value: s, title: Text(s.label), activeColor: MmColors.primary),
            ],
          ),
        ),
      ),
    );
    if (picked != null) _update(ref.read(shopFilterProvider).copyWith(sort: picked));
  }

  List<Widget> _results(BuildContext context, ShopCatalog catalog, ShopFilter filter) {
    final products = filter.apply(
      catalog,
      forSaleOnly: !personalizationEnabled(ref),
      popularity: ref.watch(salesCountsProvider).value,
    );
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
        padding: const EdgeInsets.fromLTRB(12, 0, 12, MmSpace.s6),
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
    final text = Theme.of(context).textTheme;
    Widget tab(String label, String? id, {bool? active}) {
      final on = active ?? selected == id;
      return Semantics(
        selected: on,
        button: true,
        child: InkWell(
          onTap: () => onSelect(id),
          child: Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: on ? MmColors.primary : Colors.transparent, width: 3)),
            ),
            child: Text(
              label,
              style: text.bodyMedium?.copyWith(
                color: on ? MmColors.ink : MmColors.inkMuted,
                fontWeight: on ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
        ),
      );
    }

    final root = catalog.rootOf(selected);
    final types = root == null ? const <ShopCategory>[] : catalog.usedTypes(root.id);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              tab('Tous', null),
              for (final c in catalog.usedRoots) tab(c.name, c.id, active: c == root),
            ],
          ),
        ),
        if (types.isNotEmpty)
          SingleChildScrollView(
            key: const ValueKey('types'),
            scrollDirection: Axis.horizontal,
            child: Row(children: [for (final c in types) tab(c.name, c.id)]),
          ),
      ],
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
                      labelStyle: TextStyle(color: _f.size == s ? MmColors.onPrimary : MmColors.ink),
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
                      labelStyle: TextStyle(color: _f.color == e.key ? MmColors.onPrimary : MmColors.ink),
                      onSelected: (on) => setState(() => _f = _f.copyWith(color: () => on ? e.key : null)),
                    ),
                ],
              ),
            ],
            const SizedBox(height: MmSpace.s4),
            Text('Prix', style: text.titleSmall),
            const SizedBox(height: MmSpace.s2),
            Wrap(
              spacing: MmSpace.s2,
              runSpacing: MmSpace.s2,
              children: [
                for (final (label, min, max) in const [
                  ('Moins de 5 000', null, 5000),
                  ('5 000 – 10 000', 5000, 10000),
                  ('10 000 – 20 000', 10000, 20000),
                  ('Plus de 20 000', 20000, null),
                ])
                  ChoiceChip(
                    label: Text('$label FCFA'),
                    selected: _f.minPrice == min && _f.maxPrice == max && (min != null || max != null),
                    showCheckmark: false,
                    selectedColor: MmColors.primary,
                    labelStyle: TextStyle(
                      color: _f.minPrice == min && _f.maxPrice == max && (min != null || max != null)
                          ? MmColors.onPrimary
                          : MmColors.ink,
                    ),
                    onSelected: (on) => setState(
                      () => _f = _f.copyWith(minPrice: () => on ? min : null, maxPrice: () => on ? max : null),
                    ),
                  ),
              ],
            ),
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
                _f.copyWith(
                  size: () => null,
                  color: () => null,
                  availableOnly: false,
                  promoOnly: false,
                  minPrice: () => null,
                  maxPrice: () => null,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

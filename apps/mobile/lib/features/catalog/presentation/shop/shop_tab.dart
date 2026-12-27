import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/features.dart';
import '../../../../design_system/components/mm_button.dart';
import '../../../../design_system/tokens.g.dart';
import '../../domain/shop_models.dart';
import '../../../../features/cart/presentation/cart_page.dart' show CartButton;
import 'product_page.dart';
import 'shop_providers.dart';
import 'shop_widgets.dart';
import '../../../../design_system/components/mm_v2.dart';

/// « Tous les articles », concept C (maquette KC-Articles, retenue le 27/12/2026 à 22:54) : en-tête blanc avec titre,
/// recherche, filtres et panier ; pastilles de tri et de catégories ; une ligne par article, la liste s'allonge au fil
/// du défilement.
/// Recherche et filtres appliqués sur le téléphone : ils fonctionnent aussi hors connexion.
class ShopTab extends ConsumerStatefulWidget {
  const ShopTab({super.key, this.onSearch, this.onBack});

  /// Ouvre la recherche plein écran (lot 10.3) ; sans elle, le champ se tape directement.
  final VoidCallback? onSearch;

  /// Revient à l'écran d'avant (une catégorie, une marque…) ; absent quand l'onglet est ouvert par la barre.
  final VoidCallback? onBack;

  @override
  ConsumerState<ShopTab> createState() => _ShopTabState();
}

class _ShopTabState extends ConsumerState<ShopTab> {
  // Créé dès l'ouverture : avec la recherche plein écran le champ n'est pas affiché, mais il est libéré à la fermeture.
  late final TextEditingController _search;
  final _searchFocus = FocusNode();
  Timer? _debounce;

  /// Articles affichés : la grille s'allonge de [_page] au fil du défilement (maquette KM-Articles).
  static const _page = 24;
  int _shown = _page;
  bool _more = false;

  @override
  void initState() {
    super.initState();
    _search = TextEditingController(text: ref.read(shopFilterProvider).query);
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
      setState(() => _shown = _page);
    });

    final c = catalog.value;
    final popularity = ref.watch(salesCountsProvider).value;
    final count = c == null
        ? 0
        : filter.apply(c, forSaleOnly: !personalizationEnabled(ref), popularity: popularity).length;
    Widget pill(String label, {required bool on, VoidCallback? onTap, IconData? icon, String? tooltip}) {
      final shape = RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: on ? MmColors.primary : _pillBorder),
      );
      final chip = Material(
        color: on ? MmColors.primary : MmColors.tile,
        shape: shape,
        child: InkWell(
          customBorder: shape,
          onTap: onTap,
          child: Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            alignment: Alignment.center,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [
                if (icon != null) Icon(icon, size: 18, color: on ? MmColors.onPrimary : MmColors.ink),
                Text(
                  label,
                  style: text.labelLarge?.copyWith(
                    color: on ? MmColors.onPrimary : MmColors.ink,
                    fontWeight: FontWeight.w600,
                  ),
                ),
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

    final title = switch (filter) {
      ShopFilter(:final query) when query.trim().isNotEmpty => '« ${query.trim()} »',
      ShopFilter(:final categoryId?) when c?.categoryById(categoryId) != null => c!.categoryById(categoryId)!.name,
      ShopFilter(:final brand?) => brand,
      _ => 'Tous les articles',
    };
    final root = c?.rootOf(filter.categoryId);
    final types = root == null || c == null ? const <ShopCategory>[] : c.usedTypes(root.id);

    return ColoredBox(
      color: MmColors.surfaceMuted,
      child: RefreshIndicator(
        color: MmColors.primary,
        onRefresh: () => ref.read(shopCatalogProvider.notifier).refresh(),
        child: NotificationListener<ScrollNotification>(
          onNotification: (n) {
            if (n.metrics.extentAfter < 600 && _more) setState(() => _shown += _page);
            return false;
          },
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Container(
                  color: MmColors.tile,
                  padding: EdgeInsets.fromLTRB(widget.onBack == null ? 16 : 4, 8, 4, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          if (widget.onBack != null)
                            IconButton(
                              key: const ValueKey('articles-back'),
                              tooltip: 'Retour',
                              icon: const Icon(Icons.arrow_back, color: MmColors.ink),
                              onPressed: widget.onBack,
                            ),
                          Expanded(
                            child: Text(
                              title,
                              key: const ValueKey('articles-title'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: MmFonts.heading,
                                fontSize: 20,
                                fontWeight: FontWeight.w700,
                                color: MmColors.ink,
                              ),
                            ),
                          ),
                          if (widget.onSearch != null)
                            IconButton(
                              key: const ValueKey('articles-search'),
                              tooltip: 'Rechercher',
                              icon: const Icon(Icons.search, color: MmColors.ink),
                              onPressed: widget.onSearch,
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
                          const CartButton(color: MmColors.ink),
                        ],
                      ),
                      if (widget.onSearch == null)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(0, 6, 12, 0),
                          child: TextField(
                            key: const ValueKey('shop-search'),
                            controller: _search,
                            focusNode: _searchFocus,
                            textInputAction: TextInputAction.search,
                            decoration: InputDecoration(
                              hintText: 'Article, marque ou boutique',
                              isDense: true,
                              filled: true,
                              fillColor: MmColors.surfaceMuted,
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
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(999),
                                borderSide: BorderSide.none,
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
                      if (c != null) ...[
                        const SizedBox(height: 8),
                        SingleChildScrollView(
                          key: const ValueKey('article-pills'),
                          scrollDirection: Axis.horizontal,
                          padding: EdgeInsets.only(left: widget.onBack == null ? 0 : 12),
                          child: Row(
                            children: [
                              pill(
                                filter.sort == ShopSort.relevance ? 'Trier' : 'Tri : ${filter.sort.label}',
                                on: filter.sort != ShopSort.relevance,
                                icon: Icons.swap_vert,
                                tooltip: 'Trier',
                                onTap: () => _openSort(filter),
                              ),
                              if (filter.query.trim().isNotEmpty && widget.onSearch != null)
                                pill(
                                  '${filter.query.trim()}  ×',
                                  on: true,
                                  tooltip: 'Effacer la recherche',
                                  onTap: () => _update(filter.copyWith(query: '')),
                                ),
                              if (filter.brand case final b?)
                                pill(
                                  '$b  ×',
                                  on: true,
                                  tooltip: 'Retirer la marque',
                                  onTap: () => _update(filter.copyWith(brand: () => null)),
                                ),
                              if (filter.city case final city?)
                                pill(
                                  'Livré vite à $city  ×',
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
                                'Tous',
                                on: filter.categoryId == null,
                                onTap: () => _update(filter.copyWith(categoryId: () => null)),
                              ),
                              for (final r in c.usedRoots)
                                pill(
                                  r.name,
                                  on: r == root,
                                  onTap: () => _update(filter.copyWith(categoryId: () => r.id)),
                                ),
                            ],
                          ),
                        ),
                        if (types.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: SingleChildScrollView(
                              key: const ValueKey('types'),
                              scrollDirection: Axis.horizontal,
                              padding: EdgeInsets.only(left: widget.onBack == null ? 0 : 12),
                              child: Row(
                                spacing: 6,
                                children: [
                                  for (final t in types)
                                    _TypeChip(
                                      label: t.name,
                                      on: filter.categoryId == t.id,
                                      onTap: () => _update(
                                        filter.copyWith(categoryId: () => filter.categoryId == t.id ? root!.id : t.id),
                                      ),
                                    ),
                                ],
                              ),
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
                _ => [const SliverPadding(padding: EdgeInsets.all(MmSizes.pageGutter), sliver: ProductListSkeleton())],
              },
            ],
          ),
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
    _more = products.length > _shown;
    return [
      SliverPadding(
        padding: EdgeInsets.fromLTRB(12, 0, 12, _more ? 0 : MmSpace.s6),
        sliver: ProductList(
          products: _more ? products.take(_shown).toList() : products,
          onOpen: (p) => context.push(ProductPage.routeFor(p.id)),
        ),
      ),
      if (_more)
        const SliverToBoxAdapter(
          child: Padding(
            key: ValueKey('articles-more'),
            padding: EdgeInsets.fromLTRB(16, 16, 16, 28),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 10,
              children: [
                SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2, color: MmColors.primary),
                ),
                Flexible(
                  child: Text('Chargement de la suite…', style: TextStyle(color: MmColors.inkMuted)),
                ),
              ],
            ),
          ),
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

/// Bordure des pastilles du concept C.
const _pillBorder = Color(0xFFD1D5DB);

/// Type d'une catégorie (deuxième rangée de pastilles).
class _TypeChip extends StatelessWidget {
  const _TypeChip({required this.label, required this.on, required this.onTap});

  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(10),
      side: BorderSide(color: on ? MmColors.primary : MmColors.border),
    );
    return Semantics(
      selected: on,
      button: true,
      child: Material(
        color: on ? MmColors.iconTint : MmColors.surfaceMuted,
        shape: shape,
        child: InkWell(
          customBorder: shape,
          onTap: onTap,
          child: Container(
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            alignment: Alignment.center,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: on ? MmColors.primary : MmColors.ink,
              ),
            ),
          ),
        ),
      ),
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
                    label: Text('$label F'),
                    selected: _f.minPrice == min && _f.maxPrice == max && (min != null || max != null),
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

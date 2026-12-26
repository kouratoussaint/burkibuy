import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/router/app_router.dart' show Routes;
import '../../../../design_system/components/mm_v2.dart';
import '../../../../design_system/tokens.g.dart';
import '../../../home/presentation/home_shell_page.dart' show homeShopTab, homeTabRequestProvider;
import '../../../shops/admin/market_widgets.dart' show MarketChip;
import '../../../shops/presentation/public_shop_page.dart';
import '../../../shops/presentation/shop_form_page.dart';
import '../../../shops/presentation/shop_widgets.dart' show ShopLogo, VerifiedMark;
import '../../../shops/shops.dart' show marketplaceInfoProvider, myShopProvider;
import '../../domain/shop_models.dart';
import 'shop_providers.dart';
import 'shop_widgets.dart';

/// Catégories, boutiques et marques de l'application (maquettes APP-Categories et APP-Boutiques).

/// Champ de recherche blanc du bandeau vert ; un appui ouvre la recherche.
class MarketSearchField extends StatelessWidget {
  const MarketSearchField({super.key, required this.onTap, this.hint = 'Article, marque ou boutique'});

  final VoidCallback onTap;
  final String hint;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Rechercher : $hint',
    excludeSemantics: true,
    child: Material(
      color: MmColors.tile,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 48,
          child: Row(
            children: [
              const SizedBox(width: 14),
              const Icon(Icons.search, color: MmColors.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  hint,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 15, color: MmColors.inkMuted),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

const _headTitle = TextStyle(
  fontFamily: MmFonts.heading,
  fontWeight: FontWeight.w600,
  fontSize: 19,
  color: MmColors.highlight,
);

/// Onglet Catégories : catégories principales à gauche, types de celle qui est choisie à droite.
class CategoriesView extends ConsumerStatefulWidget {
  const CategoriesView({super.key, required this.onOpen, required this.onSearch});

  final ValueChanged<ShopFilter> onOpen;
  final VoidCallback onSearch;

  @override
  ConsumerState<CategoriesView> createState() => _CategoriesViewState();
}

class _CategoriesViewState extends ConsumerState<CategoriesView> {
  String? _root;

  @override
  Widget build(BuildContext context) {
    final catalog = ref.watch(shopCatalogProvider);
    return ColoredBox(
      color: MmColors.surfaceMuted,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: MmColors.primary,
            padding: EdgeInsets.fromLTRB(12, 10 + MediaQuery.paddingOf(context).top, 12, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Catégories', style: _headTitle),
                const SizedBox(height: 10),
                MarketSearchField(key: const ValueKey('categories-search'), onTap: widget.onSearch),
              ],
            ),
          ),
          Expanded(
            child: switch (catalog) {
              // Colonnes étroites : texte peu agrandi, jamais coupé au milieu d'un mot.
              AsyncValue(value: final c?) => MediaQuery.withClampedTextScaling(maxScaleFactor: 1, child: _body(c)),
              AsyncError(:final error) => MmErrorState(
                message: mmErrorMessage(error, 'Catalogue indisponible.'),
                offline: mmIsOffline(error),
                onRetry: () => ref.invalidate(shopCatalogProvider),
              ),
              _ => const MmListSkeleton(rows: 6),
            },
          ),
        ],
      ),
    );
  }

  Widget _body(ShopCatalog c) {
    final display = shopDisplay(ref);
    final used = c.usedCategories.map((x) => x.id).toSet();
    // Avant les premiers articles, tout est montré ; ensuite, le réglage « types sans article » décide.
    bool shown(ShopCategory x) => used.isEmpty || display.emptyTypes || used.contains(x.id);
    final roots = c.categories.where((x) => c.categoryById(x.parentId) == null && shown(x)).toList();
    if (roots.isEmpty) return const MmEmptyState(icon: Icons.grid_view_outlined, title: 'Les catégories arrivent');
    final root = roots.where((x) => x.id == _root).firstOrNull ?? roots.first;
    final types = c.categories.where((x) => x.parentId == root.id && shown(x)).toList();
    final brands = c.brands(root.id).take(6).toList();
    final count = ShopFilter(categoryId: root.id).apply(c, forSaleOnly: true).length;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: 104,
          child: ColoredBox(
            color: MmColors.tile,
            child: ListView(
              key: const ValueKey('roots'),
              padding: EdgeInsets.zero,
              children: [
                for (final x in roots) _Root(x, selected: x == root, onTap: () => setState(() => _root = x.id)),
              ],
            ),
          ),
        ),
        Expanded(
          child: ListView(
            key: ValueKey('types-${root.id}'),
            padding: const EdgeInsets.all(12),
            children: [
              Material(
                color: MmColors.ink,
                borderRadius: BorderRadius.circular(14),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  key: const ValueKey('open-root'),
                  onTap: () => widget.onOpen(ShopFilter(categoryId: root.id)),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(root.name, style: _headTitle.copyWith(fontSize: 15.5)),
                              Text(
                                count == 0 ? 'Bientôt des articles' : '$count article${count > 1 ? 's' : ''}',
                                style: const TextStyle(fontSize: 13.5, color: Colors.white),
                              ),
                            ],
                          ),
                        ),
                        const Icon(Icons.chevron_right, color: Colors.white),
                      ],
                    ),
                  ),
                ),
              ),
              for (var i = 0; i < types.length; i += 2)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 8,
                      children: [
                        for (var k = i; k < i + 2; k++)
                          Expanded(
                            child: k < types.length
                                ? _Type(
                                    types[k],
                                    photo: c.photoOf(types[k].id),
                                    onTap: () => widget.onOpen(ShopFilter(categoryId: types[k].id)),
                                  )
                                : const SizedBox.shrink(),
                          ),
                      ],
                    ),
                  ),
                ),
              if (brands.isNotEmpty) ...[
                const Padding(
                  padding: EdgeInsets.fromLTRB(0, 16, 0, 10),
                  child: Text(
                    'Marques',
                    style: TextStyle(fontFamily: MmFonts.heading, fontWeight: FontWeight.w600, fontSize: 17),
                  ),
                ),
                BrandGrid(
                  brands: brands,
                  columns: 2,
                  onOpen: (b) => widget.onOpen(ShopFilter(brand: b.name, categoryId: root.id)),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _Root extends StatelessWidget {
  const _Root(this.category, {required this.selected, required this.onTap});

  final ShopCategory category;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    button: true,
    child: InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 74),
        padding: const EdgeInsets.fromLTRB(1, 8, 4, 8),
        decoration: BoxDecoration(
          color: selected ? MmColors.surfaceMuted : null,
          border: Border(left: BorderSide(color: selected ? MmColors.brandYellow : Colors.transparent, width: 4)),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(categoryIcon(category), size: 23, color: MmColors.primary),
            const SizedBox(height: 4),
            Text(
              category.name,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11.5,
                height: 1.25,
                color: MmColors.ink,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Type extends StatelessWidget {
  const _Type(this.category, {required this.photo, required this.onTap});

  final ShopCategory category;
  final String? photo;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: MmColors.tile,
    borderRadius: BorderRadius.circular(12),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 10, 6, 10),
        child: Column(
          children: [
            SizedBox(
              height: 62,
              child: photo == null
                  ? Center(child: Icon(categoryIcon(category), size: 34, color: MmColors.primary))
                  : CatalogImage(path: photo, decodeWidth: 240, fit: BoxFit.contain),
            ),
            const SizedBox(height: 6),
            Text(
              category.name,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 12.5,
                height: 1.25,
                letterSpacing: 0,
                fontWeight: FontWeight.w600,
                color: MmColors.ink,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Marques en tuiles blanches : logo, sinon nom.
class BrandGrid extends StatelessWidget {
  const BrandGrid({super.key, required this.brands, required this.onOpen, this.columns = 3});

  final List<ShopBrand> brands;
  final ValueChanged<ShopBrand> onOpen;
  final int columns;

  @override
  Widget build(BuildContext context) => Column(
    spacing: 8,
    children: [
      for (var i = 0; i < brands.length; i += columns)
        Row(
          spacing: 8,
          children: [
            for (var k = i; k < i + columns; k++)
              Expanded(
                child: k >= brands.length
                    ? const SizedBox.shrink()
                    : Semantics(
                        button: true,
                        label: brands[k].name,
                        excludeSemantics: true,
                        child: Material(
                          color: MmColors.tile,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                            side: const BorderSide(color: MmColors.border),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            key: ValueKey('brand-${brands[k].name}'),
                            onTap: () => onOpen(brands[k]),
                            child: Container(
                              height: 56,
                              padding: const EdgeInsets.all(8),
                              alignment: Alignment.center,
                              child: brands[k].logo == null
                                  ? FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        brands[k].name,
                                        style: const TextStyle(
                                          fontFamily: MmFonts.heading,
                                          fontWeight: FontWeight.w700,
                                          fontSize: 17,
                                          color: MmColors.ink,
                                        ),
                                      ),
                                    )
                                  : CatalogImage(path: brands[k].logo, decodeWidth: 240, fit: BoxFit.contain),
                            ),
                          ),
                        ),
                      ),
              ),
          ],
        ),
    ],
  );
}

/// Nom de la boutique, badge et précision (ville, nombre d'articles).
class ShopNameLine extends StatelessWidget {
  const ShopNameLine({super.key, required this.shop, required this.detail});

  final ShopCardInfo shop;
  final String detail;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Flexible(
            child: Text(
              shop.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700, color: MmColors.ink),
            ),
          ),
          if (shop.verified) ...[const SizedBox(width: 4), const VerifiedMark(label: false)],
        ],
      ),
      Text(
        detail,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 13, color: MmColors.inkMuted),
      ),
    ],
  );
}

/// Trois photos d'articles d'une boutique.
class ShopThumbs extends StatelessWidget {
  const ShopThumbs({super.key, required this.paths, required this.height});

  final List<String> paths;
  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    child: Row(
      spacing: 6,
      children: [
        for (var i = 0; i < 3; i++)
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: ColoredBox(
                color: MmColors.surfaceMuted,
                child: i < paths.length
                    ? SizedBox.expand(
                        child: CatalogImage(path: paths[i], decodeWidth: 240, fit: BoxFit.contain),
                      )
                    : const SizedBox.expand(),
              ),
            ),
          ),
      ],
    ),
  );
}

/// Ouvre l'onglet des articles avec un filtre, depuis une page posée sur l'accueil.
void openArticles(BuildContext context, WidgetRef ref, ShopFilter filter) {
  ref.read(shopFilterProvider.notifier).set(filter);
  ref.read(homeTabRequestProvider.notifier).open(homeShopTab);
  context.go(Routes.home);
}

AppBar _greenBar(String title, {PreferredSizeWidget? bottom}) => AppBar(
  title: Text(title, style: _headTitle),
  backgroundColor: MmColors.primary,
  surfaceTintColor: Colors.transparent,
  foregroundColor: MmColors.onPrimary,
  systemOverlayStyle: SystemUiOverlayStyle.light,
  bottom: bottom,
);

/// Toutes les boutiques (maquette APP-Boutiques).
class ShopsPage extends ConsumerStatefulWidget {
  const ShopsPage({super.key});

  static const route = '/boutiques';

  @override
  ConsumerState<ShopsPage> createState() => _ShopsPageState();
}

class _ShopsPageState extends ConsumerState<ShopsPage> {
  String _query = '';
  String? _city;
  bool _verified = false;

  @override
  Widget build(BuildContext context) {
    final shops = ref.watch(shopsListProvider);
    return Scaffold(
      backgroundColor: MmColors.surfaceMuted,
      appBar: _greenBar(
        'Boutiques',
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(60),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: SizedBox(
              height: 48,
              child: TextField(
                key: const ValueKey('shops-search'),
                onChanged: (v) => setState(() => _query = v),
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'Chercher une boutique',
                  filled: true,
                  fillColor: MmColors.tile,
                  contentPadding: EdgeInsets.zero,
                  prefixIcon: const Icon(Icons.search, color: MmColors.primary),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      body: switch (shops) {
        AsyncValue(value: final list?) => RefreshIndicator(
          color: MmColors.primary,
          onRefresh: () => ref.refresh(shopsListProvider.future).then((_) {}, onError: (_) {}),
          child: ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 24), children: _content(list)),
        ),
        AsyncError(:final error) => MmErrorState(
          message: mmErrorMessage(error, 'Boutiques indisponibles.'),
          offline: mmIsOffline(error),
          onRetry: () => ref.invalidate(shopsListProvider),
        ),
        _ => const MmListSkeleton(rows: 4),
      },
    );
  }

  List<Widget> _content(List<ShopCardInfo> list) {
    final cities = {for (final s in list) s.city}.toList();
    final q = foldText(_query);
    final shown = [
      for (final s in list)
        if ((_city == null || s.city == _city) &&
            (!_verified || s.verified) &&
            (q.isEmpty || foldText(s.name).contains(q)))
          s,
    ];
    final canOpen =
        ref.watch(myShopProvider).value == null && (ref.watch(marketplaceInfoProvider).value?.openEnabled ?? false);
    return [
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          spacing: 8,
          children: [
            MarketChip(
              label: 'Toutes',
              selected: _city == null && !_verified,
              onSelected: () => setState(() {
                _city = null;
                _verified = false;
              }),
            ),
            for (final c in cities)
              MarketChip(
                label: c,
                selected: _city == c,
                onSelected: () => setState(() => _city = _city == c ? null : c),
              ),
            if (list.any((s) => s.verified))
              MarketChip(
                label: 'Vérifiées',
                selected: _verified,
                onSelected: () => setState(() => _verified = !_verified),
              ),
          ],
        ),
      ),
      if (shown.isEmpty)
        MmEmptyState(
          icon: Icons.storefront_outlined,
          title: list.isEmpty ? 'Les premières boutiques arrivent' : 'Aucune boutique trouvée',
        ),
      for (final s in shown) _ShopCard(s),
      if (canOpen)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Material(
            color: MmColors.brandYellow,
            borderRadius: BorderRadius.circular(16),
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              key: const ValueKey('open-yours'),
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
              leading: const Icon(Icons.storefront_outlined, color: MmColors.ink, size: 28),
              title: const Text(
                'Ouvrez la vôtre',
                style: TextStyle(fontFamily: MmFonts.heading, fontWeight: FontWeight.w600, color: MmColors.ink),
              ),
              subtitle: const Text('Gratuit, en quelques minutes', style: TextStyle(color: MmColors.ink)),
              trailing: const Icon(Icons.chevron_right, color: MmColors.ink),
              onTap: () => context.push(ShopFormPage.route),
            ),
          ),
        ),
    ];
  }
}

class _ShopCard extends StatelessWidget {
  const _ShopCard(this.shop);

  final ShopCardInfo shop;

  @override
  Widget build(BuildContext context) {
    final s = shop;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Material(
        color: MmColors.tile,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('shop-${s.id}'),
          onTap: () => context.push(PublicShopPage.routeFor(s.id)),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    ShopLogo(name: s.name, path: s.logoPath, size: 46),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ShopNameLine(
                        shop: s,
                        detail: '${s.city}, ${s.products} article${s.products > 1 ? 's' : ''}',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ShopThumbs(paths: s.thumbs, height: 92),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: MmRatingLine(average: s.reviews == 0 ? null : s.rating, count: s.reviews),
                    ),
                    const Text(
                      'Voir la boutique',
                      style: TextStyle(fontWeight: FontWeight.w700, color: MmColors.primary),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Toutes les marques en vente : mêmes tuiles que l'accueil.
class BrandsPage extends ConsumerWidget {
  const BrandsPage({super.key});

  static const route = '/marques';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalog = ref.watch(shopCatalogProvider).value;
    final brands = catalog?.brands();
    return Scaffold(
      backgroundColor: MmColors.surfaceMuted,
      appBar: _greenBar('Marques'),
      body: brands == null
          ? const MmListSkeleton(rows: 4)
          : brands.isEmpty
          ? const MmEmptyState(icon: Icons.sell_outlined, title: 'Les premières marques arrivent')
          : ListView(
              padding: const EdgeInsets.fromLTRB(12, 14, 12, 24),
              children: [
                BrandGrid(
                  brands: brands,
                  onOpen: (b) => openArticles(context, ref, ShopFilter(brand: b.name)),
                ),
              ],
            ),
    );
  }
}

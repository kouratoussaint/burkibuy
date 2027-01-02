import '../../../admin/presentation/peek.dart';

import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/router/app_router.dart' show Routes;
import '../../../../design_system/components/mm_v2.dart';
import '../../../../design_system/tokens.g.dart';
import '../../../home/presentation/home_shell_page.dart' show homeShopTab, homeTabRequestProvider;
import '../../../shops/presentation/public_shop_page.dart';
import '../../../shops/presentation/shop_form_page.dart';
import '../../../shops/presentation/shop_widgets.dart' show ShopLogo, VerifiedMark;
import '../../../shops/shops.dart' show marketplaceInfoProvider, myShopProvider;
import '../../../cart/presentation/cart_page.dart' show CartButton;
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
                Row(
                  children: [
                    const Expanded(child: Text('Catégories', style: _headTitle)),
                    Transform.translate(offset: const Offset(8, 0), child: const CartButton()),
                  ],
                ),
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
                BrandWrap(
                  brands: brands,
                  lines: null,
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

/// Les marques qui ont le plus d'articles d'abord, douze au plus (même règle que le site).
List<ShopBrand> popularBrands(List<ShopBrand> brands) {
  final order = {for (final (i, b) in brands.indexed) b: i};
  final sorted = [...brands]
    ..sort((a, b) => b.count != a.count ? b.count.compareTo(a.count) : order[a]!.compareTo(order[b]!));
  return sorted.take(12).toList();
}

/// Première lettre d'une marque, sans accent ; « 0-9 » pour un chiffre ou un signe (même règle que le site).
String brandLetter(String name) {
  final l = foldText(name).trimLeft().characters.firstOrNull?.toUpperCase() ?? '';
  return RegExp('[A-Z]').hasMatch(l) ? l : '0-9';
}

/// Logo d'une marque à sa largeur réelle ; son nom tant que l'image n'est pas là, ou quand elle n'en a pas.
class BrandLogo extends ConsumerWidget {
  const BrandLogo(this.brand, {super.key, this.height = 26, this.maxWidth = 84});

  final ShopBrand brand;
  final double height;
  final double maxWidth;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = Text(
      brand.name,
      maxLines: 1,
      style: const TextStyle(
        fontFamily: MmFonts.heading,
        fontWeight: FontWeight.w700,
        fontSize: 15,
        height: 1.3,
        color: MmColors.ink,
      ),
    );
    final logo = brand.logo;
    if (logo == null) return FittedBox(fit: BoxFit.scaleDown, child: name);
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth, maxHeight: height),
      child: ref.watch(catalogImageLoaderProvider)(
        ref.read(shopRepositoryProvider).publicUrl(logo),
        fit: BoxFit.contain,
        decodeWidth: 240,
        placeholder: FittedBox(fit: BoxFit.scaleDown, child: name),
      ),
    );
  }
}

/// Cadre blanc d'une marque, touchable.
class _BrandBox extends StatelessWidget {
  const _BrandBox({required this.brand, required this.onOpen, required this.child});

  final ShopBrand brand;
  final ValueChanged<ShopBrand> onOpen;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: brand.name,
    excludeSemantics: true,
    child: Material(
      color: MmColors.tile,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: MmColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(key: ValueKey('brand-${brand.name}'), onTap: () => onOpen(brand), child: child),
    ),
  );
}

/// Marques de l'accueil (maquette MQ-A du 02/01/2027) : chacune prend la largeur de son logo ou de son nom et passe
/// à la ligne ; deux lignes au plus, « Toutes » montre le reste. Sans limite dans une catégorie.
class BrandWrap extends StatelessWidget {
  const BrandWrap({super.key, required this.brands, required this.onOpen, this.lines = 2});

  final int? lines;

  final List<ShopBrand> brands;
  final ValueChanged<ShopBrand> onOpen;

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: 1.3,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxHeight: lines == null ? double.infinity : lines! * 52 - 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        clipBehavior: Clip.hardEdge,
        children: [
          for (final b in brands)
            _BrandBox(
              brand: b,
              onOpen: onOpen,
              child: Container(
                height: 44,
                constraints: const BoxConstraints(minWidth: 44),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Center(widthFactor: 1, child: BrandLogo(b)),
              ),
            ),
        ],
      ),
    ),
  );
}

/// Marques en tuiles égales, trois par ligne : logo ou nom, puis le nombre d'articles (comme le site).
class BrandGrid extends StatelessWidget {
  const BrandGrid({super.key, required this.brands, required this.onOpen});

  final List<ShopBrand> brands;
  final ValueChanged<ShopBrand> onOpen;

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: 1.3,
    child: Column(
      spacing: 8,
      children: [
        for (var i = 0; i < brands.length; i += 3)
          Row(
            spacing: 8,
            children: [
              for (var k = i; k < i + 3; k++)
                Expanded(
                  child: k >= brands.length
                      ? const SizedBox.shrink()
                      : _BrandBox(
                          brand: brands[k],
                          onOpen: onOpen,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                            child: Column(
                              spacing: 4,
                              children: [
                                SizedBox(height: 26, child: Center(child: BrandLogo(brands[k], height: 24))),
                                Text(
                                  _articles(brands[k].count),
                                  maxLines: 1,
                                  style: const TextStyle(fontSize: 12, height: 1.25, color: MmColors.inkMuted),
                                ),
                              ],
                            ),
                          ),
                        ),
                ),
            ],
          ),
      ],
    ),
  );
}

String _articles(int n) => '$n article${n > 1 ? 's' : ''}';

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

/// Lien d'une annonce (lot 3) : ouvre les articles en promotion ou les nouveautés, puis laisse la place à l'accueil.
class DiscoverPage extends ConsumerStatefulWidget {
  const DiscoverPage({super.key, required this.view});

  final String view;

  @override
  ConsumerState<DiscoverPage> createState() => _DiscoverPageState();
}

class _DiscoverPageState extends ConsumerState<DiscoverPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      openArticles(
        context,
        ref,
        widget.view == 'promo' ? const ShopFilter(promoOnly: true) : const ShopFilter(sort: ShopSort.newest),
      );
    });
  }

  @override
  Widget build(BuildContext context) => const Scaffold(
    body: Center(child: CircularProgressIndicator(color: MmColors.primary)),
  );
}

AppBar _greenBar(String title, {PreferredSizeWidget? bottom}) => AppBar(
  title: Text(title, style: _headTitle),
  backgroundColor: MmColors.primary,
  surfaceTintColor: Colors.transparent,
  foregroundColor: MmColors.onPrimary,
  systemOverlayStyle: SystemUiOverlayStyle.light,
  bottom: bottom,
);

/// Toutes les boutiques, ouvertes par un lien (l'onglet Boutiques montre la même liste).
class ShopsPage extends StatelessWidget {
  const ShopsPage({super.key});

  static const route = '/boutiques';

  @override
  Widget build(BuildContext context) => const AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.dark,
    child: Scaffold(
      backgroundColor: MmColors.surfaceMuted,
      body: SafeArea(child: ShopsView(back: true)),
    ),
  );
}

/// Onglet Boutiques, concept B du design mixte (maquette KM-Boutiques, 27/12/2026) : en-tête blanc avec panier,
/// recherche, pastilles (toutes, vérifiées, villes), cartes à bandeau de couleur ; la liste s'allonge au défilement.
class ShopsView extends ConsumerStatefulWidget {
  const ShopsView({super.key, this.back = false});

  /// Flèche de retour (page ouverte par un lien).
  final bool back;

  @override
  ConsumerState<ShopsView> createState() => _ShopsViewState();
}

class _ShopsViewState extends ConsumerState<ShopsView> {
  static const _page = 10;
  String _query = '';
  String? _city;
  bool _verified = false;
  int _shown = _page;
  bool _more = false;

  void _filter(VoidCallback change) => setState(() {
    change();
    _shown = _page;
  });

  @override
  Widget build(BuildContext context) {
    final shops = ref.watch(shopsListProvider);
    final cities = {for (final s in shops.value ?? const <ShopCardInfo>[]) s.city}.where((c) => c.isNotEmpty).toList();
    final anyVerified = shops.value?.any((s) => s.verified) ?? false;
    return ColoredBox(
      color: MmColors.surfaceMuted,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: MmColors.tile,
            padding: EdgeInsets.fromLTRB(widget.back ? 4 : 16, 8, 8, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    if (widget.back)
                      IconButton(
                        tooltip: 'Retour',
                        icon: const Icon(Icons.arrow_back, color: MmColors.ink),
                        onPressed: () => context.pop(),
                      ),
                    const Expanded(
                      child: Text(
                        'Boutiques',
                        style: TextStyle(
                          fontFamily: MmFonts.heading,
                          fontSize: 21,
                          fontWeight: FontWeight.w700,
                          color: MmColors.ink,
                        ),
                      ),
                    ),
                    const CartButton(color: MmColors.ink, background: MmColors.surfaceMuted),
                  ],
                ),
                const SizedBox(height: 10),
                Padding(
                  padding: EdgeInsets.only(left: widget.back ? 12 : 0, right: 8),
                  child: SizedBox(
                    height: 48,
                    child: TextField(
                      key: const ValueKey('shops-search'),
                      onChanged: (v) => _filter(() => _query = v),
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        hintText: 'Rechercher une boutique',
                        filled: true,
                        fillColor: MmColors.surfaceMuted,
                        contentPadding: EdgeInsets.zero,
                        prefixIcon: const Icon(Icons.search, color: MmColors.inkMuted),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(999),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: EdgeInsets.only(left: widget.back ? 12 : 0),
                  child: Row(
                    spacing: 8,
                    children: [
                      _Pill(
                        label: 'Toutes',
                        on: _city == null && !_verified,
                        onTap: () => _filter(() {
                          _city = null;
                          _verified = false;
                        }),
                      ),
                      if (anyVerified)
                        _Pill(label: 'Vérifiées', on: _verified, onTap: () => _filter(() => _verified = !_verified)),
                      for (final c in cities)
                        _Pill(label: c, on: _city == c, onTap: () => _filter(() => _city = _city == c ? null : c)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: switch (shops) {
              AsyncValue(value: final list?) => RefreshIndicator(
                color: MmColors.primary,
                onRefresh: () => ref.refresh(shopsListProvider.future).then((_) {}, onError: (_) {}),
                child: NotificationListener<ScrollNotification>(
                  onNotification: (n) {
                    if (n.metrics.extentAfter < 500 && _more) setState(() => _shown += _page);
                    return false;
                  },
                  child: ListView(padding: const EdgeInsets.fromLTRB(12, 4, 12, 24), children: _content(list)),
                ),
              ),
              AsyncError(:final error) => MmErrorState(
                message: mmErrorMessage(error, 'Boutiques indisponibles.'),
                offline: mmIsOffline(error),
                onRetry: () => ref.invalidate(shopsListProvider),
              ),
              _ => const MmListSkeleton(rows: 4),
            },
          ),
        ],
      ),
    );
  }

  List<Widget> _content(List<ShopCardInfo> list) {
    final q = foldText(_query);
    final shown = [
      for (final s in list)
        if ((_city == null || s.city == _city) &&
            (!_verified || s.verified) &&
            (q.isEmpty || foldText(s.name).contains(q)))
          s,
    ];
    _more = shown.length > _shown;
    final canOpen =
        ref.watch(myShopProvider).value == null && (ref.watch(marketplaceInfoProvider).value?.openEnabled ?? false);
    return [
      if (shown.isEmpty)
        MmEmptyState(
          icon: Icons.storefront_outlined,
          title: list.isEmpty ? 'Les premières boutiques arrivent' : 'Aucune boutique trouvée',
        ),
      for (final s in shown.take(_shown)) _ShopCard(s),
      if (_more)
        const Padding(
          key: ValueKey('shops-more'),
          padding: EdgeInsets.symmetric(vertical: 18),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: 10,
            children: [
              SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2, color: MmColors.primary)),
              Flexible(
                child: Text('Chargement de la suite…', style: TextStyle(color: MmColors.inkMuted)),
              ),
            ],
          ),
        )
      else if (canOpen)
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

/// Pastille de l'onglet Boutiques : vert foncé quand elle est choisie.
class _Pill extends StatelessWidget {
  const _Pill({required this.label, required this.on, required this.onTap});

  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: on,
    button: true,
    child: Material(
      color: on ? MmColors.primary : MmColors.tile,
      shape: StadiumBorder(side: BorderSide(color: on ? MmColors.primary : MmColors.border)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Container(
          height: 38,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(fontWeight: FontWeight.w600, color: on ? MmColors.onPrimary : MmColors.ink),
          ),
        ),
      ),
    ),
  );
}

/// Couleurs des bandeaux des cartes de boutique : foncées, pour garder le logo lisible.
const _bands = [
  Color(0xFF306E35),
  Color(0xFF8B4A12),
  Color(0xFF1E3A8A),
  Color(0xFF7C2D12),
  Color(0xFF115E59),
  Color(0xFF6B21A8),
];

/// Carte de boutique, concept B : bandeau de couleur, logo à cheval, nom, badge, ville, note, articles et aperçu.
class _ShopCard extends StatelessWidget {
  const _ShopCard(this.shop);

  final ShopCardInfo shop;

  @override
  Widget build(BuildContext context) {
    final s = shop;
    final band = _bands[s.id.codeUnits.fold<int>(0, (a, b) => a + b) % _bands.length];
    final detail = [
      if (s.city.isNotEmpty) s.city,
      if (s.reviews > 0 && s.rating != null) '★ ${s.rating!.toStringAsFixed(1).replaceAll('.', ',')}',
      '${s.products} article${s.products > 1 ? 's' : ''}',
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Material(
        color: MmColors.tile,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('shop-${s.id}'),
          onTap: () => context.push(PublicShopPage.routeFor(s.id)),
          onLongPress: () => showPeek(context, PeekType.shop, s.id),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 92,
                child: Stack(
                  children: [
                    Positioned(left: 0, right: 0, top: 0, height: 66, child: ColoredBox(color: band)),
                    Positioned(
                      left: 14,
                      top: 34,
                      child: Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(color: MmColors.tile, borderRadius: BorderRadius.circular(15)),
                        child: ShopLogo(name: s.name, path: s.logoPath, size: 52),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            s.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: MmColors.ink),
                          ),
                        ),
                        if (s.verified)
                          Container(
                            margin: const EdgeInsets.only(left: 8),
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: MmColors.iconTint,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              spacing: 4,
                              children: [
                                VerifiedMark(label: false),
                                Text(
                                  'Vérifiée',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: MmColors.primary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13.5, color: MmColors.inkMuted),
                    ),
                    if (s.thumbs.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Row(
                        spacing: 8,
                        children: [
                          for (final t in s.thumbs.take(4))
                            ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: ColoredBox(
                                color: MmColors.surfaceMuted,
                                child: SizedBox.square(
                                  dimension: 58,
                                  child: CatalogImage(path: t, decodeWidth: 180, fit: BoxFit.cover),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Toutes les marques en vente : mêmes tuiles que l'accueil.
class BrandsPage extends ConsumerStatefulWidget {
  const BrandsPage({super.key});

  static const route = '/marques';

  @override
  ConsumerState<BrandsPage> createState() => _BrandsPageState();
}

class _BrandsPageState extends ConsumerState<BrandsPage> {
  String _text = '';

  /// Lettre choisie ; null = toutes.
  String? _letter;

  @override
  Widget build(BuildContext context) {
    final brands = ref.watch(shopCatalogProvider).value?.brands();
    return Scaffold(
      backgroundColor: MmColors.surfaceMuted,
      appBar: _greenBar('Marques'),
      body: brands == null
          ? const MmListSkeleton(rows: 4)
          : brands.isEmpty
          ? const MmEmptyState(icon: Icons.sell_outlined, title: 'Les premières marques arrivent')
          : _list(context, brands),
    );
  }

  Widget _list(BuildContext context, List<ShopBrand> brands) {
    void open(ShopBrand b) => openArticles(context, ref, ShopFilter(brand: b.name));
    final search = foldText(_text);
    final found = [
      for (final b in brands)
        if (foldText(b.name).contains(search)) b,
    ]..sort((a, b) => foldText(a.name).compareTo(foldText(b.name)));
    final groups = <String, List<ShopBrand>>{};
    for (final b in found) {
      groups.putIfAbsent(brandLetter(b.name), () => []).add(b);
    }
    final letter = groups.containsKey(_letter) ? _letter : null;
    return ListView(
      padding: EdgeInsets.fromLTRB(12, 14, 12, 24 + MediaQuery.paddingOf(context).bottom),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
        TextField(
          key: const ValueKey('brands-search'),
          onChanged: (v) => setState(() {
            _text = v;
            _letter = null;
          }),
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(
            hintText: 'Chercher une marque',
            prefixIcon: Icon(Icons.search),
            filled: true,
            fillColor: MmColors.tile,
          ),
        ),
        if (search.isEmpty)
          _BrandBlock(
            icon: Icons.trending_up,
            title: 'Marques populaires',
            child: BrandGrid(brands: popularBrands(brands), onOpen: open),
          ),
        _BrandBlock(
          icon: Icons.sell_outlined,
          title: 'De A à Z',
          child: found.isEmpty
              ? const Text('Aucune marque ne correspond.', style: TextStyle(color: MmColors.inkMuted))
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final l in [null, ...groups.keys])
                          _LetterButton(label: l ?? 'Tout', on: l == letter, onTap: () => setState(() => _letter = l)),
                      ],
                    ),
                    for (final MapEntry(key: l, value: list) in groups.entries)
                      if (letter == null || l == letter) ...[
                        Container(
                          margin: const EdgeInsets.only(top: 14),
                          padding: const EdgeInsets.only(bottom: 2),
                          decoration: const BoxDecoration(
                            border: Border(bottom: BorderSide(color: Color(0xFFE1EFE3), width: 2)),
                          ),
                          child: Semantics(
                            header: true,
                            child: Text(
                              l,
                              style: const TextStyle(
                                fontFamily: MmFonts.heading,
                                fontWeight: FontWeight.w700,
                                fontSize: 17,
                                color: MmColors.primary,
                              ),
                            ),
                          ),
                        ),
                        for (final b in list)
                          InkWell(
                            key: ValueKey('brand-row-${b.name}'),
                            onTap: () => open(b),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 44),
                              child: Row(
                                spacing: 12,
                                children: [
                                  Expanded(
                                    child: Text(b.name, style: const TextStyle(fontSize: 15, color: MmColors.ink)),
                                  ),
                                  Text(
                                    '${b.count}',
                                    semanticsLabel: _articles(b.count),
                                    style: const TextStyle(color: MmColors.inkMuted),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                  ],
                ),
        ),
      ],
    );
  }
}

/// Bloc blanc de la page Marques : icône verte, titre, contenu.
class _BrandBlock extends StatelessWidget {
  const _BrandBlock({required this.icon, required this.title, required this.child});

  final IconData icon;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(top: 12),
    child: Material(
      color: MmColors.tile,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              spacing: 10,
              children: [
                Icon(icon, color: MmColors.primary, size: 22),
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontFamily: MmFonts.heading,
                        fontWeight: FontWeight.w600,
                        fontSize: 17,
                        color: MmColors.ink,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    ),
  );
}

/// Bouton d'une lettre : vert quand elle est choisie.
class _LetterButton extends StatelessWidget {
  const _LetterButton({required this.label, required this.on, required this.onTap});

  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: on,
    child: Material(
      color: on ? MmColors.primary : MmColors.tile,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: on ? MmColors.primary : MmColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey('letter-$label'),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: Text(
              label,
              style: TextStyle(fontWeight: FontWeight.w700, color: on ? MmColors.onPrimary : MmColors.ink),
            ),
          ),
        ),
      ),
    ),
  );
}

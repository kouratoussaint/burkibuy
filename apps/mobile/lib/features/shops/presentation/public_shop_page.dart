import 'dart:async';

import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/format/date_time.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../../design_system/tokens.g.dart';
import '../../catalog/data/catalog_repository.dart' show CatalogFailure;
import '../../catalog/domain/shop_models.dart';
import '../../catalog/presentation/shop/product_page.dart';
import '../../catalog/presentation/shop/product_share.dart';
import '../../catalog/presentation/shop/shop_providers.dart';
import '../../catalog/presentation/shop/shop_widgets.dart' show CatalogImage, ProductGrid;
import '../../reviews/data/reviews_repository.dart';
import '../../reviews/presentation/review_widgets.dart';
import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../banners/banner_design.dart';
import '../shop_options.dart';
import '../shops.dart';
import 'report_page.dart';
import 'shop_widgets.dart';

/// Boutique vue par le client, épurée (maquettes B5, B97) : bannière, en-tête court, catégories principales sur une
/// ligne, articles tout de suite. Le reste (description, avis, partage, question, signalement) est dans la fiche
/// « Informations », ouverte en touchant l'en-tête.
class PublicShopPage extends ConsumerStatefulWidget {
  const PublicShopPage({super.key, required this.shopId});

  static const route = '/boutique/:id';
  static String routeFor(String id) => '/boutique/$id';

  final String shopId;

  @override
  ConsumerState<PublicShopPage> createState() => _PublicShopPageState();
}

/// Onglet « Promotions », à côté des catégories.
const _promo = 'promo';

class _PublicShopPageState extends ConsumerState<PublicShopPage> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  final _head = GlobalKey();

  /// Catégorie principale, « promo », ou null : tout.
  String? _group;

  /// Type dans la catégorie principale ; null : tous.
  String? _type;
  ShopSort _sort = ShopSort.newest;

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _pick(String? group, [String? type]) {
    setState(() {
      _group = group;
      _type = type;
      if (group != null) _search.clear();
    });
    // Descendu dans la liste : on revient au premier article, sous les catégories restées en haut.
    final box = _head.currentContext?.findRenderObject();
    if (box == null || !_scroll.hasClients) return;
    final top = RenderAbstractViewport.of(box).getOffsetToReveal(box, 0).offset + (box.paintBounds.height);
    if (_scroll.offset > top) _scroll.jumpTo(top);
  }

  @override
  Widget build(BuildContext context) {
    final seller = ref.watch(shopSellerProvider(widget.shopId));
    final catalog = ref.watch(shopCatalogProvider).value;
    // Hors connexion : la boutique connue par ses articles déjà chargés.
    final known = catalog?.products.where((p) => p.seller?.id == widget.shopId).firstOrNull?.seller;
    final shop = seller.hasValue ? seller.value : known;
    return Scaffold(
      backgroundColor: MmColors.surfaceMuted,
      appBar: AppBar(
        backgroundColor: MmColors.tile,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        titleSpacing: 0,
        title: shop == null
            ? const Text('Boutique')
            : Padding(
                padding: EdgeInsets.only(left: Navigator.of(context).canPop() ? 0 : 16, right: 16),
                child: _SearchField(controller: _search, shop: shop.name, onChanged: (_) => _pick(null)),
              ),
      ),
      body: shop != null
          ? _content(context, shop, catalog)
          : seller.isLoading
          ? const MmListSkeleton(rows: 4)
          : seller.hasError
          ? MmErrorState(
              message: seller.error is CatalogFailure
                  ? (seller.error! as CatalogFailure).message
                  : 'Chargement impossible.',
              onRetry: () => ref.invalidate(shopSellerProvider(widget.shopId)),
            )
          : const MmEmptyState(
              icon: Icons.storefront_outlined,
              title: 'Boutique indisponible',
              message: 'Elle est fermée ou suspendue pour le moment.',
            ),
    );
  }

  Widget _content(BuildContext context, ShopSeller shop, ShopCatalog? catalog) {
    final page = ref.watch(shopPageProvider(shop.id)).value;
    final now = DateTime.now();
    final own = ShopCatalog(
      categories: catalog?.categories ?? const [],
      fetchedAt: catalog?.fetchedAt ?? now,
      products: [
        for (final p in catalog?.products ?? const <ShopProduct>[])
          if (p.seller?.id == shop.id && p.hasPrice) p,
      ],
    );
    final groups = shopGroups(own);
    final promos = own.products.where((p) => p.onPromo(now)).length;
    final tabs = [
      (id: null, name: 'Tout', count: own.products.length),
      if (promos > 0) (id: _promo, name: 'Promotions', count: promos),
      for (final g in groups) (id: g.root.id, name: g.root.name, count: g.count),
    ];
    // Une seule catégorie principale : ses types directement.
    final group = groups.length == 1 ? groups.first : groups.where((g) => g.root.id == _group).firstOrNull;
    final types = group == null || group.types.length < 2 || _group == _promo
        ? const <(ShopCategory, int)>[]
        : group.types;
    final showTabs = groups.length > 1 || promos > 0;
    final shown = ShopFilter(
      query: _search.text,
      categoryId: _type ?? (_group == _promo ? null : _group),
      promoOnly: _group == _promo,
      sort: _sort,
    ).apply(own, now: now, popularity: ref.watch(salesCountsProvider).value);
    void openBanner(BannerDesign d) {
      switch (d.link) {
        case 'promo' when promos > 0:
          _pick(_promo);
        case 'newest':
          setState(() => _sort = ShopSort.newest);
          _pick(null);
        case 'product' when d.productIds.isNotEmpty:
          context.push(ProductPage.routeFor(d.productIds.first));
      }
    }

    final list = CustomScrollView(
      controller: _scroll,
      slivers: [
        SliverToBoxAdapter(
          child: _Head(
            key: _head,
            shop: shop,
            page: page,
            onBanner: openBanner,
            onTap: () => showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              useSafeArea: true,
              backgroundColor: MmColors.tile,
              builder: (_) => _InfoSheet(shop: shop, page: page, parent: context),
            ),
          ),
        ),
        if (showTabs || types.isNotEmpty)
          SliverPersistentHeader(
            pinned: true,
            delegate: _BarDelegate(
              height: (showTabs ? 50.0 : 0) + (types.isEmpty ? 0 : 56),
              child: Column(
                children: [
                  if (showTabs)
                    _Tabs(
                      tabs: tabs,
                      selected: _group,
                      onPick: _pick,
                      onAll: () async {
                        final picked = await _pickCategory(context, shop.name, tabs, _group);
                        if (picked != null) _pick(picked.id);
                      },
                    ),
                  if (types.isNotEmpty)
                    _Types(
                      total: group!.count,
                      types: types,
                      selected: _type,
                      onPick: (id) => _pick(groups.length == 1 ? null : group.root.id, id),
                    ),
                ],
              ),
            ),
          ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 0, 4, 0),
          sliver: SliverToBoxAdapter(
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${shown.length} article${shown.length > 1 ? 's' : ''}',
                    style: const TextStyle(color: MmColors.inkMuted),
                  ),
                ),
                PopupMenuButton<ShopSort>(
                  key: const ValueKey('shop-sort'),
                  tooltip: 'Trier',
                  initialValue: _sort,
                  onSelected: (s) => setState(() => _sort = s),
                  itemBuilder: (_) => [
                    for (final s in ShopSort.values)
                      if (s != ShopSort.relevance) PopupMenuItem(value: s, child: Text(s.label)),
                  ],
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_sort.label, style: const TextStyle(fontWeight: FontWeight.w600)),
                        const Icon(Icons.keyboard_arrow_down, size: 20),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (catalog != null && shown.isEmpty)
          SliverToBoxAdapter(
            child: MmEmptyState(
              icon: Icons.shopping_bag_outlined,
              title: own.products.isEmpty ? 'Pas encore d’article en vente' : 'Aucun article trouvé',
            ),
          ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
          sliver: ProductGrid(products: shown, onOpen: (p) => context.push(ProductPage.routeFor(p.id))),
        ),
      ],
    );
    if (!shop.paused) return list;
    return Column(
      children: [
        Expanded(child: list),
        ReopeningBar(shopId: shop.id, alerted: page?.alerted ?? false),
      ],
    );
  }
}

/// Catégories d'une boutique : principales, dans l'ordre du catalogue, et leurs types qui ont un article.
List<({ShopCategory root, int count, List<(ShopCategory, int)> types})> shopGroups(ShopCatalog c) {
  final roots = <String, ShopCategory>{};
  final counts = <String, Map<String, int>>{};
  for (final p in c.products) {
    final type = c.categoryById(p.categoryId);
    if (type == null) continue;
    var root = type;
    for (var up = c.categoryById(root.parentId), n = 0; up != null && n < 5; up = c.categoryById(root.parentId), n++) {
      root = up;
    }
    roots[root.id] = root;
    counts.putIfAbsent(root.id, () => {}).update(type.id, (n) => n + 1, ifAbsent: () => 1);
  }
  int order(ShopCategory a, ShopCategory b) =>
      a.position != b.position ? a.position.compareTo(b.position) : a.name.compareTo(b.name);
  return [
    for (final r in roots.values.toList()..sort(order))
      (
        root: r,
        count: counts[r.id]!.values.fold(0, (a, b) => a + b),
        types: [for (final e in counts[r.id]!.entries) (c.categoryById(e.key)!, e.value)]
          ..sort((a, b) => a.$2 != b.$2 ? b.$2.compareTo(a.$2) : order(a.$1, b.$1)),
      ),
  ];
}

typedef _Tab = ({String? id, String name, int count});

class _SearchField extends StatelessWidget {
  const _SearchField({required this.controller, required this.shop, required this.onChanged});

  final TextEditingController controller;
  final String shop;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    OutlineInputBorder border(Color c) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(24),
      borderSide: BorderSide(color: c, width: 1.5),
    );
    return TextField(
      key: const ValueKey('shop-search'),
      controller: controller,
      onChanged: onChanged,
      textInputAction: TextInputAction.search,
      style: const TextStyle(fontSize: 14.5),
      decoration: InputDecoration(
        hintText: 'Chercher dans $shop',
        hintMaxLines: 1,
        isDense: true,
        filled: true,
        fillColor: MmColors.surfaceMuted,
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
        prefixIcon: const Icon(Icons.search, size: 22, color: MmColors.inkMuted),
        suffixIcon: controller.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Effacer',
                icon: const Icon(Icons.close, size: 20),
                onPressed: () {
                  controller.clear();
                  onChanged('');
                },
              ),
        enabledBorder: border(Colors.transparent),
        focusedBorder: border(MmColors.primary),
      ),
    );
  }
}

/// Bannière, logo, nom, note, ville, puis livraison, retrait et retour sur une ligne.
class _Head extends ConsumerWidget {
  const _Head({super.key, required this.shop, required this.page, required this.onTap, required this.onBanner});

  final ValueChanged<BannerDesign> onBanner;

  final ShopSeller shop;
  final ShopPageInfo? page;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final display = shopDisplay(ref);
    final p = page;
    return Material(
      color: MmColors.tile,
      child: InkWell(
        key: const ValueKey('shop-info'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              if (p?.design case final d?)
                DesignBanner(d, onTap: (d.link ?? 'none') == 'none' ? null : () => onBanner(d))
              else if (p?.banner case final path?)
                ShopBanner(path: path, shop: shop.name),
              Row(
                children: [
                  ShopLogo(name: shop.name, path: shop.logoPath, size: 56),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _Name(shop: shop, size: 19),
                        Wrap(
                          spacing: 5,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (p != null && p.reviews > 0) ...[
                              const Icon(Icons.star, size: 16, color: reviewStarColor),
                              Text(
                                formatAverage(p.rating ?? 0),
                                key: const ValueKey('shop-rating'),
                                style: const TextStyle(fontWeight: FontWeight.w700),
                              ),
                              Text('(${p.reviews} avis),', style: const TextStyle(color: MmColors.inkMuted)),
                            ],
                            Text(shop.city, style: const TextStyle(color: MmColors.inkMuted)),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right, color: MmColors.inkMuted, semanticLabel: 'Informations'),
                ],
              ),
              Wrap(
                spacing: 14,
                runSpacing: 6,
                children: [
                  const _Fact(Icons.local_shipping_outlined, 'Livraison'),
                  if (shop.pickup)
                    _Fact(
                      Icons.location_on_outlined,
                      // Un quartier long reste dans la fiche.
                      (shop.district?.length ?? 99) <= 14 ? 'Retrait ${shop.district}' : 'Retrait possible',
                    ),
                  if (display.returnsEnabled)
                    _Fact(Icons.assignment_return_outlined, 'Retour ${shop.returnDays ?? display.returnDays} jours'),
                ],
              ),
              if (shop.paused) PauseNotice(shop: shop),
            ],
          ),
        ),
      ),
    );
  }
}

class _Name extends StatelessWidget {
  const _Name({required this.shop, required this.size});

  final ShopSeller shop;
  final double size;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Flexible(
        child: Text(
          shop.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontFamily: MmFonts.heading, fontSize: size, fontWeight: FontWeight.w700),
        ),
      ),
      if (shop.verified) ...[
        const SizedBox(width: 6),
        const Icon(Icons.verified, size: 20, color: MmColors.primary, semanticLabel: 'Boutique vérifiée'),
      ],
    ],
  );
}

class _Fact extends StatelessWidget {
  const _Fact(this.icon, this.text);

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 17, color: MmColors.primary),
      const SizedBox(width: 5),
      Flexible(child: Text(text, style: const TextStyle(fontSize: 12.5))),
    ],
  );
}

class _BarDelegate extends SliverPersistentHeaderDelegate {
  const _BarDelegate({required this.height, required this.child});

  final double height;
  final Widget child;

  @override
  double get minExtent => height;
  @override
  double get maxExtent => height;

  // Hauteur fixe pour rester en haut : le texte ne grossit pas au-delà de ce qui tient sur la ligne.
  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) =>
      MediaQuery.withClampedTextScaling(maxScaleFactor: 1.3, child: SizedBox.expand(child: child));

  @override
  bool shouldRebuild(_BarDelegate old) => true;
}

class _Tabs extends StatefulWidget {
  const _Tabs({required this.tabs, required this.selected, required this.onPick, required this.onAll});

  final List<_Tab> tabs;
  final String? selected;
  final ValueChanged<String?> onPick;
  final VoidCallback onAll;

  @override
  State<_Tabs> createState() => _TabsState();
}

class _TabsState extends State<_Tabs> {
  final _current = GlobalKey();

  @override
  void didUpdateWidget(_Tabs old) {
    super.didUpdateWidget(old);
    if (old.selected == widget.selected) return;
    // Choisie dans la liste complète : l'onglet vient à l'écran.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _current.currentContext;
      final tab = c?.findRenderObject();
      // Seulement cette ligne : la page, elle, ne bouge pas.
      if (tab != null) {
        Scrollable.of(c!).position.ensureVisible(tab, alignment: .3, duration: MmMotion.transition).ignore();
      }
    });
  }

  @override
  Widget build(BuildContext context) => Container(
    height: 50,
    decoration: const BoxDecoration(
      color: MmColors.tile,
      border: Border(bottom: BorderSide(color: MmColors.border)),
    ),
    child: Row(
      children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              children: [
                for (final t in widget.tabs)
                  Semantics(
                    key: t.id == widget.selected ? _current : null,
                    selected: t.id == widget.selected,
                    button: true,
                    child: InkWell(
                      key: ValueKey('shop-cat-${t.id ?? 'all'}'),
                      onTap: () => widget.onPick(t.id),
                      child: Container(
                        height: 49,
                        margin: const EdgeInsets.symmetric(horizontal: 10),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          border: Border(
                            top: const BorderSide(color: Colors.transparent, width: 3),
                            bottom: BorderSide(
                              color: t.id == widget.selected ? MmColors.primary : Colors.transparent,
                              width: 3,
                            ),
                          ),
                        ),
                        child: Text(
                          t.name,
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: t.id == widget.selected ? FontWeight.w700 : FontWeight.w500,
                            color: t.id == widget.selected ? MmColors.primary : MmColors.ink,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (widget.tabs.length > 3)
          DecoratedBox(
            decoration: const BoxDecoration(
              border: Border(left: BorderSide(color: MmColors.border)),
            ),
            child: IconButton(
              key: const ValueKey('shop-categories'),
              tooltip: 'Toutes les catégories',
              icon: const Icon(Icons.menu, color: MmColors.ink),
              onPressed: widget.onAll,
            ),
          ),
      ],
    ),
  );
}

class _Types extends StatelessWidget {
  const _Types({required this.total, required this.types, required this.selected, required this.onPick});

  final int total;
  final List<(ShopCategory, int)> types;
  final String? selected;
  final ValueChanged<String?> onPick;

  @override
  Widget build(BuildContext context) {
    Widget chip(String? id, String label) => ChoiceChip(
      key: ValueKey('shop-type-${id ?? 'all'}'),
      label: Text(label),
      selected: selected == id,
      onSelected: (_) => onPick(id),
    );
    return Container(
      height: 56,
      color: MmColors.surfaceMuted,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          for (final w in [chip(null, 'Tous $total'), for (final (c, n) in types) chip(c.id, '${c.name} $n')])
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Center(child: w),
            ),
        ],
      ),
    );
  }
}

Future<_Tab?> _pickCategory(BuildContext context, String shop, List<_Tab> tabs, String? selected) =>
    showModalBottomSheet<_Tab>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: MmColors.tile,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _SheetTitle('Catégories de $shop'),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                padding: const EdgeInsets.only(bottom: 8),
                itemCount: tabs.length,
                separatorBuilder: (_, _) => const Divider(height: 1, indent: 16, endIndent: 16, color: MmColors.border),
                itemBuilder: (_, i) {
                  final t = tabs[i];
                  final on = t.id == selected;
                  return ListTile(
                    key: ValueKey('pick-cat-${t.id ?? 'all'}'),
                    dense: true,
                    selected: on,
                    selectedColor: MmColors.primary,
                    title: Text(
                      t.name,
                      style: TextStyle(fontSize: 15, fontWeight: on ? FontWeight.w700 : FontWeight.w500),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 10,
                      children: [
                        if (on) const Icon(Icons.check, size: 20, color: MmColors.primary),
                        Text('${t.count}', style: const TextStyle(fontSize: 14, color: MmColors.inkMuted)),
                      ],
                    ),
                    onTap: () => Navigator.pop(c, t),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );

class _SheetTitle extends StatelessWidget {
  const _SheetTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 10, 4, 0),
    child: Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(fontFamily: MmFonts.heading, fontSize: 17, fontWeight: FontWeight.w700),
          ),
        ),
        IconButton(tooltip: 'Fermer', icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
      ],
    ),
  );
}

/// Fiche « Informations » : tout ce qui n'aide pas à choisir un article.
class _InfoSheet extends ConsumerWidget {
  const _InfoSheet({required this.shop, required this.page, required this.parent});

  final ShopSeller shop;
  final ShopPageInfo? page;

  /// Page boutique : les pages suivantes s'ouvrent au-dessus d'elle, une fois la fiche fermée.
  final BuildContext parent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final display = shopDisplay(ref);
    final info = ref.watch(marketplaceInfoProvider).value;
    final mine = ref.watch(myShopProvider).value?.id == shop.id;
    final p = page;
    Widget line(IconData icon, String title, String text) => ListTile(
      dense: true,
      leading: Icon(icon, color: MmColors.primary),
      title: Text(title, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
      subtitle: Text(text, style: const TextStyle(fontSize: 13.5, color: MmColors.inkMuted)),
    );
    Widget action(String key, IconData icon, String title, VoidCallback onTap, {String? value, Color? color}) =>
        DecoratedBox(
          decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: MmColors.border)),
          ),
          child: ListTile(
            key: ValueKey(key),
            leading: Icon(icon, color: color ?? MmColors.ink),
            title: Text(title, style: const TextStyle(fontSize: 15)),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (value != null) Text(value, style: const TextStyle(fontSize: 14, color: MmColors.inkMuted)),
                const Icon(Icons.chevron_right, color: MmColors.inkMuted),
              ],
            ),
            onTap: () {
              Navigator.pop(context);
              onTap();
            },
          ),
        );
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _SheetTitle('Informations'),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Row(
                children: [
                  ShopLogo(name: shop.name, path: shop.logoPath, size: 56),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _Name(shop: shop, size: 17),
                        Text(
                          shop.verified ? 'Boutique vérifiée' : shop.city,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: shop.verified ? FontWeight.w600 : null,
                            color: shop.verified ? MmColors.primary : MmColors.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (shop.description case final d? when d.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                child: Text(d, style: const TextStyle(height: 1.4)),
              ),
            if (Opening.fromJson(shop.opening) case final o?)
              line(Icons.schedule_rounded, o.state(DateTime.now(), closedDaysFrom(shop.closedDays)).label, o.summary),
            line(Icons.local_shipping_outlined, 'Livraison', 'Dans les villes desservies par BurkiBuy'),
            if (shop.pickup) line(Icons.location_on_outlined, 'Retrait', 'Possible à ${shop.place}'),
            if (display.returnsEnabled)
              line(
                Icons.assignment_return_outlined,
                'Retours',
                'Acceptés pendant ${shop.returnDays ?? display.returnDays} jours',
              ),
            const SizedBox(height: 6),
            if (p != null && p.reviewItems.isNotEmpty)
              action(
                'shop-reviews',
                Icons.star,
                'Avis des clients',
                () => _showReviews(parent, p),
                value: '${formatAverage(p.rating ?? 0)} (${p.reviews})',
                color: reviewStarColor,
              ),
            action(
              'share-shop',
              Icons.share_outlined,
              'Partager la boutique',
              () => unawaited(
                ref.read(productSharerProvider)(
                  subject: shop.name,
                  text:
                      '${shop.name} sur BurkiBuy : ${shop.slug == null ? shopLink(shop.id) : shopShortLink(shop.slug!)}',
                ),
              ),
            ),
            action(
              'ask-burkibuy',
              Icons.chat_outlined,
              'Une question ? Écrire à BurkiBuy',
              () =>
                  writeToBurkiBuy(parent, ref, 'Bonjour BurkiBuy, j’ai une question sur la boutique « ${shop.name} ».'),
            ),
            if (!shop.isPlatform && !mine && (info?.reportsEnabled ?? true))
              action(
                'report-shop',
                Icons.outlined_flag,
                'Signaler cette boutique',
                () => openReport(parent, ref, shop.id),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

void _showReviews(BuildContext context, ShopPageInfo page) => unawaited(
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: MmColors.tile,
    builder: (_) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _SheetTitle('Avis des clients, ${formatAverage(page.rating ?? 0)} sur 5'),
          Flexible(
            child: ListView.separated(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              itemCount: page.reviewItems.length,
              separatorBuilder: (_, _) => const Divider(height: 24, color: MmColors.border),
              itemBuilder: (_, i) => _Review(page.reviewItems[i]),
            ),
          ),
        ],
      ),
    ),
  ),
);

class _Review extends StatelessWidget {
  const _Review(this.item);

  final ({ReviewItem review, String product}) item;

  @override
  Widget build(BuildContext context) {
    final r = item.review;
    const muted = TextStyle(fontSize: 13, color: MmColors.inkMuted);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [
        Row(
          spacing: 10,
          children: [
            ReviewAvatar(review: r),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(r.author, style: const TextStyle(fontWeight: FontWeight.w600)),
                  Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      RatingStars(rating: r.rating.toDouble(), size: 14),
                      Text(mmDateTime(r.createdAt), style: muted),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        if (r.comment != null) Text(r.comment!),
        Text(item.product, style: muted),
        if (r.reply != null) Text('Réponse de ${r.replyBy ?? 'BurkiBuy'} : ${r.reply}', style: muted),
      ],
    );
  }
}

/// Bannière d'une boutique, trois fois plus large que haute.
class ShopBanner extends StatelessWidget {
  const ShopBanner({super.key, required this.path, required this.shop});

  final String path;
  final String shop;

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: 3,
    child: DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        border: Border.all(color: MmColors.border),
        borderRadius: BorderRadius.circular(MmRadius.lg),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(MmRadius.lg),
        child: Semantics(
          image: true,
          label: 'Bannière de $shop',
          child: CatalogImage(path: path, decodeWidth: 1200),
        ),
      ),
    ),
  );
}

/// « En pause jusqu'au… » et le message de la boutique (maquette L4-8).
class PauseNotice extends StatelessWidget {
  const PauseNotice({super.key, required this.shop});

  final ShopSeller shop;

  @override
  Widget build(BuildContext context) => Container(
    key: const ValueKey('shop-paused'),
    width: double.infinity,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(color: MmPillKind.warn.background, borderRadius: BorderRadius.circular(MmRadius.lg)),
    child: Row(
      spacing: 12,
      children: [
        Icon(Icons.pause_rounded, color: MmPillKind.warn.foreground),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'En pause jusqu’au ${mmDateTime(shop.pausedUntil!)}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              if (shop.pauseMessage != null) Text(shop.pauseMessage!),
            ],
          ),
        ),
      ],
    ),
  );
}

/// « Me prévenir à la réouverture ».
class ReopeningBar extends ConsumerStatefulWidget {
  const ReopeningBar({super.key, required this.shopId, required this.alerted});

  final String shopId;
  final bool alerted;

  @override
  ConsumerState<ReopeningBar> createState() => _ReopeningBarState();
}

class _ReopeningBarState extends ConsumerState<ReopeningBar> {
  bool _done = false;
  bool _busy = false;

  Future<void> _ask() async {
    if (ref.read(isGuestProvider)) {
      MmToast.show(context, 'Connectez-vous pour être prévenu.', kind: MmBannerKind.info);
      return;
    }
    setState(() => _busy = true);
    try {
      await ref.read(shopOptionsRepositoryProvider).alertReopening(widget.shopId);
      if (mounted) setState(() => _done = true);
    } catch (e) {
      if (mounted) MmToast.show(context, mmErrorMessage(e, 'Action impossible.'), kind: MmBannerKind.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final done = _done || widget.alerted;
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        decoration: const BoxDecoration(
          color: MmColors.tile,
          border: Border(top: BorderSide(color: MmColors.border)),
        ),
        child: MmButton(
          key: const ValueKey('alert-reopening'),
          label: done ? 'Vous serez prévenu' : 'Me prévenir à la réouverture',
          icon: done ? Icons.check : Icons.notifications_none_rounded,
          variant: MmButtonVariant.secondary,
          loading: _busy,
          onPressed: done ? null : _ask,
        ),
      ),
    );
  }
}

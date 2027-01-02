import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/design_system/components/mm_toast.dart';
import 'package:burkibuy/design_system/components/mm_v2.dart';
import 'package:burkibuy/design_system/theme.dart';
import 'package:burkibuy/features/cart/data/cart_repository.dart';
import 'package:burkibuy/features/cart/presentation/cart_page.dart';
import 'package:burkibuy/features/orders/presentation/checkout_page.dart';
import 'package:burkibuy/features/catalog/data/catalog_repository.dart';
import 'package:burkibuy/features/catalog/data/shop_repository.dart';
import 'package:burkibuy/features/catalog/domain/shop_models.dart';
import 'package:burkibuy/features/catalog/presentation/shop/home_tab.dart';
import 'package:burkibuy/features/catalog/domain/shop_display.dart';
import 'package:burkibuy/features/catalog/presentation/shop/market_pages.dart';
import 'package:burkibuy/features/catalog/presentation/shop/product_page.dart';
import 'package:burkibuy/features/catalog/presentation/shop/product_share.dart';
import 'package:burkibuy/features/catalog/presentation/shop/shop_providers.dart';
import 'package:burkibuy/features/catalog/presentation/shop/shop_tab.dart';
import 'package:burkibuy/features/catalog/presentation/shop/shop_widgets.dart';
import 'package:burkibuy/core/supabase/providers.dart' show myPermissionsProvider;
import 'package:burkibuy/features/reviews/presentation/review_widgets.dart';
import 'package:burkibuy/features/shops/shops.dart';

import 'shop_test_data.dart';

class _MockShop extends Mock implements ShopRepository {}

class _MockCart extends Mock implements CartRepository {}

/// Texte affiché, espaces insécables et pastilles (remise avant le nom) ramenés à du texte simple.
String _shown(Text t) => (t.data ?? t.textSpan?.toPlainText() ?? '')
    .replaceAll('\uFFFC', '')
    .replaceAll(RegExp(r'[\s\u00a0\u202f]+'), ' ')
    .trim();

/// Nom d'article (la remise peut le précéder sur la même ligne).
Finder nameText(String name) =>
    find.byWidgetPredicate((w) => w is Text && _shown(w) == name, description: 'nom « $name »');

ShopCatalog _catalog({bool fromCache = false}) => ShopCatalog.fromJson(shopCatalogJson, fromCache: fromCache);

void main() {
  group('Modèle de la boutique', () {
    final c = _catalog();
    final ts = c.productById('p-ts')!;

    test('variantes retirées exclues ; photos triées ; modèle 3D hors galerie', () {
      expect(ts.variants.map((v) => v.id), ['v1', 'v2', 'v3']);
      expect(ts.images.map((m) => m.id), ['m1', 'm2']);
      expect(ts.thumbPath, 'products/p-ts/blanc.webp');
    });

    test('couleurs et tailles distinctes ; disponibilité par couleur', () {
      expect(ts.colors.map((x) => x.name), ['Blanc', 'Noir']);
      expect(ts.sizes, ['M', 'L']);
      expect(ts.isSizeAvailable('L', color: 'Blanc'), isFalse);
      expect(ts.isSizeAvailable('L', color: 'Noir'), isTrue);
    });

    test('photos de la variante choisie en premier', () {
      expect(ts.imagesFor('v3').map((m) => m.id), ['m2', 'm1']);
      expect(ts.imagesFor('v1').map((m) => m.id), ['m1', 'm2']);
    });

    test('photos par couleur : une photo rattachée à « Blanc · M » s\'affiche aussi pour « Blanc · L » (D73)', () {
      final json = {
        ...shopCatalogJson,
        'products': [
          for (final p in shopCatalogJson['products']! as List)
            if ((p as Map<String, dynamic>)['id'] == 'p-ts')
              {
                ...p,
                'product_media': [
                  {'id': 'mb', 'variant_id': 'v1', 'kind': 'photo', 'path': 'products/p-ts/b.webp', 'position': 1},
                  {'id': 'mn', 'variant_id': 'v3', 'kind': 'photo', 'path': 'products/p-ts/n.webp', 'position': 2},
                  {'id': 'mc', 'variant_id': null, 'kind': 'photo', 'path': 'products/p-ts/c.webp', 'position': 3},
                ],
              }
            else
              p,
        ],
      };
      final t = ShopCatalog.fromJson(json).productById('p-ts')!;
      expect(t.imagesFor('v2').map((m) => m.id), ['mb', 'mc']);
      expect(t.imagesFor('v3').map((m) => m.id), ['mn', 'mc']);
    });

    test('recherche sans accents, sur le nom, la description et la catégorie', () {
      expect(const ShopFilter(query: 'ETE').apply(c).map((p) => p.id), ['p-ts']);
      expect(const ShopFilter(query: 'tshirt').apply(c).map((p) => p.id), ['p-ts'], reason: 'faute tolérée (10.3)');
      expect(const ShopFilter(query: 'unisxe').apply(c).map((p) => p.id), ['p-ts'], reason: 'lettre oubliée');
      expect(const ShopFilter(query: 'tshirt mug').apply(c), isEmpty, reason: 'chaque mot doit correspondre');
      expect(const ShopFilter(query: 't shirt').apply(c).map((p) => p.id), ['p-ts']);
      expect(const ShopFilter(query: 'mugs').apply(c).map((p) => p.id), ['p-mug']);
    });

    test('pertinence : le nom passe avant la description ; distance d\'édition', () {
      expect(editDistance('casqete', 'casquette'), 2);
      expect(editDistance('tshrit', 'tshirt'), 1, reason: 'inversion de deux lettres');
      expect(
        searchScore(['mug'], name: 'Mug blanc'),
        greaterThan(searchScore(['mug'], name: 'Tasse', description: 'mug')),
      );
      expect(searchScore(['xyz'], name: 'Mug blanc'), 0);
    });

    test('fourchette de prix et tri « Les plus vendus »', () {
      final now = DateTime(2026, 12, 16);
      expect(const ShopFilter(maxPrice: 3500).apply(c, now: now).map((p) => p.id), ['p-mug']);
      expect(
        const ShopFilter(sort: ShopSort.popular).apply(c, now: now, popularity: {'p-mug': 30, 'p-ts': 12}).first.id,
        'p-mug',
      );
      expect(const ShopFilter(minPrice: 1000, promoOnly: true).extraFilterCount, 2);
    });

    test('une catégorie parente inclut ses sous-catégories', () {
      expect(const ShopFilter(categoryId: 'c-vet').apply(c).map((p) => p.id), ['p-ts']);
    });

    test('filtres taille, couleur et disponibilité', () {
      expect(const ShopFilter(size: 'm').apply(c).map((p) => p.id), ['p-ts']);
      expect(const ShopFilter(color: 'Blanc').apply(c).length, 2);
      expect(const ShopFilter(availableOnly: true).apply(c).map((p) => p.id), ['p-ts']);
    });

    test('le catalogue conservé se relit à l\'identique (hors connexion)', () {
      final back = ShopCatalog.fromJson(c.toJson());
      expect(back.products.length, 2);
      expect(back.productById('p-ts')!.variants.length, 3);
      expect(back.categories.map((x) => x.name), ['Vêtements', 'T-shirts', 'Mugs']);
    });
  });

  group('Catalogue hors connexion', () {
    test('sans réseau, le dernier catalogue reste affiché avec le bandeau', () async {
      final repo = _MockShop();
      when(repo.cachedCatalog).thenAnswer((_) async => _catalog(fromCache: true));
      when(repo.fetchCatalog).thenThrow(const CatalogFailure('Connexion impossible.'));
      final container = ProviderContainer(overrides: [shopRepositoryProvider.overrideWithValue(repo)]);
      addTearDown(container.dispose);
      final first = await container.read(shopCatalogProvider.future);
      expect(first.fromCache, isFalse);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      final after = container.read(shopCatalogProvider).value!;
      expect(after.fromCache, isTrue);
      expect(after.products.length, 2);
    });
  });

  group('Écrans boutique', () {
    late _MockShop repo;
    late _MockCart cart;
    ({String text, String subject, String? imageUrl})? shared;

    setUp(() {
      repo = _MockShop();
      cart = _MockCart();
      when(
        () => cart.addArticle(
          productId: any(named: 'productId'),
          lines: any(named: 'lines'),
        ),
      ).thenAnswer((_) async {});
      when(repo.cachedCatalog).thenAnswer((_) async => null);
      when(repo.fetchCatalog).thenAnswer((_) async => _catalog());
      when(repo.cachedFavorites).thenAnswer((_) async => <String>{});
      when(repo.fetchFavorites).thenAnswer((_) async => <String>{});
      when(repo.bestSellers).thenAnswer((_) async => ['p-mug']);
      when(() => repo.publicUrl(any())).thenReturn('https://cdn.test/x.webp');
    });
    tearDown(MmToast.hide);

    Future<void> pump(WidgetTester tester, Widget home, {String? location, List<Override> extra = const []}) async {
      await tester.binding.setSurfaceSize(const Size(360, 900));
      final router = GoRouter(
        initialLocation: location ?? '/',
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => Scaffold(body: SafeArea(child: home)),
          ),
          GoRoute(
            path: ProductPage.route,
            builder: (_, s) => ProductPage(productId: s.pathParameters['id']!),
          ),
          GoRoute(path: CartPage.route, builder: (_, _) => const Text('Écran panier')),
          GoRoute(path: CheckoutPage.route, builder: (_, _) => const Text('Écran commande')),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            productSharerProvider.overrideWithValue(({required text, required subject, imageUrl}) async {
              shared = (text: text, subject: subject, imageUrl: imageUrl);
            }),
            ...extra,
            shopRepositoryProvider.overrideWithValue(repo),
            cartRepositoryProvider.overrideWithValue(cart),
            catalogImageLoaderProvider.overrideWithValue(
              (url, {required fit, required decodeWidth, required placeholder}) => placeholder,
            ),
          ],
          child: MaterialApp.router(theme: MmTheme.light(), routerConfig: router),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    testWidgets('Boutique : pastilles de catégories et grille', (tester) async {
      await pump(tester, const ShopTab());
      expect(find.byKey(const ValueKey('shop-search')), findsOneWidget);
      expect(find.text('Tous les articles'), findsOneWidget);
      // Concept C : une ligne par article, plus de grille.
      expect(find.byType(ProductListTile), findsWidgets);
      expect(find.byType(ProductCard), findsNothing);
      expect(find.textContaining(RegExp(r'^\d+ articles')), findsOneWidget);
      expect(find.text('Tous'), findsOneWidget);
      expect(nameText('T-shirt unisexe'), findsOneWidget);
      expect(nameText('Mug blanc'), findsOneWidget);
      expect(find.text('Indisponible'), findsOneWidget);
      // Catégorie principale d'abord ; ses types apparaissent une fois choisie.
      expect(find.text('T-shirts'), findsNothing);
      await tester.ensureVisible(find.text('Vêtements'));
      await tester.tap(find.text('Vêtements'));
      await tester.pump();
      expect(nameText('Mug blanc'), findsNothing);
      await tester.ensureVisible(find.text('T-shirts'));
      await tester.tap(find.text('T-shirts'));
      await tester.pump();
      expect(nameText('T-shirt unisexe'), findsOneWidget);
      await tester.ensureVisible(find.text('Mugs'));
      await tester.tap(find.text('Mugs'));
      await tester.pump();
      expect(nameText('T-shirt unisexe'), findsNothing);
    });

    testWidgets('Accueil avant les premiers articles : catégories et invitation à vendre', (tester) async {
      const roots = [
        ('telephone-electronique', 'Téléphone et électronique'),
        ('mode-accessoires', 'Mode et accessoires'),
      ];
      when(repo.fetchCatalog).thenAnswer(
        (_) async => ShopCatalog(
          categories: [
            for (final (slug, name) in roots) ShopCategory(id: slug, slug: slug, name: name),
            const ShopCategory(id: 'sacs', slug: 'sacs', name: 'Sacs', parentId: 'mode-accessoires'),
          ],
          products: const [],
          fetchedAt: DateTime(2026, 12, 25),
        ),
      );
      String? category;
      await pump(tester, HomeTab(onOpenShop: (c) => category = c));
      expect(find.text('Les premiers articles arrivent'), findsOneWidget);
      expect(find.text('Sacs'), findsNothing, reason: 'catégories principales seulement');
      expect(find.byIcon(Icons.phone_android), findsOneWidget);
      await tester.tap(find.text('Mode et accessoires'));
      expect(category, 'mode-accessoires');
    });

    testWidgets('Accueil : bandeau, commande en cours, raccourcis, ventes flash, déjà achetés, boutiques, marques', (
      tester,
    ) async {
      ShopFilter? opened;
      String? category = 'aucune';
      await pump(
        tester,
        HomeTab(onOpenShop: (c) => category = c, onOpenShopFilter: (f) => opened = f),
        extra: [
          homeInfoProvider.overrideWith(
            (_) async => (
              order: (
                id: 'o1',
                status: 'out_for_delivery',
                pickup: false,
                shop: 'Kadi Sport',
                thumb: null,
                estimatedAt: null,
              ),
              again: ['p-mug', 'inconnu'],
            ),
          ),
          shopsListProvider.overrideWith(
            (_) async => const [
              ShopCardInfo(id: 's1', name: 'Karité du Nord', city: 'Ouahigouya', products: 2),
              ShopCardInfo(id: 's2', name: 'Faso Électro', city: 'Ouagadougou', products: 5, verified: true),
            ],
          ),
          deliveryCityProvider.overrideWithValue('Ouagadougou'),
          deliveryLeadProvider.overrideWith((_) async => (byCity: {'Ouagadougou': 6}, fallback: 24)),
        ],
      );
      await tester.pumpAndSettle();
      expect(find.text('Créer'), findsNothing, reason: 'personnalisation en pause (D20)');
      expect(find.text('Ouagadougou'), findsWidgets);
      expect(find.text('En route vers vous'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Étape 3 sur 4')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('home-search')));
      expect(opened, isNotNull);
      expect(opened!.promoOnly, isFalse);
      final shortcuts = find.byKey(const ValueKey('home-shortcuts'));
      Future<void> shortcut(String label) => tester.tap(
        find.descendant(of: shortcuts, matching: find.byWidgetPredicate((w) => w is Text && _shown(w) == label)),
      );
      expect(find.descendant(of: shortcuts, matching: find.byType(InkWell)), findsNWidgets(8));
      await shortcut('Promo');
      expect(opened!.promoOnly, isTrue);
      await shortcut('Livré en 6 h');
      expect(opened!.city, 'Ouagadougou');
      await shortcut('Moins de 5 000 F');
      expect(opened!.maxPrice, 5000);
      await shortcut('Nouveautés');
      expect(opened!.sort, ShopSort.newest);
      final list = find.byType(Scrollable).first;
      final promos = find.byKey(const ValueKey('strip-promos'));
      await tester.scrollUntilVisible(promos, 200, scrollable: list);
      expect(find.descendant(of: promos, matching: nameText('T-shirt unisexe')), findsOneWidget);
      expect(find.descendant(of: promos, matching: nameText('Mug blanc')), findsNothing);
      expect(
        find.descendant(
          of: promos,
          matching: find.byWidgetPredicate(
            (w) => w is MmDiscountChip && w.label.replaceAll(RegExp(r'[\u00a0\u202f]'), ' ') == '−1 000 F',
          ),
        ),
        findsOneWidget,
      );
      expect(find.byType(FavoriteButton), findsNothing, reason: 'ni cœur ni panier sur les articles (B59)');
      opened = null;
      await tester.tap(find.byKey(const ValueKey('see-all-promo')));
      expect(opened?.promoOnly, isTrue);
      await tester.scrollUntilVisible(find.text('Mugs'), 200, scrollable: list);
      await tester.tap(find.text('Mugs'));
      expect(category, 'c-mug');
      final again = find.byKey(const ValueKey('strip-again'));
      await tester.scrollUntilVisible(again, 200, scrollable: list);
      expect(find.descendant(of: again, matching: nameText('Mug blanc')), findsOneWidget);
      final shops = find.byKey(const ValueKey('strip-shops'));
      await tester.scrollUntilVisible(shops, 200, scrollable: list);
      expect(
        tester.getTopLeft(find.text('Faso Électro')).dx < tester.getTopLeft(find.text('Karité du Nord')).dx,
        isTrue,
        reason: 'la ville du client d’abord',
      );
      await tester.scrollUntilVisible(find.text('Pour vous'), 200, scrollable: list);
      expect(find.text('Pour vous'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Accueil : sections et ordre réglés dans la console', (tester) async {
      when(repo.display).thenAnswer(
        (_) async => ShopDisplay.fromSettings(const {
          'app.home_sections': ['best', 'reco'],
        }),
      );
      await pump(tester, HomeTab(onOpenShop: (_) {}));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('home-shortcuts')), findsNothing);
      expect(
        find.descendant(of: find.byKey(const ValueKey('strip-best')), matching: nameText('Mug blanc')),
        findsOneWidget,
      );
      expect(find.text('Pour vous'), findsOneWidget);
    });

    testWidgets('Catégories : choisir à gauche, ouvrir un type ou toute la catégorie', (tester) async {
      ShopFilter? opened;
      await pump(tester, CategoriesView(onOpen: (f) => opened = f, onSearch: () {}));
      await tester.pumpAndSettle();
      expect(find.text('1 article'), findsOneWidget);
      await tester.tap(find.text('T-shirts'));
      expect(opened?.categoryId, isNotNull);
      final type = opened!.categoryId;
      await tester.tap(find.byKey(const ValueKey('open-root')));
      expect(opened?.categoryId, 'c-vet');
      expect(type, isNot('c-vet'));
      await tester.tap(find.text('Mugs'));
      await tester.pumpAndSettle();
      expect(find.text('T-shirts'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('open-root')));
      expect(opened?.categoryId, 'c-mug');
    });

    testWidgets('Boutiques : recherche, ville et badge', (tester) async {
      await pump(
        tester,
        const ShopsPage(),
        extra: [
          shopsListProvider.overrideWith(
            (_) async => const [
              ShopCardInfo(id: 's1', name: 'Karité du Nord', city: 'Ouahigouya', products: 1),
              ShopCardInfo(id: 's2', name: 'Faso Électro', city: 'Ouagadougou', products: 5, verified: true),
            ],
          ),
        ],
      );
      await tester.pumpAndSettle();
      expect(find.text('Ouahigouya · 1 article'), findsOneWidget);
      await tester.ensureVisible(find.text('Vérifiées'));
      await tester.tap(find.text('Vérifiées'));
      await tester.pumpAndSettle();
      expect(find.text('Karité du Nord'), findsNothing);
      await tester.ensureVisible(find.text('Toutes'));
      await tester.tap(find.text('Toutes'));
      await tester.enterText(find.byKey(const ValueKey('shops-search')), 'karite');
      await tester.pumpAndSettle();
      expect(find.text('Karité du Nord'), findsOneWidget);
      expect(find.text('Faso Électro'), findsNothing);
    });

    testWidgets('Boutiques (concept B) : panier en haut, liste qui s’allonge au défilement', (tester) async {
      await pump(
        tester,
        const ShopsPage(),
        extra: [
          shopsListProvider.overrideWith(
            (_) async => [
              for (var i = 1; i <= 14; i++) ShopCardInfo(id: 's$i', name: 'Boutique $i', city: 'Ouagadougou'),
            ],
          ),
        ],
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('cart-button')), findsOneWidget);
      // Dix boutiques d'abord (écran assez haut pour toutes les voir) ; les suivantes s'ajoutent en arrivant en bas.
      await tester.binding.setSurfaceSize(const Size(360, 3200));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('shop-s10')), findsOneWidget);
      expect(find.byKey(const ValueKey('shop-s11')), findsNothing);
      expect(find.text('Chargement de la suite…'), findsOneWidget);
      await tester.drag(find.byType(ListView), const Offset(0, -200));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('shop-s11')), findsOneWidget);
      expect(find.text('Chargement de la suite…'), findsNothing);
      await tester.binding.setSurfaceSize(null);
    });

    testWidgets('Accueil : chaque marque prend sa largeur, deux lignes au plus', (tester) async {
      final brands = <ShopBrand>[
        for (var i = 0; i < 12; i++) (name: i == 0 ? 'HP' : 'Marque longue $i', logo: null, count: i == 11 ? 5 : 1),
      ];
      expect(popularBrands(brands).first.name, 'Marque longue 11', reason: 'le plus d’articles d’abord');
      expect(popularBrands(brands)[1].name, 'HP', reason: 'à égalité, l’ordre du catalogue');
      ShopBrand? opened;
      await pump(
        tester,
        ListView(
          children: [BrandWrap(brands: brands, onOpen: (b) => opened = b)],
        ),
      );
      expect(tester.getSize(find.byType(BrandWrap)).height, 96);
      final short = tester.getSize(find.byKey(const ValueKey('brand-HP')));
      final long = tester.getSize(find.byKey(const ValueKey('brand-Marque longue 1')));
      expect(short.height, 44);
      expect(short.width < long.width / 2, isTrue);
      await tester.tap(find.byKey(const ValueKey('brand-HP')));
      expect(opened?.name, 'HP');
      expect(tester.takeException(), isNull);
    });

    testWidgets('Accueil : bande verte fixe sous l’heure du téléphone, même après défilement', (tester) async {
      await pump(
        tester,
        Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(padding: const EdgeInsets.only(top: 30)),
            child: HomeTab(onOpenShop: (_) {}),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -500));
      await tester.pump();
      expect(tester.getRect(find.byKey(const ValueKey('home-status-band'))), const Rect.fromLTWH(0, 0, 360, 30));
    });

    testWidgets('page Marques : populaires avec le nombre, de A à Z, lettre, recherche', (tester) async {
      final json = Map<String, dynamic>.from(shopCatalogJson);
      final products = (json['products'] as List).cast<Map<String, dynamic>>();
      final mug = products.firstWhere((p) => p['id'] == 'p-mug');
      json['products'] = [
        for (final (i, name) in ['Élan', 'Etna', 'Etna', 'Zindo', '3M'].indexed)
          {
            ...mug,
            'id': 'm$i',
            'brands': {'name': name, 'logo_path': null, 'status': 'published'},
          },
      ];
      when(repo.fetchCatalog).thenAnswer((_) async => ShopCatalog.fromJson(json));
      await pump(tester, const BrandsPage());
      await tester.pumpAndSettle();
      expect(find.text('Marques populaires'), findsOneWidget);
      expect(
        find.descendant(of: find.byKey(const ValueKey('brand-Etna')), matching: find.text('2 articles')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('letter-0-9')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('letter-E')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('brand-row-Élan')), findsOneWidget, reason: 'É se range avec E');
      expect(find.byKey(const ValueKey('brand-row-Zindo')), findsNothing);
      await tester.enterText(find.byKey(const ValueKey('brands-search')), 'zin');
      await tester.pumpAndSettle();
      expect(find.text('Marques populaires'), findsNothing);
      expect(find.byKey(const ValueKey('brand-row-Zindo')), findsOneWidget);
      expect(find.byKey(const ValueKey('brand-row-Etna')), findsNothing);
      await tester.enterText(find.byKey(const ValueKey('brands-search')), 'xyz');
      await tester.pumpAndSettle();
      expect(find.text('Aucune marque ne correspond.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    test('filtres marque et ville ; marques du catalogue ; jour d’arrivée', () {
      final json = Map<String, dynamic>.from(shopCatalogJson);
      json['products'] = [
        for (final p in json['products'] as List)
          {
            ...p as Map<String, dynamic>,
            if (p['id'] == 'p-mug') 'brands': {'name': 'Faabo', 'logo_path': 'b.png', 'status': 'published'},
            if (p['id'] == 'p-mug') 'shops': {'id': 's', 'name': 'X', 'city': 'Ouagadougou'},
          },
      ];
      final c = ShopCatalog.fromJson(json);
      expect(ShopCatalog.fromJson(c.toJson()).brands().single, (name: 'Faabo', logo: 'b.png', count: 1));
      expect(const ShopFilter(brand: 'Faabo').apply(c).map((p) => p.id), ['p-mug']);
      expect(const ShopFilter(city: 'ouagadougou').apply(c).map((p) => p.id), ['p-mug']);
      const lead = (byCity: {'Ouagadougou': 6}, fallback: 24);
      expect(leadHoursFor(lead, 'Ouagadougou', 'Ouagadougou'), 6);
      expect(leadHoursFor(lead, 'Ouagadougou', 'Koudougou'), 24);
      expect(arrivalDay(6, DateTime(2026, 12, 25, 10)), 'Aujourd’hui');
      expect(arrivalDay(6, DateTime(2026, 12, 25, 22)), 'Demain');
    });

    testWidgets('Promo : compte à rebours jusqu’à la fin de la promotion', (tester) async {
      final json = Map<String, dynamic>.from(shopCatalogJson);
      final products = [for (final p in json['products'] as List) Map<String, dynamic>.from(p as Map)];
      products.first['promo_ends_at'] = DateTime.now()
          .add(const Duration(hours: 2, minutes: 5))
          .toUtc()
          .toIso8601String();
      json['products'] = products;
      final catalog = ShopCatalog.fromJson(json);
      final promos = catalog.products.where((p) => p.onPromo(DateTime.now())).toList();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [shopDisplayProvider.overrideWith((ref) async => const ShopDisplay())],
          child: MaterialApp(
            theme: MmTheme.light(),
            home: Scaffold(
              body: FlashStrip(promos: promos, now: DateTime.now(), onSeeAll: () {}, child: const SizedBox()),
            ),
          ),
        ),
      );
      expect(find.text('02'), findsOneWidget);
      expect(find.text('04'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('Boutique : tri par prix et filtre promotions', (tester) async {
      await pump(tester, const ShopTab());
      List<String?> order() => tester
          .widgetList<Text>(find.byType(Text))
          .map(_shown)
          .where((n) => n == 'Mug blanc' || n == 'T-shirt unisexe')
          .toList();
      await tester.tap(find.byTooltip('Trier'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Prix décroissant'));
      await tester.pumpAndSettle();
      expect(order(), ['T-shirt unisexe', 'Mug blanc']);
      expect(find.text('Tri : Prix décroissant'), findsOneWidget);
      await tester.tap(find.byTooltip('Trier'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Prix croissant'));
      await tester.pumpAndSettle();
      expect(order(), ['Mug blanc', 'T-shirt unisexe']);
      await tester.tap(find.byTooltip('Filtres'));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byType(BottomSheet), matching: find.text('En promotion')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Appliquer'));
      await tester.pumpAndSettle();
      expect(order(), ['T-shirt unisexe']);
      expect(find.text('1 article'), findsOneWidget);
    });

    testWidgets('Boutique : filtre « En promotion » et recherche', (tester) async {
      await pump(tester, const ShopTab());
      Future<void> promo() async {
        await tester.tap(find.byTooltip('Filtres'));
        await tester.pumpAndSettle();
        await tester.tap(find.descendant(of: find.byType(BottomSheet), matching: find.text('En promotion')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Appliquer'));
        await tester.pumpAndSettle();
      }

      await promo();
      expect(nameText('Mug blanc'), findsNothing);
      expect(nameText('T-shirt unisexe'), findsOneWidget);
      await promo();
      await tester.enterText(find.byKey(const ValueKey('shop-search')), 'mug');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(nameText('T-shirt unisexe'), findsNothing);
      expect(find.text('1 article pour « mug »'), findsOneWidget);
      await tester.tap(find.byTooltip('Effacer la recherche'));
      await tester.pumpAndSettle();
      expect(nameText('T-shirt unisexe'), findsOneWidget);
    });

    testWidgets('Boutique lisible avec un grand texte système (×1,3), sans débordement', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pump(tester, const ShopTab());
      expect(nameText('T-shirt unisexe'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Favori : ajout puis annulation si le réseau échoue', (tester) async {
      when(() => repo.setFavorite('p-ts', favorite: true)).thenThrow(const CatalogFailure('Connexion impossible.'));
      await pump(tester, const SizedBox(), location: ProductPage.routeFor('p-ts'));
      await tester.tap(find.bySemanticsLabel('Ajouter T-shirt unisexe aux favoris'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Connexion impossible.'), findsOneWidget);
      expect(find.bySemanticsLabel('Ajouter T-shirt unisexe aux favoris'), findsOneWidget);
    });

    testWidgets('Fiche produit : couleur, tailles indisponibles barrées, prix et promotion', (tester) async {
      await pump(tester, const SizedBox(), location: ProductPage.routeFor('p-ts'));
      expect(nameText('T-shirt unisexe'), findsOneWidget);
      expect(find.text('Couleur : Blanc'), findsOneWidget);
      expect(find.bySemanticsLabel('Taille L, indisponible'), findsOneWidget);
      String price() => tester
          .widgetList<Text>(
            find.descendant(of: find.byKey(const ValueKey('product-price')), matching: find.byType(Text)),
          )
          .map((t) => (t.data ?? t.textSpan?.toPlainText() ?? '').replaceAll(RegExp(r'[\s\u00a0\u202f]+'), ' ').trim())
          .join(' | ');
      expect(price(), 'À partir de | 4 000 F | 5 000 F | −1 000 F');
      expect(find.text('Personnaliser'), findsNothing, reason: 'personnalisation en pause (D20)');
      await tester.tap(find.bySemanticsLabel('Noir'));
      await tester.pump();
      expect(find.text('Couleur : Noir'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Taille L'));
      await tester.pump();
      expect(price(), '5 500 F | 6 000 F | −500 F', reason: 'prix et promotion propres à la variante');
    });

    testWidgets('Fiche produit (lot F1) : N vendus, quantité limitée au stock, partage avec photo et lien', (
      tester,
    ) async {
      when(() => repo.salesCounts()).thenAnswer((_) async => {'p-ts': 120});
      when(() => repo.availableStock('p-ts')).thenAnswer((_) async => 2);
      when(() => repo.display()).thenAnswer((_) async => const ShopDisplay());
      shared = null;
      await pump(tester, const SizedBox(), location: ProductPage.routeFor('p-ts'));
      await tester.pump();
      expect(find.byKey(const ValueKey('product-sold')), findsOneWidget);
      await tester.tap(find.byTooltip('Partager'));
      await tester.pump();
      expect(shared, isNotNull);
      expect(shared!.text, contains('« T-shirt unisexe »'));
      expect(shared!.text, endsWith('https://play.google.com/store/apps/details?id=com.fasosoft.burkibuy'));
      expect(shared!.imageUrl, 'https://cdn.test/x.webp', reason: 'photo de la couleur choisie');
      expect(find.byKey(const ValueKey('qty-max')), findsNothing);
      await tester.ensureVisible(find.byTooltip('Augmenter la quantité'));
      await tester.pump();
      await tester.tap(find.byTooltip('Augmenter la quantité'));
      await tester.pump();
      expect(find.byKey(const ValueKey('qty-max')), findsOneWidget, reason: '2 en stock : quantité maximale atteinte');
      final plus = find.byTooltip('Augmenter la quantité');
      if (plus.evaluate().isNotEmpty) {
        await tester.tap(plus, warnIfMissed: false);
        await tester.pump();
      }
      expect(find.text('3'), findsNothing, reason: 'la quantité ne dépasse pas le stock');
    });

    testWidgets('Fiche : note, avis, ventes, description sous la quantité ; « Modifier » pour qui en a le droit', (
      tester,
    ) async {
      void soldBy({required bool platform}) {
        final c = shopCatalogJson;
        final seller = {'id': 's1', 'name': 'FS SHOP', 'city': 'Bobo-Dioulasso', 'is_platform': platform};
        when(repo.fetchCatalog).thenAnswer(
          (_) async => ShopCatalog.fromJson({
            ...c,
            'products': [
              for (final p in c['products']! as List) {...p as Map<String, dynamic>, 'shops': seller},
            ],
          }),
        );
      }

      MyShop shop(String id) => MyShop(
        id: id,
        name: 'FS SHOP',
        type: SellerType.individual,
        city: 'Bobo-Dioulasso',
        status: 'open',
        createdAt: DateTime(2026, 12, 26),
      );
      Future<void> open({MyShop? mine, Set<String> rights = const {}}) async {
        await tester.pumpWidget(const SizedBox());
        await pump(
          tester,
          const SizedBox(),
          location: ProductPage.routeFor('p-ts'),
          extra: [
            myShopProvider.overrideWith((_) async => mine),
            myPermissionsProvider.overrideWith((_) async => rights),
            salesCountsProvider.overrideWith((_) async => {'p-mug': 3}),
            ratingSummariesProvider.overrideWith((_) async => {}),
          ],
        );
      }

      final edit = find.byKey(const ValueKey('edit-product'));
      soldBy(platform: false);
      await open(mine: shop('autre'), rights: {'catalog.manage'});
      expect(edit, findsNothing, reason: 'article d’un autre vendeur');
      expect(find.text('Aucun avis'), findsOneWidget);
      expect(find.text(' · 0 vendu'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Description'), 200, scrollable: find.byType(Scrollable).first);
      expect(tester.getTopLeft(find.text('Description')).dy, greaterThan(tester.getTopLeft(find.text('Quantité')).dy));
      expect(find.text('Une question ?'), findsNothing, reason: 'livraison et questions viennent après');

      await open(mine: shop('s1'));
      expect(edit, findsOneWidget, reason: 'mon article');
      soldBy(platform: true);
      await open();
      expect(edit, findsNothing);
      await open(rights: {'catalog.manage'});
      expect(edit, findsOneWidget, reason: 'l’équipe modifie les articles de BurkiBuy');
    });

    testWidgets('Fiche produit (lot F1) : article épuisé → « Me prévenir du retour »', (tester) async {
      when(() => repo.availableStock('p-ts')).thenAnswer((_) async => 0);
      await pump(tester, const SizedBox(), location: ProductPage.routeFor('p-ts'));
      await tester.pump();
      expect(find.text('Ce produit est momentanément indisponible.'), findsOneWidget);
      expect(find.text('Commander'), findsNothing);
      expect(find.text('Me prévenir du retour'), findsOneWidget);
    });

    testWidgets('Fiche produit : « Commander » ajoute l’article puis ouvre la commande', (tester) async {
      await pump(tester, const SizedBox(), location: ProductPage.routeFor('p-ts'));
      await tester.tap(find.text('Commander'));
      await tester.pump();
      expect(find.text('Choisissez : taille.'), findsOneWidget);
      MmToast.hide(); // le message en haut d'écran ne doit pas masquer les tailles
      await tester.pump();
      await tester.ensureVisible(find.bySemanticsLabel('Taille M'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Taille M'));
      await tester.pump();
      await tester.ensureVisible(find.byTooltip('Augmenter la quantité'));
      await tester.tap(find.byTooltip('Augmenter la quantité'));
      await tester.pump();
      await tester.tap(find.text('Commander'));
      await tester.pumpAndSettle();
      verify(() => cart.addArticle(productId: 'p-ts', lines: [(variantId: 'v1', quantity: 2)])).called(1);
      expect(find.text('Écran commande'), findsOneWidget);
    });
  });
}

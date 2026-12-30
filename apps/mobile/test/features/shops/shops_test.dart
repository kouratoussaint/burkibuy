import 'dart:convert';
import 'dart:typed_data';

import 'package:burkibuy/core/supabase/providers.dart';
import 'package:burkibuy/features/banners/banner_design.dart';
import 'package:burkibuy/features/catalog/data/catalog_repository.dart';
import 'package:burkibuy/features/catalog/domain/catalog_helpers.dart';
import 'package:burkibuy/features/catalog/domain/shop_display.dart';
import 'package:burkibuy/features/catalog/domain/shop_models.dart';
import 'package:burkibuy/features/catalog/presentation/admin/admin_product_editor_page.dart';
import 'package:burkibuy/features/catalog/presentation/admin/catalog_admin_providers.dart';
import 'package:burkibuy/features/catalog/presentation/shop/shop_providers.dart';
import 'package:burkibuy/features/catalog/presentation/shop/shop_widgets.dart' show catalogImageLoaderProvider;
import 'package:burkibuy/features/orders/presentation/order_detail_page.dart'
    show externalLinkLauncherProvider, supportWhatsappProvider;
import 'package:burkibuy/features/profile/data/profile_repository.dart';
import 'package:burkibuy/features/profile/presentation/profile_providers.dart';
import 'package:burkibuy/features/catalog/data/shop_repository.dart';
import 'package:burkibuy/features/profile/presentation/account_team.dart' show AccountShopBlock;
import 'package:burkibuy/features/shops/presentation/badge_page.dart';
import 'package:burkibuy/features/shops/presentation/my_products_page.dart';
import 'package:burkibuy/features/shops/presentation/my_shop_page.dart';
import 'package:burkibuy/features/shops/presentation/options/shop_banner_page.dart';
import 'package:burkibuy/features/shops/presentation/options/shop_codes_page.dart';
import 'package:burkibuy/features/shops/presentation/options/shop_people_pages.dart';
import 'package:burkibuy/features/shops/presentation/options/shop_promotions_page.dart';
import 'package:burkibuy/features/shops/presentation/options/shop_settings_pages.dart';
import 'package:burkibuy/features/shops/presentation/public_shop_page.dart';
import 'package:burkibuy/features/shops/presentation/report_page.dart';
import 'package:burkibuy/features/shops/presentation/sell_card.dart';
import 'package:burkibuy/features/shops/presentation/shop_form_page.dart';
import 'package:burkibuy/features/shops/seller_orders.dart';
import 'package:burkibuy/features/shops/shop_options.dart';
import 'package:burkibuy/features/shops/shops.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';

class _MockShops extends Mock implements ShopsRepository {}

class _MockOptions extends Mock implements ShopOptionsRepository {}

final _options = ShopOptions.fromJson({
  'slug': 'awa-mode',
  'opening': {
    for (var d = 1; d <= 6; d++) '$d': ['08:00', '19:00'],
    '7': null,
  },
  'prep_days': 1,
  'low_stock_threshold': 3,
  'thanks_enabled': true,
  'promotions': {'count': 3, 'ends_at': '2027-01-05T22:00:00Z'},
  'codes': 1,
  'unanswered': 2,
  'customers': 12,
  'returning': 4,
  'enabled': {'promos': true, 'codes': true, 'pause': true, 'thanks': true, 'banner': true},
  'pause_max_days': 60,
});

class _MockCatalog extends Mock implements CatalogRepository {}

const _shopId = '11111111-1111-4111-8111-111111111111';
final _png = Uint8List.fromList(
  base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=='),
);

MyShop _shop({String status = 'open', bool verified = false, String? badge, num? rate}) => MyShop.fromJson({
  'id': _shopId,
  'name': 'Awa Mode',
  'seller_type': 'individual',
  'city': 'Bobo-Dioulasso',
  'district': 'Belleville',
  'status': status,
  'verified': verified,
  'pickup_enabled': true,
  'return_days': 14,
  'return_days_common': 7,
  'return_days_max': 90,
  'created_at': '2026-12-25T10:15:00Z',
  'whatsapp': '+22670000001',
  'commission_rate': rate,
  'suspended_reason': status == 'suspended' ? 'Produits interdits' : null,
  'badge': badge == null
      ? null
      : {'status': badge, 'reason': 'La photo est floue', 'created_at': '2026-12-25T11:00:00Z'},
});

Map<String, dynamic> _item(String id, String name, String state, int price, {String? reason, bool low = false}) => {
  'id': id,
  'name': name,
  'state': state,
  'price_fcfa': price,
  'available': low ? 1 : 8,
  'low_stock': low,
  'withdrawn_reason': reason,
};
final _products = SellerProducts.fromJson({
  'counts': {'all': 4, 'published': 2, 'draft': 1, 'withdrawn': 1, 'archived': 0, 'low_stock': 1},
  'items': [
    _item('p0', 'Cigarette électronique', 'withdrawn', 9000, reason: 'Produit interdit sur BurkiBuy.'),
    _item('p1', 'Robe longue brodée', 'published', 18000),
    _item('p2', 'Chemise en coton tissé', 'published', 12000, low: true),
    _item('p3', 'Téléphone à touches', 'draft', 11500),
  ],
});
const _seller = ShopSeller(
  id: _shopId,
  name: 'Awa Mode',
  city: 'Bobo-Dioulasso',
  district: 'Belleville',
  description: 'Tenues en coton tissé et robes brodées.',
  pickup: true,
  returnDays: 14,
  verified: true,
);
const _other = ShopSeller(id: 'x', name: 'BurkiBuy', city: 'Ouagadougou', isPlatform: true);
ShopProduct _product(String id, String name, int price, String category, ShopSeller seller) => ShopProduct(
  id: id,
  slug: id,
  name: name,
  categoryId: category,
  priceFcfa: price,
  variants: [ShopVariant(id: 'v$id', sku: id)],
  seller: seller,
);

class _Catalog extends ShopCatalogNotifier {
  @override
  Future<ShopCatalog> build() async => ShopCatalog(
    categories: const [
      ShopCategory(id: 'f', slug: 'femme', name: 'Femme'),
      ShopCategory(id: 'h', slug: 'homme', name: 'Homme'),
    ],
    products: [
      _product('p1', 'Robe longue brodée', 18000, 'f', _seller),
      _product('p2', 'Chemise en coton tissé', 12000, 'h', _seller),
      _product('p9', 'T-shirt BurkiBuy', 6000, 'h', _other),
    ],
    fetchedAt: DateTime(2026, 12, 25),
  );
  @override
  Future<void> refresh() async {}
}

MyShop _bannerShop(String state, {String? path}) => MyShop.fromJson({
  'id': _shopId,
  'name': 'Awa Mode',
  'seller_type': 'individual',
  'created_at': '2026-12-20T10:00:00Z',
  'city': 'Bobo-Dioulasso',
  'whatsapp': '+22670000001',
  'status': 'open',
  'banner_path': path,
  'banner_state': state,
});

class _Photos extends Mock implements ShopRepository {
  @override
  String publicUrl(String path) => 'https://exemple.test/$path';
}

final ShopCode _code = (
  id: '',
  code: '',
  kind: 'percent',
  value: 0,
  minOrder: 0,
  maxUses: null,
  oncePerCustomer: false,
  endsAt: null,
  active: true,
  state: 'active',
  uses: 0,
  discountFcfa: 0,
);

void main() {
  late _MockShops shops;
  late _MockCatalog catalog;
  late _MockOptions options;
  final opened = <Uri>[];

  setUpAll(() {
    registerFallbackValue(SellerType.individual);
    registerFallbackValue(ReportReason.fraud);
    registerFallbackValue(PickedPhoto(_png, 'jpg'));
    registerFallbackValue(<ShopDocument, PickedPhoto>{});
    registerFallbackValue(<String, Object?>{});
    registerFallbackValue(const ProductDetail(id: '', slug: '', name: '', status: PublicationStatus.draft));
    registerFallbackValue(PublicationStatus.draft);
    registerFallbackValue(BannerDesign.start(BannerTemplate.promo));
    registerFallbackValue(_code);
  });
  setUp(() {
    opened.clear();
    shops = _MockShops();
    catalog = _MockCatalog();
    options = _MockOptions();
    when(options.options).thenAnswer((_) async => _options);
    when(() => shops.info()).thenAnswer((_) async => const MarketplaceInfo());
    when(
      () => shops.myProducts(
        filter: any(named: 'filter'),
        search: any(named: 'search'),
        sort: any(named: 'sort'),
      ),
    ).thenAnswer((_) async => _products);
    when(() => shops.seller(any())).thenAnswer((_) async => _seller);
    when(() => shops.page(any())).thenAnswer((_) async => null);
    when(() => shops.orders()).thenAnswer((_) async => const SellerOrders());
    when(() => catalog.listCategories()).thenAnswer((_) async => const []);
  });

  Future<GoRouter> pump(WidgetTester tester, String location, {MyShop? mine, Size size = const Size(390, 1900)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    when(() => shops.myShop()).thenAnswer((_) async => mine);
    final router = GoRouter(
      initialLocation: location,
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(body: ListView(children: const [SellCard()])),
        ),
        GoRoute(
          path: '/compte',
          builder: (_, _) => Scaffold(body: ListView(children: const [AccountShopBlock()])),
        ),
        GoRoute(
          path: '/accueil',
          builder: (_, _) => const Scaffold(body: Text('accueil')),
        ),
        GoRoute(path: ShopFormPage.route, builder: (_, _) => const ShopFormPage()),
        GoRoute(path: ShopIdentityPage.route, builder: (_, _) => const ShopIdentityPage()),
        GoRoute(path: ShopBannerPage.route, builder: (_, _) => const ShopBannerPage()),
        GoRoute(path: ShopSettingsPage.route, builder: (_, _) => const ShopSettingsPage()),
        GoRoute(path: ShopHoursPage.route, builder: (_, _) => const ShopHoursPage()),
        GoRoute(path: ShopPromotionsPage.route, builder: (_, _) => const ShopPromotionsPage()),
        GoRoute(path: ShopCodesPage.route, builder: (_, _) => const ShopCodesPage()),
        GoRoute(path: ShopReviewsPage.route, builder: (_, _) => const ShopReviewsPage()),
        GoRoute(path: ShopCustomersPage.route, builder: (_, _) => const ShopCustomersPage()),
        GoRoute(path: MyShopPage.route, builder: (_, _) => const MyShopPage()),
        GoRoute(path: BadgePage.route, builder: (_, _) => const BadgePage()),
        GoRoute(
          path: MyProductsPage.route,
          builder: (_, s) => MyProductsPage(filter: s.uri.queryParameters['filtre'] ?? 'all'),
        ),
        GoRoute(
          path: AdminProductEditorPage.sellerRoute,
          builder: (_, s) => AdminProductEditorPage(
            productId: s.pathParameters['id'] == 'nouveau' ? null : s.pathParameters['id'],
            seller: true,
          ),
        ),
        GoRoute(
          path: PublicShopPage.route,
          builder: (_, s) => PublicShopPage(shopId: s.pathParameters['id']!),
        ),
        GoRoute(
          path: ReportPage.route,
          builder: (_, s) => ReportPage(shopId: s.pathParameters['id']!, productId: s.uri.queryParameters['article']),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          shopRepositoryProvider.overrideWithValue(_Photos()),
          shopsRepositoryProvider.overrideWithValue(shops),
          shopOptionsRepositoryProvider.overrideWithValue(options),
          catalogRepositoryProvider.overrideWithValue(catalog),
          isGuestProvider.overrideWithValue(false),
          myPermissionsProvider.overrideWith((ref) async => const <String>{}),
          shopCatalogProvider.overrideWith(_Catalog.new),
          shopDisplayProvider.overrideWith((ref) async => const ShopDisplay()),
          profileProvider.overrideWith((ref) async => Profile.fromJson({'id': 'u1', 'whatsapp_e164': '+22670000001'})),
          citiesProvider.overrideWith((ref) async => ['Ouagadougou', 'Bobo-Dioulasso']),
          supportWhatsappProvider.overrideWith((ref) async => '+22665258201'),
          externalLinkLauncherProvider.overrideWithValue((u) async {
            opened.add(u);
            return true;
          }),
          shopPhotoPickerProvider.overrideWithValue((_) async => PickedPhoto(_png, 'jpg')),
          catalogImageLoaderProvider.overrideWithValue(
            (url, {required fit, required decodeWidth, required placeholder}) => placeholder,
          ),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    return router;
  }

  testWidgets('Mon compte : vendre, puis ouvrir sa boutique après accord des conditions', (tester) async {
    when(
      () => shops.open(
        name: any(named: 'name'),
        type: any(named: 'type'),
        city: any(named: 'city'),
        whatsapp: any(named: 'whatsapp'),
        acceptTerms: any(named: 'acceptTerms'),
        district: any(named: 'district'),
        description: any(named: 'description'),
        pickup: any(named: 'pickup'),
      ),
    ).thenAnswer((_) async => _shopId);
    when(() => shops.info()).thenAnswer((_) async => const MarketplaceInfo(commissionRate: 7.5));
    await pump(tester, '/');
    expect(find.text('Vendez sur BurkiBuy'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('open-shop')));
    await tester.pumpAndSettle();
    expect(find.textContaining('commission de 7,5 %', findRichText: true), findsOneWidget);

    // Nom et ville manquants, puis conditions non acceptées : rien n'est envoyé.
    await tester.tap(find.byKey(const ValueKey('shop-save')));
    await tester.pumpAndSettle();
    expect(find.text('Entre 2 et 60 caractères.'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('shop-name')), 'Awa Mode');
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ouagadougou').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('shop-save')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Acceptez les conditions'), findsOneWidget);
    verifyNever(() => shops.setLogo(any(), any()));

    await tester.tap(find.byKey(const ValueKey('accept-terms')));
    await tester.tap(find.byKey(const ValueKey('seller-company')));
    when(() => shops.myShop()).thenAnswer((_) async => _shop());
    await tester.tap(find.byKey(const ValueKey('shop-save')));
    await tester.pumpAndSettle();
    verify(
      () => shops.open(
        name: 'Awa Mode',
        type: SellerType.company,
        city: 'Ouagadougou',
        whatsapp: '+22670000001',
        acceptTerms: true,
        district: '',
        description: '',
      ),
    ).called(1);
    expect(find.text('Ma boutique'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('Mon compte : rien quand les ouvertures sont fermées, « Ma boutique » pour un vendeur', (tester) async {
    when(() => shops.info()).thenAnswer((_) async => const MarketplaceInfo(openEnabled: false));
    await pump(tester, '/');
    expect(find.text('Vendez sur BurkiBuy'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await pump(tester, '/', mine: _shop());
    expect(find.byKey(const ValueKey('account-shop')), findsOneWidget);
  });

  testWidgets('Compte (design mixte) : bouton « Ma boutique » pour un vendeur, aucune invitation à vendre', (
    tester,
  ) async {
    when(() => shops.info()).thenAnswer((_) async => const MarketplaceInfo());
    await pump(tester, '/compte');
    expect(find.text('Vendez sur BurkiBuy'), findsNothing);
    expect(find.byKey(const ValueKey('open-shop')), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await pump(tester, '/compte', mine: _shop());
    expect(find.byKey(const ValueKey('account-shop')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('account-shop')));
    await tester.pumpAndSettle();
    expect(find.byType(MyShopPage), findsOneWidget);
  });

  testWidgets('Ma boutique : démarrage, à traiter, boutique suspendue', (tester) async {
    await pump(tester, MyShopPage.route, mine: _shop());
    expect(find.text('25/12/2026 à 10:15'), findsOneWidget);
    expect(find.text('Article retiré par BurkiBuy'), findsOneWidget);
    expect(find.text('Stock bas'), findsOneWidget);
    expect(find.byKey(const ValueKey('step-Boutique vérifiée')), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await pump(tester, MyShopPage.route, mine: _shop(status: 'suspended'));
    expect(find.textContaining('Produits interdits'), findsOneWidget);
    expect(find.byKey(const ValueKey('see-as-client')), findsNothing);
    await tester.tap(find.text('Écrire à BurkiBuy'));
    await tester.pumpAndSettle();
    expect(opened.single.path, '/22665258201');
  });

  testWidgets('Mes articles : motif du retrait, publication d’un brouillon', (tester) async {
    when(() => shops.publish(any())).thenAnswer((_) async {});
    await pump(tester, MyProductsPage.route, mine: _shop());
    expect(
      find.textContaining('Produit interdit sur BurkiBuy. Cet article ne peut pas', findRichText: true),
      findsOneWidget,
    );
    expect(find.text('Retiré par BurkiBuy'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('publish-p3')));
    await tester.pumpAndSettle();
    verify(() => shops.publish('p3')).called(1);
    await tester.tap(find.byKey(const ValueKey('filter-draft')));
    await tester.pumpAndSettle();
    verify(() => shops.myProducts(filter: 'draft', search: '')).called(1);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('Nouvel article d’un vendeur : sa boutique, son stock, ni adresse web ni famille', (tester) async {
    when(
      () => catalog.createProductFull(
        any(),
        choices: any(named: 'choices'),
        prices: any(named: 'prices'),
        features: any(named: 'features'),
        stock: any(named: 'stock'),
        threshold: any(named: 'threshold'),
        shopId: any(named: 'shopId'),
      ),
    ).thenThrow(const CatalogFailure('Un mot de l’article est refusé.'));
    await pump(tester, AdminProductEditorPage.sellerRouteFor(null), mine: _shop(), size: const Size(390, 2600));
    expect(find.text('Adresse web'), findsNothing);
    expect(find.text('Famille (facultatif)'), findsNothing);
    await tester.enterText(find.widgetWithText(TextFormField, 'Ex. Robe longue brodée'), 'Robe');
    await tester.enterText(find.byKey(const ValueKey('start-stock')), '8');
    await tester.tap(find.text('Créer l’article'));
    await tester.pumpAndSettle();
    verify(
      () => catalog.createProductFull(
        any(),
        choices: any(named: 'choices'),
        prices: any(named: 'prices'),
        features: any(named: 'features'),
        stock: 8,
        shopId: _shopId,
      ),
    ).called(1);
    expect(find.text('Un mot de l’article est refusé.'), findsOneWidget);
  });

  testWidgets('Badge : pièce demandée, envoi, demande en cours', (tester) async {
    when(
      () => shops.requestBadge(
        any(),
        type: any(named: 'type'),
        documents: any(named: 'documents'),
        legalName: any(named: 'legalName'),
        rccm: any(named: 'rccm'),
        ifu: any(named: 'ifu'),
      ),
    ).thenAnswer((_) async {});
    final router = await pump(tester, MyShopPage.route, mine: _shop(badge: 'rejected'));
    router.push(BadgePage.route).ignore();
    await tester.pumpAndSettle();
    expect(find.text('La photo est floue'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('send-badge')));
    await tester.pumpAndSettle();
    expect(find.textContaining('recto de votre pièce'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('doc-id_front')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Prendre une photo'));
    await tester.pumpAndSettle();
    expect(find.text('Photo ajoutée'), findsOneWidget);
    when(() => shops.myShop()).thenAnswer((_) async => _shop(badge: 'pending'));
    await tester.tap(find.byKey(const ValueKey('send-badge')));
    await tester.pumpAndSettle();
    final docs =
        verify(
              () => shops.requestBadge(
                _shopId,
                type: SellerType.individual,
                documents: captureAny(named: 'documents'),
              ),
            ).captured.single
            as Map<ShopDocument, PickedPhoto>;
    expect(docs.keys, [ShopDocument.idFront]);
    expect(find.text('Documents en cours de contrôle'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('Réglages : délai de retour borné, commission affichée, fermeture confirmée', (tester) async {
    when(() => shops.update(any(), any())).thenAnswer((_) async {});
    when(() => shops.close(any(), any())).thenAnswer((_) async {});
    final router = await pump(tester, MyShopPage.route, mine: _shop(rate: 8.00));
    router.push(ShopIdentityPage.route).ignore();
    await tester.pumpAndSettle();
    expect(find.textContaining('8 % du prix'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('return-days')), '3');
    await tester.tap(find.byKey(const ValueKey('shop-save')));
    await tester.pumpAndSettle();
    expect(find.text('Entre 7 et 90 jours.'), findsOneWidget);
    verifyNever(() => shops.update(any(), any()));
    await tester.enterText(find.byKey(const ValueKey('return-days')), '');
    await tester.tap(find.byKey(const ValueKey('close-shop')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('close-word')), 'FERMER');
    await tester.tap(find.byKey(const ValueKey('close-confirm')));
    await tester.pumpAndSettle();
    verify(() => shops.close(_shopId, 'FERMER')).called(1);
    expect(find.text('accueil'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('Boutique publique : seulement ses articles, catégories, signalement', (tester) async {
    when(
      () => shops.report(
        any(),
        any(),
        details: any(named: 'details'),
        productId: any(named: 'productId'),
      ),
    ).thenAnswer((_) async {});
    await pump(tester, PublicShopPage.routeFor(_shopId));
    expect(find.byIcon(Icons.verified), findsOneWidget);
    expect(find.text('Retrait Belleville'), findsOneWidget);
    expect(find.text('Retour 14 jours'), findsOneWidget);
    expect(find.text('Robe longue brodée'), findsOneWidget);
    expect(find.text('T-shirt BurkiBuy'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('shop-cat-h')));
    await tester.pumpAndSettle();
    expect(find.text('Robe longue brodée'), findsNothing);
    // Le reste est dans « Informations ».
    await tester.tap(find.byKey(const ValueKey('shop-info')));
    await tester.pumpAndSettle();
    expect(find.text('Boutique vérifiée'), findsOneWidget);
    expect(find.text('Possible à Belleville, Bobo-Dioulasso'), findsOneWidget);
    expect(find.text('Acceptés pendant 14 jours'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('report-shop')));
    await tester.tap(find.byKey(const ValueKey('report-shop')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('reason-other')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('send-report')));
    await tester.pump();
    expect(find.text('Décrivez le problème.'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('report-details')), 'Prix trompeur');
    await tester.tap(find.byKey(const ValueKey('send-report')));
    await tester.pumpAndSettle();
    verify(() => shops.report(_shopId, ReportReason.other, details: 'Prix trompeur')).called(1);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('Boutique publique : catégories principales, types, bannière et avis', (tester) async {
    when(() => shops.page(any())).thenAnswer(
      (_) async => ShopPageInfo.fromJson({
        'banner': 'boutiques/$_shopId/a.jpg',
        'rating': 4.5,
        'reviews': 2,
        'avis': [
          {
            'id': 'r1',
            'rating': 5,
            'comment': 'Belle robe.',
            'author': 'Mariam S.',
            'created_at': '2026-12-20T10:00:00Z',
            'product': 'Robe longue brodée',
          },
        ],
      }),
    );
    await pump(tester, PublicShopPage.routeFor(_shopId));
    expect(find.byType(ShopBanner), findsOneWidget);
    expect(find.text('4,5'), findsOneWidget);
    expect(find.text('2 articles'), findsOneWidget);
    // Un type n'est jamais un onglet : il apparaît sous sa catégorie.
    expect(find.byKey(const ValueKey('shop-cat-fr')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('shop-cat-h')));
    await tester.pumpAndSettle();
    expect(find.text('1 article'), findsOneWidget);
    // La recherche porte sur toute la boutique.
    await tester.enterText(find.byKey(const ValueKey('shop-search')), 'robe');
    await tester.pumpAndSettle();
    expect(find.text('Robe longue brodée'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('shop-info')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('shop-reviews')));
    await tester.pumpAndSettle();
    expect(find.text('Belle robe.'), findsOneWidget);
  });

  test('Boutique publique : catégories principales comptées avec leurs types', () {
    final groups = shopGroups(
      ShopCatalog(
        categories: const [
          ShopCategory(id: 'm', slug: 'mode', name: 'Mode', position: 2),
          ShopCategory(id: 'b', slug: 'beaute', name: 'Beauté', position: 1),
          ShopCategory(id: 'mr', slug: 'robes', name: 'Robes', parentId: 'm'),
          ShopCategory(id: 'mc', slug: 'chemises', name: 'Chemises', parentId: 'm'),
        ],
        products: [
          _product('1', 'A', 1, 'mr', _seller),
          _product('2', 'B', 1, 'mc', _seller),
          _product('3', 'C', 1, 'mc', _seller),
          _product('4', 'D', 1, 'b', _seller),
        ],
        fetchedAt: DateTime(2026, 12, 25),
      ),
    );
    expect([for (final g in groups) (g.root.name, g.count)], [('Beauté', 1), ('Mode', 3)]);
    expect([for (final (c, n) in groups.last.types) (c.name, n)], [('Chemises', 2), ('Robes', 1)]);
  });

  // Lot 4.
  testWidgets('Ma boutique (lot 4) : trois groupes et leurs valeurs, options coupées cachées', (tester) async {
    await pump(tester, MyShopPage.route, mine: _bannerShop('on'));
    expect(find.text('Vendre'), findsOneWidget);
    expect(find.textContaining('3 articles jusqu’au'), findsOneWidget);
    expect(find.text('1 code actif'), findsOneWidget);
    expect(find.text('2 sans réponse'), findsOneWidget);
    expect(find.text('12, dont 4 déjà revenus'), findsOneWidget);
    expect(find.text('Aide aux vendeurs'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    when(options.options).thenAnswer((_) async => const ShopOptions(enabled: {'pause'}));
    await pump(tester, MyShopPage.route, mine: _bannerShop('off'));
    for (final k in ['my-promotions', 'my-codes', 'my-banner']) {
      expect(find.byKey(ValueKey(k)), findsNothing);
    }
  });

  testWidgets('Pause (lot 4) : depuis les réglages, puis réouverture depuis Ma boutique', (tester) async {
    when(() => options.pause(any(), any())).thenAnswer((_) async {});
    await pump(tester, ShopSettingsPage.route, mine: _shop());
    await tester.tap(find.byKey(const ValueKey('settings-pause')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('pause-message')), 'Je suis en voyage.');
    await tester.tap(find.byKey(const ValueKey('pause-save')));
    await tester.pumpAndSettle();
    final call = verify(() => options.pause(captureAny(), captureAny())).captured;
    expect((call.first as DateTime).isAfter(DateTime.now()), isTrue);
    expect(call.last, 'Je suis en voyage.');
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpWidget(const SizedBox());
    when(options.options).thenAnswer(
      (_) async => ShopOptions(pausedUntil: DateTime.now().add(const Duration(days: 3)), enabled: {'pause'}),
    );
    await pump(tester, MyShopPage.route, mine: _shop());
    expect(find.textContaining('Personne ne peut commander'), findsOneWidget);
    expect(find.byKey(const ValueKey('pause-end')), findsOneWidget);
  });

  testWidgets('Horaires (lot 4) : enregistrés tels que réglés', (tester) async {
    when(() => options.update(any())).thenAnswer((_) async {});
    final router = await pump(tester, ShopSettingsPage.route, mine: _shop());
    router.push(ShopHoursPage.route).ignore();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('hours-save')));
    await tester.pumpAndSettle();
    final sent = verify(() => options.update(captureAny())).captured.single as Map<String, Object?>;
    expect((sent['opening']! as Map)['1'], ['08:00', '19:00']);
    expect((sent['opening']! as Map)['7'], isNull);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('Promotion (lot 4) : une réduction sur plusieurs articles', (tester) async {
    when(options.promotions).thenAnswer((_) async => const []);
    when(
      () => options.createPromotion(
        kind: any(named: 'kind'),
        value: any(named: 'value'),
        productIds: any(named: 'productIds'),
        startsAt: any(named: 'startsAt'),
        endsAt: any(named: 'endsAt'),
      ),
    ).thenAnswer((_) async => 2);
    await pump(tester, ShopPromotionsPage.route, mine: _shop());
    await tester.tap(find.byKey(const ValueKey('promo-new')).first);
    await tester.pumpAndSettle();
    // Un article retiré par BurkiBuy n'est pas proposé.
    expect(find.byKey(const ValueKey('promo-product-p0')), findsNothing);
    await tester.tap(find.text('−30 %'));
    await tester.tap(find.byKey(const ValueKey('promo-product-p1')));
    await tester.tap(find.byKey(const ValueKey('promo-product-p2')));
    await tester.pumpAndSettle();
    expect(find.text('2 choisis'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('promo-save')));
    await tester.pumpAndSettle();
    verify(
      () => options.createPromotion(
        kind: 'percent',
        value: 30,
        productIds: ['p1', 'p2'],
        endsAt: any(named: 'endsAt'),
      ),
    ).called(1);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('Code de réduction (lot 4) : créé, à la charge du vendeur', (tester) async {
    when(options.codes).thenAnswer((_) async => const []);
    when(() => options.saveCode(any())).thenAnswer((_) async {});
    await pump(tester, ShopCodesPage.route, mine: _shop());
    await tester.tap(find.byKey(const ValueKey('code-new')).first);
    await tester.pumpAndSettle();
    expect(find.textContaining('à votre charge'), findsWidgets);
    await tester.enterText(find.byKey(const ValueKey('code-name')), 'AWA10');
    await tester.enterText(find.byKey(const ValueKey('code-value')), '10');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('code-save')));
    await tester.tap(find.byKey(const ValueKey('code-save')));
    await tester.pumpAndSettle();
    final c = verify(() => options.saveCode(captureAny())).captured.single as ShopCode;
    expect((c.code, c.kind, c.value), ('AWA10', 'percent', 10));
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('Mes clients (lot 4) : achats, jamais un numéro', (tester) async {
    when(
      () => options.customers(
        search: any(named: 'search'),
        sort: any(named: 'sort'),
      ),
    ).thenThrow(const CatalogFailure('Panne'));
    await pump(tester, ShopCustomersPage.route, mine: _shop());
    expect(find.textContaining('Panne'), findsOneWidget);
  });

  testWidgets('Ma bannière (lot 4) : cinq modèles, réservée ou coupée', (tester) async {
    await pump(tester, ShopBannerPage.route, mine: _bannerShop('on'), size: const Size(390, 3600));
    for (final t in ['promo', 'new', 'star', 'holiday', 'notice']) {
      expect(find.byKey(ValueKey('template-$t')), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('template-delivery')), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await pump(tester, ShopBannerPage.route, mine: _bannerShop('verified_only'));
    expect(find.text('Réservée aux boutiques vérifiées'), findsOneWidget);
  });

  testWidgets('Boutique en pause (lot 4) : message, retour annoncé, alerte demandée', (tester) async {
    when(() => options.alertReopening(any())).thenAnswer((_) async {});
    when(() => shops.seller(any())).thenAnswer(
      (_) async => ShopSeller.fromJson({
        ..._seller.toJson(),
        'paused_until': DateTime.now().add(const Duration(days: 4)).toUtc().toIso8601String(),
        'pause_message': 'Fermé pour les fêtes.',
      }),
    );
    await pump(tester, PublicShopPage.routeFor(_shopId));
    expect(find.text('Fermé pour les fêtes.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('alert-reopening')));
    await tester.pumpAndSettle();
    verify(() => options.alertReopening(_shopId)).called(1);
    expect(find.text('Vous serez prévenu'), findsOneWidget);
  });

  test('Horaires (lot 4) : état et résumé lisibles', () {
    final o = _options.opening!;
    expect(o.summary, 'Lundi à samedi, 8 h à 19 h');
    expect(o.state(DateTime(2026, 12, 30, 10)).label, 'Ouverte, ferme à 19 h');
    expect(o.state(DateTime(2027, 1, 2, 20)).label, 'Fermée, ouvre lundi à 8 h');
    expect(
      o.state(DateTime(2026, 12, 31, 20), [(date: DateTime(2027), label: 'Jour de l’an')]).label,
      'Fermée, ouvre samedi à 8 h',
    );
  });

  testWidgets('Boutique fermée ou suspendue : message clair', (tester) async {
    when(() => shops.seller(any())).thenAnswer((_) async => null);
    await pump(tester, PublicShopPage.routeFor('22222222-2222-4222-8222-222222222222'));
    expect(find.text('Boutique indisponible'), findsOneWidget);
  });

  test('taux et boutique : lecture, copie hors connexion', () {
    expect(rateLabel(8.00), '8 %');
    expect(rateLabel(7.50), '7,5 %');
    expect(ShopSeller.fromJson(_seller.toJson()).verified, isTrue);
    final p = ShopProduct.fromJson(
      jsonDecode(jsonEncode(_product('p1', 'Robe', 1, 'f', _seller).toJson())) as Map<String, dynamic>,
    );
    expect(p.seller?.place, 'Belleville, Bobo-Dioulasso');
  });
}

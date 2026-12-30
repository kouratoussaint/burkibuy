import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/features/orders/presentation/checkout_page.dart' show deliveryFeeProvider;
import 'package:burkibuy/features/profile/data/profile_repository.dart' show Address;
import 'package:burkibuy/features/profile/presentation/profile_providers.dart' show addressesProvider;
import 'package:burkibuy/features/catalog/data/shop_repository.dart';
import 'package:burkibuy/features/catalog/presentation/shop/shop_widgets.dart' show catalogImageLoaderProvider;
import 'package:burkibuy/design_system/components/mm_toast.dart';
import 'package:burkibuy/features/cart/data/cart_repository.dart';
import 'package:burkibuy/features/cart/data/cart_rules.dart';
import 'package:burkibuy/features/cart/presentation/cart_page.dart';
import 'package:burkibuy/features/catalog/domain/shop_models.dart';
import 'package:burkibuy/features/catalog/presentation/shop/shop_providers.dart';
import 'package:burkibuy/features/pricing/presentation/quote_widgets.dart';

import '../catalog/shop_test_data.dart';

class _Repo extends Mock implements CartRepository {}

class _Shop extends Mock implements ShopRepository {}

class _Catalog extends ShopCatalogNotifier {
  @override
  Future<ShopCatalog> build() async => ShopCatalog.fromJson(shopCatalogJson);
}

Map<String, dynamic> _quote(int total) => {
  'rule_set': {'version_no': 1, 'is_sample': true},
  'quantity': 1,
  'articles_fcfa': total,
  'setup_fcfa': 0,
  'discount_percent': 0,
  'discount_fcfa': 0,
  'minimum_adjustment_fcfa': 0,
  'total_fcfa': total,
  'unit_fcfa': total,
};

/// Réponse de get_cart (forme du test pgTAP 13).
final _cartJson = <String, dynamic>{
  'items': [
    {
      'id': 'i1',
      'product_id': 'p-ts',
      'product_name': 'T-shirt unisexe',
      'title': 'Maillot BF',
      'creation_version_id': 'cv1',
      'template_version_id': null,
      'techniques': {'poitrine': 'sublimation'},
      'lines': [
        {'variant_id': 'v3', 'quantity': 1, 'size': 'L', 'color_name': 'Noir'},
      ],
      'zones': [
        {
          'zone_code': 'poitrine',
          'zone_name': 'Poitrine',
          'techniques': [
            {'code': 'sublimation', 'name': 'Sublimation'},
            {'code': 'dtf', 'name': 'DTF'},
          ],
        },
      ],
      'quote': _quote(6812),
      'error': null,
    },
    {
      'id': 'i2',
      'product_id': 'p-ts',
      'product_name': 'T-shirt unisexe',
      'title': 'T-shirt uni',
      'creation_version_id': null,
      'template_version_id': 'tv1',
      'techniques': {},
      'lines': [
        {'variant_id': 'v1', 'quantity': 2, 'size': 'M', 'color_name': 'Blanc'},
      ],
      'zones': [],
      'quote': null,
      'error': 'Variante indisponible pour cet article.',
    },
  ],
  'total_fcfa': 6812,
  'is_sample': true,
  'complete': false,
};

String _plain(String s) => s.replaceAll(RegExp(r'[\u00A0\u202F]'), ' ');

void main() {
  late _Repo repo;
  final shop = _Shop();
  setUpAll(() => registerFallbackValue(<({String variantId, int quantity})>[]));
  setUp(() {
    repo = _Repo();
    when(
      () => repo.update(
        any(),
        lines: any(named: 'lines'),
        techniques: any(named: 'techniques'),
      ),
    ).thenAnswer((_) async {});
    when(() => repo.remove(any())).thenAnswer((_) async {});
    when(() => shop.publicUrl(any())).thenReturn('https://cdn.test/x.webp');
  });
  tearDown(MmToast.hide);

  Future<void> pump(WidgetTester tester, Cart cart, {List<Address> addresses = const []}) async {
    when(() => repo.get()).thenAnswer((_) async => cart);
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cartRepositoryProvider.overrideWithValue(repo),
          shopCatalogProvider.overrideWith(_Catalog.new),
          shopRepositoryProvider.overrideWithValue(shop),
          addressesProvider.overrideWith((ref) async => addresses),
          deliveryLeadProvider.overrideWith((ref) async => (byCity: const {'Ouagadougou': 6}, fallback: 24)),
          deliveryFeeProvider.overrideWith((ref, city) async => 1000),
          catalogImageLoaderProvider.overrideWithValue(
            (url, {required fit, required decodeWidth, required placeholder}) => placeholder,
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(body: CartView(title: 'Panier')),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('commande minimum (lot 5) : ce qui manque, la commande attend', (tester) async {
    Cart cart(int min) => Cart.fromJson({
      'items': [
        {
          'id': 'i9',
          'product_id': 'p-ts',
          'product_name': 'T-shirt unisexe',
          'title': 'T-shirt unisexe',
          'lines': [
            {'variant_id': 'v1', 'quantity': 1, 'size': 'M'},
          ],
          'quote': {
            'rule_set': null,
            'quantity': 1,
            'articles_fcfa': 4000,
            'setup_fcfa': 0,
            'total_fcfa': 4000,
            'unit_fcfa': 4000,
          },
        },
      ],
      'total_fcfa': 4000,
      'is_sample': false,
      'complete': true,
      'rules': {'min_shop': min, 'free_min': null, 'free_cities': <String>[]},
    });
    FilledButton order() => tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Commander'));
    await pump(tester, cart(5000));
    expect(find.textContaining('Commande minimum', findRichText: true), findsOneWidget);
    expect(order().onPressed, isNull);
    expect(find.text('Ajouter un article'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await pump(tester, cart(4000));
    expect(find.textContaining('Commande minimum', findRichText: true), findsNothing);
    expect(order().onPressed, isNotNull);
  });

  test('règles du panier : rien à compléter pour une boutique en pause ; partage de la remise', () {
    const rules = CartRules(minShop: 2000, freeMin: 25000, freeCities: ['Ouagadougou']);
    expect((rules.missingMin(0), rules.missingMin(1200)), (0, 800));
    expect(rules.missingFree('Ouagadougou', 0), isNull);
    expect((rules.missingFree(' ouagadougou ', 20000), rules.missingFree('Ouagadougou', 25000)), (5000, 0));
    expect(rules.missingFree('Koudougou', 30000), isNull);
    expect(shareDiscount([1000, 2000], 100), [33, 67]);
    expect(shareDiscount([1000, 2000], 100, only: 1), [0, 100]);
  });

  test('panier lu tel que renvoyé par le serveur', () {
    final c = Cart.fromJson(_cartJson);
    expect((c.items.length, c.totalFcfa, c.isSample, c.complete), (2, 6812, true, false));
    expect(c.items.first.lines.single.label, 'L · Noir');
    expect(c.items.first.zones.single.techniques.map((t) => t.name), ['Sublimation', 'DTF']);
    expect(c.items.last.quote, isNull);
  });

  testWidgets('panier vide', (tester) async {
    await pump(tester, Cart.empty);
    expect(find.text('Votre panier est vide'), findsOneWidget);
  });

  testWidgets('lignes chiffrées, motif d’une ligne non chiffrée, total et commande inactive', (tester) async {
    await pump(tester, Cart.fromJson(_cartJson));
    expect(find.text('Maillot BF'), findsOneWidget);
    expect(find.text('L · Noir × 1'), findsOneWidget);
    expect(find.text('Variante indisponible pour cet article.'), findsOneWidget);
    expect(find.text(sampleTariffMessage), findsOneWidget, reason: 'signalé une seule fois');
    final texts = tester.widgetList<Text>(find.byType(Text)).map((t) => _plain(t.data ?? '')).toList();
    expect(texts.where((t) => t.contains('6 812 F')).length, greaterThanOrEqualTo(2));
    final order = tester.widget<FilledButton>(find.byKey(const ValueKey('cart-order')));
    expect(order.onPressed, isNull, reason: 'une ligne non chiffrée bloque la commande');
  });

  testWidgets('technique changée puis quantités réparties : revalidées par le serveur', (tester) async {
    await pump(tester, Cart.fromJson(_cartJson));
    await tester.tap(find.text('Sublimation'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('DTF').last);
    await tester.pumpAndSettle();
    verify(() => repo.update('i1', lines: [(variantId: 'v3', quantity: 1)], techniques: {'poitrine': 'dtf'})).called(1);

    await tester.tap(find.text('Tailles et quantités').first);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: find.byKey(const ValueKey('qty-v3')), matching: find.byTooltip('Augmenter la quantité')),
    );
    await tester.pump();
    await tester.tap(find.text('Valider (2 articles)'));
    await tester.pumpAndSettle();
    verify(() => repo.update('i1', lines: [(variantId: 'v3', quantity: 2)])).called(1);

    await tester.tap(find.byTooltip('Retirer du panier').first);
    await tester.pumpAndSettle();
    verify(() => repo.remove('i1')).called(1);
  });

  testWidgets('deux vendeurs : une carte et une livraison chacun, total commun', (tester) async {
    Map<String, dynamic> item(String id, String name, int price, Map<String, dynamic> shop) => {
      'id': id,
      'product_id': 'p-$id',
      'product_name': name,
      'title': name,
      'lines': [
        {'variant_id': 'v$id', 'quantity': 1},
      ],
      'quote': {..._quote(price), 'rule_set': null},
      'shop': shop,
    };
    await pump(
      tester,
      Cart.fromJson({
        'items': [
          item('1', 'Bouilloire', 12500, {'id': 's1', 'name': 'Faso Électro', 'city': 'Ouagadougou', 'verified': true}),
          item('2', 'Robe', 18000, {'id': 's2', 'name': 'Awa Mode', 'city': 'Bobo-Dioulasso'}),
        ],
        'total_fcfa': 30500,
        'is_sample': false,
        'complete': true,
      }),
      addresses: const [Address(id: 'a', label: 'Maison', city: 'Ouagadougou', isDefault: true)],
    );
    expect(find.textContaining('2 articles chez 2 vendeurs'), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('cart-s2')), matching: find.text('Robe')), findsOneWidget);
    expect(find.text('Vérifiée'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^Livré .+ à Ouagadougou$')), findsNWidgets(2));
    expect(find.textContaining('2 livraisons'), findsWidgets);
    expect(_plain(tester.widget<Text>(find.byKey(const ValueKey('cart-total'))).data!), '32 500 F');
  });

  testWidgets('article de la boutique : quantité, économie des promotions, barre de commande', (tester) async {
    await pump(
      tester,
      Cart.fromJson({
        'items': [
          {
            'id': 'i9',
            'product_id': 'p-ts',
            'product_name': 'T-shirt unisexe',
            'title': 'T-shirt unisexe',
            'creation_version_id': null,
            'template_version_id': null,
            'lines': [
              {'variant_id': 'v1', 'quantity': 1, 'size': 'M', 'color_name': 'Blanc'},
            ],
            'quote': {..._quote(4000), 'rule_set': null, 'promo_savings_fcfa': 1000},
            'error': null,
          },
        ],
        'total_fcfa': 4000,
        'is_sample': false,
        'complete': true,
      }),
    );
    expect(find.text('Panier (1)'), findsOneWidget);
    expect(find.text('Blanc · M'), findsOneWidget);
    expect(find.textContaining('Vous économisez'), findsOneWidget);
    expect(find.text('BurkiBuy'), findsOneWidget, reason: 'vendeur');
    expect(find.text('Livraison selon votre ville'), findsOneWidget, reason: 'aucune adresse');
    expect(_plain(tester.widget<Text>(find.byKey(const ValueKey('cart-total'))).data!), '4 000 F');
    await tester.tap(find.byTooltip('Augmenter la quantité'));
    await tester.pumpAndSettle();
    verify(() => repo.update('i9', lines: [(variantId: 'v1', quantity: 2)])).called(1);
  });

  testWidgets('feuille « Modifier l’article » (VC) : changer de couleur ajuste la taille, puis enregistrer', (
    tester,
  ) async {
    await pump(
      tester,
      Cart.fromJson({
        'items': [
          {
            'id': 'i9',
            'product_id': 'p-ts',
            'product_name': 'T-shirt unisexe',
            'title': 'T-shirt unisexe',
            'creation_version_id': null,
            'template_version_id': null,
            'lines': [
              {'variant_id': 'v1', 'quantity': 2, 'size': 'M', 'color_name': 'Blanc'},
            ],
            'quote': {..._quote(8000), 'rule_set': null},
            'error': null,
          },
        ],
        'total_fcfa': 8000,
        'is_sample': false,
        'complete': true,
      }),
    );
    await tester.tap(find.text('Blanc · M'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Taille L, indisponible'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('edit-couleur-Noir')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('edit-save')));
    await tester.pumpAndSettle();
    verify(() => repo.update('i9', lines: [(variantId: 'v3', quantity: 2)])).called(1);
  });
}

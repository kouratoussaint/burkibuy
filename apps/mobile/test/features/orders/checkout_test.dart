import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/features/cart/data/cart_repository.dart';
import 'package:burkibuy/features/cart/presentation/cart_page.dart';
import 'package:burkibuy/features/catalog/data/catalog_repository.dart';
import 'package:burkibuy/features/orders/data/orders_repository.dart';
import 'package:burkibuy/features/catalog/presentation/shop/shop_widgets.dart'
    show PillButton, catalogImageLoaderProvider;
import 'package:burkibuy/features/catalog/data/shop_repository.dart';
import 'package:burkibuy/features/orders/presentation/checkout_page.dart';
import 'package:burkibuy/features/orders/presentation/my_orders_section.dart';
import 'package:burkibuy/features/profile/data/profile_repository.dart';
import 'package:burkibuy/features/profile/presentation/profile_providers.dart';
import 'package:burkibuy/core/supabase/providers.dart' show isGuestProvider;
import 'package:burkibuy/features/auth/presentation/guest_widgets.dart';
import 'package:burkibuy/features/catalog/domain/shop_models.dart';
import 'package:burkibuy/features/catalog/presentation/shop/shop_providers.dart';

import 'package:burkibuy/features/payments/mobile_money.dart';
import 'package:burkibuy/features/payments/mobile_money_widgets.dart';
import 'package:burkibuy/features/loyalty/data/loyalty_repository.dart';
import 'package:burkibuy/features/notifications/data/notifications_repository.dart';
import 'package:burkibuy/features/notifications/presentation/notifications_page.dart'
    show notificationsRepositoryProvider;

import '../catalog/shop_test_data.dart';

class _Notifs extends Mock implements NotificationsRepository {}

class _Catalog extends ShopCatalogNotifier {
  @override
  Future<ShopCatalog> build() async => ShopCatalog.fromJson(shopCatalogJson);
}

final _shopCart = Cart.fromJson({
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
      'quote': {
        'rule_set': null,
        'quantity': 1,
        'articles_fcfa': 4000,
        'setup_fcfa': 0,
        'total_fcfa': 4000,
        'unit_fcfa': 4000,
      },
      'error': null,
    },
  ],
  'total_fcfa': 4000,
  'is_sample': false,
  'complete': true,
});

class _Orders extends Mock implements OrdersRepository {}

class _Carts extends Mock implements CartRepository {}

class _Profiles extends Mock implements ProfileRepository {}

class _Shop extends Mock implements ShopRepository {}

final _cart = Cart.fromJson({
  'items': [
    {
      'id': 'i1',
      'product_id': 'p',
      'product_name': 'T-shirt',
      'title': 'Maillot BF',
      'creation_version_id': 'cv1',
      'lines': [
        {'variant_id': 'v1', 'quantity': 1, 'size': 'M'},
      ],
      'quote': {
        'rule_set': {'version_no': 2, 'is_sample': true},
        'quantity': 1,
        'articles_fcfa': 5312,
        'setup_fcfa': 1000,
        'total_fcfa': 6312,
        'unit_fcfa': 6312,
      },
    },
  ],
  'total_fcfa': 6312,
  'is_sample': true,
  'complete': true,
});

const _addresses = [
  Address(
    id: 'a1',
    label: 'Maison',
    city: 'Bobo-Dioulasso',
    district: 'Sarfalao',
    landmark: 'Portail bleu',
    isDefault: true,
  ),
  Address(id: 'a2', label: 'Bureau', city: 'Ouagadougou', district: 'Gounghin'),
];

String _plain(String s) => s.replaceAll(RegExp(r'[\u00A0\u202F]'), ' ');

void main() {
  late _Orders orders;
  late _Carts carts;
  final shop = _Shop();
  when(() => shop.publicUrl(any())).thenReturn('https://cdn.test/x.webp');
  setUpAll(() => registerFallbackValue(Fulfillment.pickup));
  setUp(() {
    orders = _Orders();
    carts = _Carts();
    when(() => carts.get()).thenAnswer((_) async => _cart);
    when(orders.settings).thenAnswer((_) async => const CheckoutSettings(deliveryEnabled: true, pickupEnabled: true));
    when(() => orders.deliveryFee('Bobo-Dioulasso')).thenAnswer((_) async => 2500);
    when(() => orders.deliveryFee('Ouagadougou')).thenAnswer((_) async => 1000);
  });

  Future<void> pump(WidgetTester tester, Widget child, {List<MobileMoneyMethod> methods = const []}) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ordersRepositoryProvider.overrideWithValue(orders),
          cartRepositoryProvider.overrideWithValue(carts),
          addressesProvider.overrideWith((ref) async => _addresses),
          citiesProvider.overrideWith((ref) async => const <String>[]),
          mobileMoneyMethodsProvider.overrideWith((ref) async => methods),
          deliveryLeadProvider.overrideWith((ref) async => (byCity: const {'Ouagadougou': 6}, fallback: 24)),
          shopCatalogProvider.overrideWith(_Catalog.new),
          availableStockProvider.overrideWith((ref, _) async => null),
          shopRepositoryProvider.overrideWithValue(shop),
          catalogImageLoaderProvider.overrideWithValue(
            (url, {required fit, required decodeWidth, required placeholder}) => placeholder,
          ),
        ],
        child: MaterialApp(home: child),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder validate() => find.text('Confirmer la commande');
  String total(WidgetTester tester) => _plain(tester.widget<Text>(find.byKey(const ValueKey('checkout-total'))).data!);

  testWidgets('articles modifiables (VC) : quantité, retrait avec « Annuler »', (tester) async {
    when(() => carts.get()).thenAnswer((_) async => _shopCart);
    when(() => carts.update(any(), lines: any(named: 'lines'))).thenAnswer((_) async {});
    when(() => carts.remove(any())).thenAnswer((_) async {});
    when(
      () => carts.addArticle(
        productId: any(named: 'productId'),
        lines: any(named: 'lines'),
      ),
    ).thenAnswer((_) async {});
    await pump(tester, const CheckoutPage());
    expect(find.text('Articles (1)'), findsWidgets);
    expect(find.text('Blanc · M'), findsOneWidget);
    await tester.tap(find.byTooltip('Augmenter la quantité'));
    await tester.pumpAndSettle();
    verify(() => carts.update('i9', lines: [(variantId: 'v1', quantity: 2)])).called(1);
    await tester.tap(find.byTooltip('Retirer T-shirt unisexe'));
    await tester.pumpAndSettle();
    verify(() => carts.remove('i9')).called(1);
    expect(find.text('« T-shirt unisexe » retiré de la commande.'), findsOneWidget);
    await tester.tap(find.widgetWithText(SnackBarAction, 'Annuler'));
    await tester.pumpAndSettle();
    verify(() => carts.addArticle(productId: 'p-ts', lines: [(variantId: 'v1', quantity: 1)])).called(1);
  });

  testWidgets('commande vide : message et confirmation impossible', (tester) async {
    when(() => carts.get()).thenAnswer((_) async => Cart.empty);
    await pump(tester, const CheckoutPage());
    expect(find.text('Votre commande est vide'), findsOneWidget);
    expect(find.text('Continuer mes achats'), findsOneWidget);
    expect(tester.widget<PillButton>(find.widgetWithText(PillButton, 'Confirmer la commande')).onPressed, isNull);
  });

  testWidgets('livraison : adresse par défaut, frais de la ville, total, commande confirmée', (tester) async {
    when(
      () => orders.place(
        idempotencyKey: any(named: 'idempotencyKey'),
        fulfillment: any(named: 'fulfillment'),
        addressId: any(named: 'addressId'),
        note: any(named: 'note'),
        expectedTotalFcfa: any(named: 'expectedTotalFcfa'),
      ),
    ).thenAnswer(
      (_) async => (
        id: 'o1',
        number: 'BB-000001',
        totalFcfa: 8812,
        deliveryFcfa: 0,
        replayed: false,
        parts: 1,
        payNow: const <PayNowPart>[],
      ),
    );
    await pump(tester, const CheckoutPage());
    expect(total(tester), '8 812 F');
    expect(find.text('Maison, Bobo-Dioulasso'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('address-change')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bureau, Ouagadougou'));
    await tester.pumpAndSettle();
    expect(total(tester), '7 312 F');

    await tester.enterText(find.widgetWithText(TextField, 'Note (facultatif)'), 'Après 17 h');
    await tester.tap(validate());
    await tester.pumpAndSettle();
    verify(
      () => orders.place(
        idempotencyKey: any(named: 'idempotencyKey'),
        fulfillment: Fulfillment.delivery,
        addressId: 'a2',
        note: 'Après 17 h',
        expectedTotalFcfa: 7312,
      ),
    ).called(1);
    expect(find.text('Commande BB-000001 reçue'), findsOneWidget);
  });

  testWidgets('code promo (C3) : refus expliqué, remise appliquée au total, code envoyé', (tester) async {
    when(() => orders.checkPromoCode('FAUX')).thenThrow(const CatalogFailure('Ce code promo n\'existe pas.'));
    when(() => orders.checkPromoCode('TABASKI25'))
        .thenAnswer((_) async => (code: 'TABASKI25', discountFcfa: 1500, shopId: null, shop: null));
    when(
      () => orders.place(
        idempotencyKey: any(named: 'idempotencyKey'),
        fulfillment: any(named: 'fulfillment'),
        addressId: any(named: 'addressId'),
        note: any(named: 'note'),
        expectedTotalFcfa: any(named: 'expectedTotalFcfa'),
        promoCode: any(named: 'promoCode'),
      ),
    ).thenAnswer(
      (_) async => (
        id: 'o1',
        number: 'BB-000001',
        totalFcfa: 7312,
        deliveryFcfa: 0,
        replayed: false,
        parts: 1,
        payNow: const <PayNowPart>[],
      ),
    );
    await pump(tester, const CheckoutPage());
    expect(total(tester), '8 812 F');
    await tester.enterText(find.byKey(const ValueKey('promo-code')), 'FAUX');
    await tester.tap(find.byKey(const ValueKey('promo-apply')));
    await tester.pumpAndSettle();
    expect(find.text('Ce code promo n\'existe pas.'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('promo-code')), 'TABASKI25');
    await tester.tap(find.byKey(const ValueKey('promo-apply')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('promo-discount')), findsOneWidget);
    expect(total(tester), '7 312 F');
    await tester.tap(validate());
    await tester.pumpAndSettle();
    verify(
      () => orders.place(
        idempotencyKey: any(named: 'idempotencyKey'),
        fulfillment: Fulfillment.delivery,
        addressId: any(named: 'addressId'),
        note: any(named: 'note'),
        expectedTotalFcfa: 7312,
        promoCode: 'TABASKI25',
      ),
    ).called(1);
  });

  testWidgets('fidélité (FI-M-Validation) : points sur l’article choisi, code promo indisponible, points gagnés', (
    tester,
  ) async {
    Map<String, dynamic> item(
      String id,
      String pid,
      String name,
      String v,
      int unit,
      int qty,
      String color,
      String size,
    ) => {
      'id': id,
      'product_id': pid,
      'product_name': name,
      'title': name,
      'lines': [
        {'variant_id': v, 'quantity': qty, 'size': size, 'color_name': color},
      ],
      'quote': {
        'quantity': qty,
        'articles_fcfa': unit * qty,
        'total_fcfa': unit * qty,
        'unit_fcfa': unit,
        'variants': [
          {'variant_id': v, 'quantity': qty, 'unit_base_fcfa': unit},
        ],
      },
    };
    when(() => carts.get()).thenAnswer(
      (_) async => Cart.fromJson({
        'items': [
          item('i1', 'p1', 'T-shirt Burkina Fière', 'v1', 4000, 2, 'Noir', 'M'),
          item('i2', 'p2', 'T-shirt Ouaga Vibes', 'v2', 6000, 1, 'Blanc', 'L'),
        ],
        'total_fcfa': 14000,
        'is_sample': false,
        'complete': true,
      }),
    );
    when(
      () => orders.place(
        idempotencyKey: any(named: 'idempotencyKey'),
        fulfillment: any(named: 'fulfillment'),
        addressId: any(named: 'addressId'),
        note: any(named: 'note'),
        expectedTotalFcfa: any(named: 'expectedTotalFcfa'),
        promoCode: any(named: 'promoCode'),
        loyalty: any(named: 'loyalty'),
      ),
    ).thenAnswer(
      (_) async => (
        id: 'o1',
        number: 'BB-000002',
        totalFcfa: 13300,
        deliveryFcfa: 0,
        replayed: false,
        parts: 1,
        payNow: const <PayNowPart>[],
      ),
    );
    final summary = LoyaltySummary.fromJson({
      'enabled': true,
      'balance': 320,
      'completed_orders': 3,
      'can_spend': true,
      'config': const LoyaltyConfig().toJson(),
      'pending': <dynamic>[],
      'history': <dynamic>[],
    });
    tester.view.physicalSize = const Size(1080, 5000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ordersRepositoryProvider.overrideWithValue(orders),
          cartRepositoryProvider.overrideWithValue(carts),
          addressesProvider.overrideWith((ref) async => _addresses),
          citiesProvider.overrideWith((ref) async => const <String>[]),
          shopCatalogProvider.overrideWith(_Catalog.new),
          availableStockProvider.overrideWith((ref, _) async => null),
          shopRepositoryProvider.overrideWithValue(shop),
          catalogImageLoaderProvider.overrideWithValue(
            (url, {required fit, required decodeWidth, required placeholder}) => placeholder,
          ),
          myLoyaltyProvider.overrideWith((ref) async => summary),
        ],
        child: const MaterialApp(home: CheckoutPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(total(tester), '16 500 F');
    await tester.tap(find.byKey(const ValueKey('loyalty-toggle')));
    await tester.pumpAndSettle();
    expect(_plain(tester.widget<Text>(find.byKey(const ValueKey('loyalty-points'))).data!), '320');
    expect(find.textContaining('offert à 600 points'), findsOneWidget);
    expect(find.byKey(const ValueKey('loyalty-discount')), findsOneWidget);
    expect(find.byKey(const ValueKey('promo-blocked')), findsOneWidget);
    expect(total(tester), '13 300 F');
    expect(find.textContaining('15 points'), findsOneWidget);
    // L'autre article : au plus 400 points (4 000 F l'unité).
    await tester.tap(find.byKey(const ValueKey('loyalty-line-v1')));
    await tester.pumpAndSettle();
    expect(_plain(tester.widget<Text>(find.byKey(const ValueKey('loyalty-points'))).data!), '320');
    await tester.tap(find.byKey(const ValueKey('loyalty-line-v2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('loyalty-minus')));
    await tester.pumpAndSettle();
    expect(total(tester), '13 400 F');
    await tester.tap(validate());
    await tester.pumpAndSettle();
    verify(
      () => orders.place(
        idempotencyKey: any(named: 'idempotencyKey'),
        fulfillment: Fulfillment.delivery,
        addressId: any(named: 'addressId'),
        note: any(named: 'note'),
        expectedTotalFcfa: 13400,
        promoCode: null,
        loyalty: {'variant_id': 'v2', 'points': 310},
      ),
    ).called(1);
  });

  testWidgets('sans compte : coordonnées et adresse saisies, enregistrées avant la commande ; compte proposé', (
    tester,
  ) async {
    registerFallbackValue(const Address(label: '', city: ''));
    final profiles = _Profiles();
    when(
      () => profiles.updateProfile(
        firstName: any(named: 'firstName'),
        lastName: any(named: 'lastName'),
        whatsapp: any(named: 'whatsapp'),
      ),
    ).thenAnswer((_) async {});
    when(() => profiles.saveAddress(any(), makeDefault: any(named: 'makeDefault'))).thenAnswer((_) async => 'a9');
    final notifs = _Notifs();
    when(() => notifs.setContactEmail(any(), promotions: any(named: 'promotions'))).thenAnswer((_) async {});
    when(
      () => orders.place(
        idempotencyKey: any(named: 'idempotencyKey'),
        fulfillment: any(named: 'fulfillment'),
        addressId: any(named: 'addressId'),
        note: any(named: 'note'),
        expectedTotalFcfa: any(named: 'expectedTotalFcfa'),
      ),
    ).thenAnswer(
      (_) async => (
        id: 'o9',
        number: 'BB-000009',
        totalFcfa: 7312,
        deliveryFcfa: 0,
        replayed: false,
        parts: 1,
        payNow: const <PayNowPart>[],
      ),
    );
    tester.view.physicalSize = const Size(1080, 4400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ordersRepositoryProvider.overrideWithValue(orders),
          cartRepositoryProvider.overrideWithValue(carts),
          profileRepositoryProvider.overrideWithValue(profiles),
          addressesProvider.overrideWith((ref) async => const <Address>[]),
          profileProvider.overrideWith((ref) async => const Profile()),
          citiesProvider.overrideWith((ref) async => const <String>[]),
          isGuestProvider.overrideWithValue(true),
          notificationsRepositoryProvider.overrideWithValue(notifs),
        ],
        child: const MaterialApp(home: CheckoutPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Pas besoin de compte', findRichText: true), findsOneWidget);
    expect(tester.widget<PillButton>(find.byType(PillButton)).onPressed, isNull, reason: 'coordonnées manquantes');
    // Seul le numéro est obligatoire (D69) : un seul mot d'identité suffit.
    await tester.enterText(find.byKey(const ValueKey('checkout-name')), 'Zongo');
    await tester.enterText(find.byKey(const ValueKey('checkout-phone')), '70 12 34 56');
    await tester.enterText(find.byKey(const ValueKey('checkout-city')), 'Ouagadougou');
    await tester.enterText(find.byKey(const ValueKey('checkout-place')), 'Gounghin, près du marché');
    // D96 : e-mail facultatif et accord pour les offres (case décochée par défaut).
    expect(find.byKey(const ValueKey('checkout-email-offers')), findsNothing);
    await tester.enterText(find.byKey(const ValueKey('checkout-email')), 'awa.zongo@gmail.com');
    await tester.pumpAndSettle();
    expect(tester.widget<CheckboxListTile>(find.byKey(const ValueKey('checkout-email-offers'))).value, isFalse);
    await tester.tap(find.byKey(const ValueKey('checkout-email-offers')));
    await tester.pumpAndSettle();
    expect(total(tester), '7 312 F');
    await tester.tap(validate());
    await tester.pumpAndSettle();
    verify(() => notifs.setContactEmail('awa.zongo@gmail.com', promotions: true)).called(1);
    verify(() => profiles.updateProfile(lastName: 'Zongo', firstName: null, whatsapp: '+22670123456')).called(1);
    final saved = verify(() => profiles.saveAddress(captureAny(), makeDefault: true)).captured.single as Address;
    expect((saved.city, saved.district, saved.landmark), ('Ouagadougou', 'Gounghin', 'près du marché'));
    verify(
      () => orders.place(
        idempotencyKey: any(named: 'idempotencyKey'),
        fulfillment: Fulfillment.delivery,
        addressId: 'a9',
        note: any(named: 'note'),
        expectedTotalFcfa: 7312,
      ),
    ).called(1);
    expect(find.text('Commande BB-000009 reçue'), findsOneWidget);
    expect(find.byType(GuestAccountOffer), findsOneWidget);
    expect(find.text('Créez votre compte'), findsOneWidget);
  });

  testWidgets('fonction réservée : un invité voit la proposition de compte', (tester) async {
    var allowed = true;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [isGuestProvider.overrideWithValue(true)],
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () async =>
                  allowed = await requireAccount(context, ref, 'Créez un compte pour publier un avis.'),
              child: const Text('Donner mon avis'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Donner mon avis'));
    await tester.pumpAndSettle();
    expect(find.text('Créez un compte pour publier un avis.'), findsOneWidget);
    expect(find.text('Créer un compte'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(allowed, isFalse);
  });

  testWidgets('retrait sans frais ; nouvel essai après un refus avec la même clé', (tester) async {
    final keys = <String>[];
    var calls = 0;
    when(
      () => orders.place(
        idempotencyKey: any(named: 'idempotencyKey'),
        fulfillment: any(named: 'fulfillment'),
        addressId: any(named: 'addressId'),
        note: any(named: 'note'),
        expectedTotalFcfa: any(named: 'expectedTotalFcfa'),
      ),
    ).thenAnswer((inv) async {
      keys.add(inv.namedArguments[#idempotencyKey] as String);
      if (calls++ == 0) throw const CatalogFailure('Pas de connexion internet.');
      return (
        id: 'o1',
        number: 'BB-000002',
        totalFcfa: 6312,
        deliveryFcfa: 0,
        replayed: true,
        parts: 1,
        payNow: const <PayNowPart>[],
      );
    });
    await pump(tester, const CheckoutPage());
    await tester.tap(find.byKey(const ValueKey('mode-00000000-0000-4000-8000-000000000001-pickup')));
    await tester.pumpAndSettle();
    expect(find.text('Lieu de retrait communiqué par la boutique.'), findsOneWidget);
    expect(total(tester), '6 312 F');
    await tester.tap(validate());
    await tester.pumpAndSettle();
    expect(find.text('Pas de connexion internet.'), findsOneWidget);
    await tester.tap(validate());
    await tester.pumpAndSettle();
    expect(keys, hasLength(2));
    expect(keys.toSet(), hasLength(1), reason: 'même clé d’idempotence : aucun doublon possible');
    expect(find.text('Commande BB-000002 reçue'), findsOneWidget);
    verify(
      () => orders.place(
        idempotencyKey: any(named: 'idempotencyKey'),
        fulfillment: Fulfillment.pickup,
        note: any(named: 'note'),
        expectedTotalFcfa: 6312,
      ),
    ).called(2);
  });

  testWidgets('deux vendeurs : livraison chez l’un, retrait chez l’autre, payé en une fois', (tester) async {
    Map<String, dynamic> item(String id, String name, int price, Map<String, dynamic> shop) => {
      'id': id,
      'product_id': 'p-$id',
      'product_name': name,
      'title': name,
      'lines': [
        {'variant_id': 'v$id', 'quantity': 1},
      ],
      'quote': {'quantity': 1, 'articles_fcfa': price, 'total_fcfa': price, 'unit_fcfa': price},
      'shop': shop,
    };
    when(() => carts.get()).thenAnswer(
      (_) async => Cart.fromJson({
        'items': [
          item('1', 'Bouilloire', 12500, {'id': 's1', 'name': 'Faso Électro', 'city': 'Ouagadougou'}),
          item('2', 'Robe', 18000, {
            'id': 's2',
            'name': 'Awa Mode',
            'city': 'Bobo-Dioulasso',
            'district': 'Belleville',
            'pickup': true,
          }),
        ],
        'total_fcfa': 30500,
        'is_sample': false,
        'complete': true,
      }),
    );
    when(
      () => orders.place(
        idempotencyKey: any(named: 'idempotencyKey'),
        fulfillment: any(named: 'fulfillment'),
        addressId: any(named: 'addressId'),
        note: any(named: 'note'),
        expectedTotalFcfa: any(named: 'expectedTotalFcfa'),
        modes: any(named: 'modes'),
        payNow: any(named: 'payNow'),
      ),
    ).thenAnswer(
      (_) async => (
        id: 'o1',
        number: 'BB-000123',
        totalFcfa: 33000,
        deliveryFcfa: 2000,
        replayed: false,
        parts: 2,
        payNow: const <PayNowPart>[
          (id: 'o1', number: 'BB-000123-1', totalFcfa: 12500, shop: 'Faso Électro'),
          (id: 'o2', number: 'BB-000123-2', totalFcfa: 18500, shop: 'Awa Mode'),
        ],
      ),
    );
    await pump(
      tester,
      const CheckoutPage(),
      methods: const [
        MobileMoneyMethod(code: 'orange_money', enabled: true, number: '+22665258201', holder: 'BURKIBUY'),
      ],
    );
    expect(find.text('Livraisons (2)'), findsOneWidget);
    expect(total(tester), '35 500 F');
    expect(find.byKey(const ValueKey('mode-s1-pickup')), findsNothing, reason: 'ce vendeur ne propose pas le retrait');
    await tester.tap(find.byKey(const ValueKey('mode-s2-pickup')));
    await tester.pumpAndSettle();
    expect(find.text('Chez Awa Mode, Belleville, Bobo-Dioulasso'), findsOneWidget);
    expect(total(tester), '33 000 F');
    // Paiement choisi boutique par boutique (29/12/2026) : les deux maintenant.
    for (final id in ['s1', 's2']) {
      await tester.ensureVisible(find.byKey(ValueKey('pay-now-$id')));
      await tester.tap(find.byKey(ValueKey('pay-now-$id')));
      await tester.pumpAndSettle();
    }
    expect(_plain(tester.widget<Text>(find.textContaining('Commander et payer')).data!), 'Commander et payer 30 500 F');
    await tester.tap(find.textContaining('Commander et payer'));
    await tester.pumpAndSettle();
    verify(
      () => orders.place(
        idempotencyKey: any(named: 'idempotencyKey'),
        fulfillment: Fulfillment.delivery,
        addressId: 'a1',
        note: any(named: 'note'),
        expectedTotalFcfa: 33000,
        modes: {'s1': Fulfillment.delivery, 's2': Fulfillment.pickup},
        payNow: {'s1', 's2'},
      ),
    ).called(1);
    expect(find.textContaining('Chaque boutique reçoit sa commande'), findsOneWidget);
    expect(find.text('Suivre ma commande'), findsOneWidget);
    final pay = tester.widget<MobileMoneyPayment>(find.byType(MobileMoneyPayment));
    expect((pay.wholeOrder, pay.partIds?.join(','), pay.amountFcfa), (true, 'o1,o2', 31000));
  });

  testWidgets('frais indisponibles pour la ville : validation impossible', (tester) async {
    when(() => orders.deliveryFee('Bobo-Dioulasso'))
        .thenThrow(const CatalogFailure('Livraison indisponible pour « Bobo-Dioulasso ».'));
    await pump(tester, const CheckoutPage());
    expect(find.textContaining('Livraison indisponible'), findsOneWidget);
    expect(find.text('Confirmer la commande'), findsOneWidget);
    expect(tester.widget<PillButton>(find.byType(PillButton)).onPressed, isNull);
  });

  testWidgets('mes commandes : numéro, statut client, total', (tester) async {
    when(orders.myOrders).thenAnswer(
      (_) async => [
        OrderSummary(
          id: 'o1',
          number: 'BB-000001',
          status: 'received',
          fulfillment: Fulfillment.delivery,
          totalFcfa: 8812,
          createdAt: DateTime(2026, 12, 15, 10),
          articles: 1,
          isSamplePricing: true,
        ),
      ],
    );
    await pump(tester, const Scaffold(body: SingleChildScrollView(child: MyOrdersSection())));
    expect(find.text('BB-000001'), findsOneWidget);
    expect(find.text('Commande reçue'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^15/12/2026 à \d\d:\d\d · 1 article · tarifs fictifs$')), findsOneWidget);
    expect(find.text('Livraison'), findsOneWidget);
    expect(find.text('À payer à la livraison'), findsOneWidget);
    expect(find.text('Suivre'), findsOneWidget);
    expect(find.text('Payer'), findsOneWidget);
    expect(orderStatusLabel('in_production'), 'En préparation');
    expect(orderStatusLabel('ready_for_pickup'), 'Prête au retrait');
  });

  test('identité « Nom Prénom » facultative, en une ou plusieurs parties (D68, D69)', () {
    expect(CheckoutPage.splitName('Zongo Awa Mariam'), (last: 'Zongo', first: 'Awa Mariam'));
    expect(CheckoutPage.splitName(' Zongo '), (last: 'Zongo', first: null));
    expect(CheckoutPage.splitName(''), (last: null, first: null));
    expect(
      CheckoutPage.needsContact(const Profile(whatsapp: '+22670000000')),
      isFalse,
      reason: 'sans nom : rien à demander',
    );
    expect(CheckoutPage.needsContact(const Profile(lastName: 'Zongo')), isTrue, reason: 'numéro manquant');
  });
}

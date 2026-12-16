import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:monmood/features/cart/data/cart_repository.dart';
import 'package:monmood/features/cart/presentation/cart_page.dart';
import 'package:monmood/features/catalog/data/catalog_repository.dart';
import 'package:monmood/features/orders/data/orders_repository.dart';
import 'package:monmood/features/catalog/presentation/shop/shop_widgets.dart' show PillButton;
import 'package:monmood/features/orders/presentation/checkout_page.dart';
import 'package:monmood/features/orders/presentation/my_orders_section.dart';
import 'package:monmood/features/profile/data/profile_repository.dart';
import 'package:monmood/features/profile/presentation/profile_providers.dart';

class _Orders extends Mock implements OrdersRepository {}

class _Carts extends Mock implements CartRepository {}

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

String _plain(String s) => s.replaceAll(' ', ' ');

void main() {
  late _Orders orders;
  late _Carts carts;
  setUpAll(() => registerFallbackValue(Fulfillment.pickup));
  setUp(() {
    orders = _Orders();
    carts = _Carts();
    when(() => carts.get()).thenAnswer((_) async => _cart);
    when(orders.settings).thenAnswer((_) async => const CheckoutSettings(deliveryEnabled: true, pickupEnabled: true));
    when(() => orders.deliveryFee('Bobo-Dioulasso')).thenAnswer((_) async => 2500);
    when(() => orders.deliveryFee('Ouagadougou')).thenAnswer((_) async => 1000);
  });

  Future<void> pump(WidgetTester tester, Widget child) async {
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
        ],
        child: MaterialApp(home: child),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder validate() => find.text('Confirmer la commande');
  String total(WidgetTester tester) => _plain(tester.widget<Text>(find.byKey(const ValueKey('checkout-total'))).data!);

  testWidgets('livraison : adresse par défaut, frais de la ville, total, commande confirmée', (tester) async {
    when(
      () => orders.place(
        idempotencyKey: any(named: 'idempotencyKey'),
        fulfillment: any(named: 'fulfillment'),
        addressId: any(named: 'addressId'),
        note: any(named: 'note'),
        expectedTotalFcfa: any(named: 'expectedTotalFcfa'),
      ),
    ).thenAnswer((_) async => (id: 'o1', number: 'MM-000001', totalFcfa: 8812, replayed: false));
    await pump(tester, const CheckoutPage());
    expect(total(tester), '8 812 FCFA');
    expect(find.text('Livraison · Bobo-Dioulasso'), findsOneWidget);

    await tester.tap(find.text('Bureau · Ouagadougou'));
    await tester.pumpAndSettle();
    expect(total(tester), '7 312 FCFA');

    await tester.enterText(find.byType(TextField).last, 'Après 17 h');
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
    expect(find.text('Commande MM-000001 reçue'), findsOneWidget);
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
      return (id: 'o1', number: 'MM-000002', totalFcfa: 6312, replayed: true);
    });
    await pump(tester, const CheckoutPage());
    await tester.tap(find.text('Retrait à la boutique'));
    await tester.pumpAndSettle();
    expect(find.text('Lieu de retrait communiqué par la boutique.'), findsOneWidget);
    expect(total(tester), '6 312 FCFA');
    await tester.tap(validate());
    await tester.pumpAndSettle();
    expect(find.text('Pas de connexion internet.'), findsOneWidget);
    await tester.tap(validate());
    await tester.pumpAndSettle();
    expect(keys, hasLength(2));
    expect(keys.toSet(), hasLength(1), reason: 'même clé d’idempotence : aucun doublon possible');
    expect(find.text('Commande MM-000002 reçue'), findsOneWidget);
    verify(
      () => orders.place(
        idempotencyKey: any(named: 'idempotencyKey'),
        fulfillment: Fulfillment.pickup,
        note: any(named: 'note'),
        expectedTotalFcfa: 6312,
      ),
    ).called(2);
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
          number: 'MM-000001',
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
    expect(find.text('MM-000001'), findsOneWidget);
    expect(find.text('Commande reçue'), findsOneWidget);
    expect(find.text('15/12/2026 · 1 article · tarifs fictifs'), findsOneWidget);
    expect(find.text('Livraison'), findsOneWidget);
    expect(find.text('À payer à la livraison'), findsOneWidget);
    expect(find.text('Suivre'), findsOneWidget);
    expect(find.text('Payer'), findsOneWidget);
    expect(orderStatusLabel('in_production'), 'En préparation');
    expect(orderStatusLabel('ready_for_pickup'), 'Prête au retrait');
  });
}

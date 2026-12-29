import 'package:burkibuy/core/supabase/providers.dart';
import 'package:burkibuy/design_system/components/mm_toast.dart';
import 'package:burkibuy/features/catalog/data/catalog_repository.dart' show CatalogFailure;
import 'package:burkibuy/features/catalog/presentation/shop/shop_widgets.dart' show catalogImageLoaderProvider;
import 'package:burkibuy/features/orders/presentation/order_detail_page.dart' show externalLinkLauncherProvider;
import 'package:burkibuy/features/orders/presentation/order_parts.dart';
import 'package:burkibuy/features/shops/presentation/my_shop_page.dart';
import 'package:burkibuy/features/shops/presentation/seller_order_page.dart';
import 'package:burkibuy/features/shops/presentation/seller_orders_page.dart';
import 'package:burkibuy/features/shops/seller_orders.dart';
import 'package:burkibuy/features/shops/shops.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';

class _Shops extends Mock implements ShopsRepository {}

String _plain(String s) => s.replaceAll(RegExp(r'[\u00A0\u202F]'), ' ');
String _iso(Duration ago) => DateTime.now().subtract(ago).toUtc().toIso8601String();

Map<String, dynamic> _row(String id, String status, String tab, {String fulfillment = 'delivery'}) => {
  'id': id,
  'number': 'BB-00012$id-1',
  'status': status,
  'tab': tab,
  'fulfillment': fulfillment,
  'handed_by': 'seller',
  'total_fcfa': 19000,
  'created_at': _iso(const Duration(hours: 1, minutes: 40)),
  'customer': 'Zongo Mariam',
  'city': 'Ouagadougou',
  'summary': 'Robe longue brodée, Vert M',
};
final _orders = SellerOrders.fromJson({
  'counts': {'to_confirm': 2, 'to_prepare': 1, 'done': 14},
  'oldest_at': _iso(const Duration(hours: 1, minutes: 40)),
  'alert_hours': 6,
  'items': [
    _row('1', 'received', 'to_confirm'),
    _row('2', 'received', 'to_confirm'),
    _row('3', 'approved', 'to_prepare', fulfillment: 'pickup'),
    _row('4', 'closed', 'done'),
  ],
});

SellerOrder _order(
  String status,
  List<String> actions, {
  int balance = 19000,
  bool seller = true,
  int available = 8,
  Map<String, dynamic> extra = const {},
}) => SellerOrder.fromJson({
  'id': 'o1',
  'number': 'BB-000123-2',
  'status': status,
  'fulfillment': 'delivery',
  'handed_by': seller ? 'seller' : 'platform',
  'created_at': _iso(const Duration(hours: 1)),
  'confirm_before': status == 'received'
      ? DateTime.now().add(const Duration(hours: 5)).toUtc().toIso8601String()
      : null,
  'customer': 'Zongo Mariam',
  'phone': status == 'cancelled' ? null : '+22670000003',
  'address': {'city': 'Ouagadougou', 'district': 'Gounghin', 'landmark': 'Près de la pharmacie'},
  'total_fcfa': 19000,
  'balance_fcfa': balance,
  'money': {
    'items_fcfa': 18000,
    'delivery_fcfa': seller ? 1000 : 0,
    'commission_rate': 5.00,
    'commission_fcfa': 900,
    'earnings_fcfa': seller ? 18100 : 17100,
  },
  'actions': actions,
  'steps': <String, dynamic>{},
  'items': [
    {
      'name': 'Robe longue brodée',
      'quantity': 1,
      'total_fcfa': 18000,
      'available': available,
      'lines': [
        {'size': 'M', 'color_name': 'Vert', 'quantity': 1},
      ],
    },
  ],
  ...extra,
});

void main() {
  late _Shops shops;
  final opened = <Uri>[];
  setUp(() {
    opened.clear();
    shops = _Shops();
    when(shops.info).thenAnswer((_) async => const MarketplaceInfo());
    when(shops.myProducts)
        .thenAnswer((_) async => SellerProducts.fromJson({'counts': <String, dynamic>{}, 'items': []}));
    when(
      () => shops.myProducts(
        filter: any(named: 'filter'),
        search: any(named: 'search'),
      ),
    ).thenAnswer((_) async => SellerProducts.fromJson({'counts': <String, dynamic>{}, 'items': []}));
    when(shops.orders).thenAnswer((_) async => _orders);
    when(
      () => shops.orderStep(
        any(),
        any(),
        reason: any(named: 'reason'),
        payment: any(named: 'payment'),
      ),
    ).thenAnswer((_) async {});
    when(shops.myShop).thenAnswer(
      (_) async => MyShop.fromJson({
        'id': 's1',
        'name': 'Awa Mode',
        'seller_type': 'individual',
        'city': 'Bobo-Dioulasso',
        'status': 'open',
        'verified': true,
        'pickup_enabled': true,
        'return_days': 7,
        'return_days_common': 7,
        'return_days_max': 90,
        'created_at': '2026-12-25T10:15:00Z',
        'whatsapp': '+22670000001',
      }),
    );
  });
  tearDown(MmToast.hide);

  Future<void> pump(WidgetTester tester, String location, {SellerOrder? order}) async {
    tester.view.physicalSize = const Size(390, 1900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    if (order != null) when(() => shops.order('o1')).thenAnswer((_) async => order);
    final router = GoRouter(
      initialLocation: location,
      routes: [
        GoRoute(path: MyShopPage.route, builder: (_, _) => const MyShopPage()),
        GoRoute(
          path: SellerOrdersPage.route,
          builder: (_, s) => SellerOrdersPage(initial: s.uri.queryParameters['etape']),
        ),
        GoRoute(
          path: SellerOrderPage.route,
          builder: (_, s) => SellerOrderPage(orderId: s.pathParameters['id']!),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          shopsRepositoryProvider.overrideWithValue(shops),
          isGuestProvider.overrideWithValue(false),
          externalLinkLauncherProvider.overrideWithValue((uri) async {
            opened.add(uri);
            return true;
          }),
          catalogImageLoaderProvider.overrideWithValue(
            (url, {required fit, required decodeWidth, required placeholder}) => placeholder,
          ),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('Ma boutique : commandes à confirmer en premier, puis la liste', (tester) async {
    await pump(tester, MyShopPage.route);
    expect(find.text('commandes à confirmer'), findsOneWidget);
    expect(find.text('La plus ancienne attend depuis 1 h 40.'), findsOneWidget);
    expect(find.byKey(const ValueKey('todo-prepare')), findsOneWidget);
    expect(find.byKey(const ValueKey('todo-deliver')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('to-confirm')));
    await tester.pumpAndSettle();
    expect(find.text('À confirmer 2'), findsOneWidget);
    expect(find.text('BurkiBuy est prévenu si une commande attend plus de 6 h.'), findsOneWidget);
    expect(find.byKey(const ValueKey('seller-order-3')), findsOneWidget, reason: 'en cours, sous les nouvelles');
    expect(find.text('Retrait chez vous'), findsOneWidget);
    expect(find.byKey(const ValueKey('seller-order-4')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('tab-done')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('seller-order-4')), findsOneWidget);
    expect(find.byKey(const ValueKey('seller-order-1')), findsNothing);
  });

  testWidgets('commande reçue : stock, client, gain ; confirmer ou refuser avec un motif', (tester) async {
    await pump(tester, SellerOrderPage.routeFor('o1'), order: _order('received', ['confirm', 'refuse']));
    expect(find.textContaining('À confirmer avant'), findsOneWidget);
    expect(find.text('Stock après cette vente : 7'), findsOneWidget);
    expect(find.text('Commission BurkiBuy, 5 %'), findsOneWidget);
    expect(_plain(tester.widget<Text>(find.byKey(const ValueKey('earnings'))).data!), '18 100 F');
    await tester.tap(find.byKey(const ValueKey('call-client')));
    await tester.pumpAndSettle();
    expect(opened.single.toString(), contains('22670000003'));
    await tester.tap(find.byKey(const ValueKey('refuse')));
    await tester.pumpAndSettle();
    expect(tester.widget<TextButton>(find.byKey(const ValueKey('reason-confirm'))).onPressed, isNull);
    await tester.enterText(find.byKey(const ValueKey('reason')), 'Plus en stock');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('reason-confirm')));
    await tester.pumpAndSettle();
    verify(() => shops.orderStep('o1', 'refuse', reason: 'Plus en stock')).called(1);
    await tester.tap(find.byKey(const ValueKey('confirm')));
    await tester.pumpAndSettle();
    verify(() => shops.orderStep('o1', 'confirm')).called(1);
  });

  testWidgets('stock insuffisant signalé ; refus du serveur affiché', (tester) async {
    when(() => shops.orderStep(any(), any())).thenThrow(const CatalogFailure('Cette commande a changé entre-temps.'));
    await pump(tester, SellerOrderPage.routeFor('o1'), order: _order('received', ['confirm', 'refuse'], available: 0));
    expect(find.text('Stock insuffisant : il en reste 0.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('confirm')));
    await tester.pumpAndSettle();
    expect(find.text('Cette commande a changé entre-temps.'), findsOneWidget);
  });

  testWidgets('remise : montant à encaisser, mode de paiement, client absent', (tester) async {
    await pump(tester, SellerOrderPage.routeFor('o1'), order: _order('out_for_delivery', ['deliver', 'absent']));
    expect(_plain(tester.widget<Text>(find.byKey(const ValueKey('to-collect'))).data!), '19 000 F');
    await tester.tap(find.byKey(const ValueKey('absent')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('reason')), 'Ne répond pas');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('reason-confirm')));
    await tester.pumpAndSettle();
    verify(() => shops.orderStep('o1', 'absent', reason: 'Ne répond pas')).called(1);
    await tester.tap(find.byKey(const ValueKey('paid-mobile')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('deliver')));
    await tester.pumpAndSettle();
    verify(() => shops.orderStep('o1', 'deliver', payment: 'mobile')).called(1);
  });

  testWidgets('livrée : en attente du client, puis confirmée ; capture pour sa part seulement', (tester) async {
    final handed = DateTime.now().subtract(const Duration(hours: 2)).toUtc().toIso8601String();
    await pump(
      tester,
      SellerOrderPage.routeFor('o1'),
      order: _order(
        'closed',
        const [],
        balance: 0,
        extra: {'handed_at': handed, 'return_days': 1, 'release_on_confirm': true},
      ),
    );
    await tester.scrollUntilVisible(find.text('En attente de la confirmation du client.'), 200);
    expect(find.textContaining('Disponible dès que le client confirme la réception'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await pump(
      tester,
      SellerOrderPage.routeFor('o1'),
      order: _order(
        'closed',
        const [],
        balance: 0,
        extra: {'handed_at': handed, 'received_confirmed_at': handed, 'cash_confirmed': true},
      ),
    );
    await tester.scrollUntilVisible(find.textContaining('Le client a confirmé la réception'), 200);
    await tester.pumpWidget(const SizedBox());
    await pump(
      tester,
      SellerOrderPage.routeFor('o1'),
      order: _order('approved', const ['ready', 'refuse'], extra: {'proof_pending': true, 'proof_fcfa': 19000}),
    );
    expect(find.textContaining('Mobile money, en vérification : 19'), findsOneWidget);
  });

  testWidgets('déjà payée : rien à encaisser', (tester) async {
    await pump(
      tester,
      SellerOrderPage.routeFor('o1'),
      order: _order('out_for_delivery', ['deliver', 'absent'], balance: 0),
    );
    expect(find.text('Déjà payé'), findsOneWidget);
    expect(find.byKey(const ValueKey('paid-cash')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('deliver')));
    await tester.pumpAndSettle();
    verify(() => shops.orderStep('o1', 'deliver')).called(1);
  });

  testWidgets('BurkiBuy livre : ni frais pour le vendeur ni bouton après « prête »', (tester) async {
    await pump(tester, SellerOrderPage.routeFor('o1'), order: _order('ready', const [], seller: false));
    expect(find.textContaining('BurkiBuy livre'), findsOneWidget);
    expect(find.text('Livraison, pour vous'), findsNothing);
    expect(find.byKey(const ValueKey('depart')), findsNothing);
  });

  testWidgets('annulée : motif, numéro du client caché', (tester) async {
    await pump(
      tester,
      SellerOrderPage.routeFor('o1'),
      order: _order('cancelled', const [], extra: {'cancel_reason': 'Annulée par le client'}),
    );
    expect(find.text('Annulée par le client. Ne la préparez pas.'), findsOneWidget);
    expect(find.byKey(const ValueKey('call-client')), findsNothing);
  });

  test('durée d’attente', () {
    final now = DateTime(2026, 12, 25, 12);
    expect(waitingFor(now.subtract(const Duration(minutes: 40)), now: now), '40 min');
    expect(waitingFor(now.subtract(const Duration(hours: 6, minutes: 10)), now: now), '6 h 10');
    expect(waitingFor(now.subtract(const Duration(hours: 50)), now: now), '2 jours');
  });
}

import 'package:burkibuy/core/supabase/providers.dart';
import 'package:burkibuy/design_system/components/mm_toast.dart';
import 'package:burkibuy/features/catalog/data/catalog_repository.dart' show CatalogFailure;
import 'package:burkibuy/features/catalog/presentation/shop/shop_widgets.dart' show catalogImageLoaderProvider;
import 'package:burkibuy/features/orders/presentation/order_detail_page.dart' show externalLinkLauncherProvider;
import 'package:burkibuy/features/orders/presentation/order_parts.dart';
import 'package:burkibuy/features/shops/presentation/my_shop_page.dart';
import 'package:burkibuy/features/shops/presentation/seller_order_page.dart';
import 'package:burkibuy/features/shops/presentation/seller_orders_page.dart';
import 'package:burkibuy/features/shops/presentation/seller_stats_page.dart';
import 'package:burkibuy/features/shops/seller_orders.dart';
import 'package:burkibuy/features/shops/seller_stats.dart';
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
  'actions': [
    if (tab == 'to_confirm') ...['confirm', 'refuse'],
    if (tab == 'to_prepare') 'ready',
  ],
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

final _stats = SellerStats.fromJson({
  'step': 'week',
  'sales_fcfa': 185500,
  'prev_sales_fcfa': 157200,
  'earnings_fcfa': 179935,
  'series': [
    for (final (a, b, v) in [(1, 7, 32000), (8, 14, 41500), (15, 21, 48000), (22, 30, 64000)])
      {'from': '2026-12-${'$a'.padLeft(2, '0')}', 'to': '2026-12-${'$b'.padLeft(2, '0')}', 'sales_fcfa': v},
  ],
  'orders': 14,
  'done': 10,
  'open': 4,
  'cancelled': 0,
  'cancelled_by_shop': 0,
  'pieces': 19,
  'basket_fcfa': 13250,
  'customers': 11,
  'returning_customers': 3,
  'top': [
    {'name': 'T-shirt FasoSoft', 'pieces': 8, 'sales_fcfa': 80000},
    {'name': 'Sac à dos', 'pieces': 3, 'sales_fcfa': 52500},
  ],
  'confirm_minutes': 45,
  'returns': 1,
  'handed': 10,
  'receipts': 8,
  'cities': [
    {'city': 'Bobo-Dioulasso', 'orders': 9},
    {'city': 'Ouagadougou', 'orders': 4},
  ],
  'rating': 4.6,
  'reviews': 9,
  'out_of_stock': 1,
  'low_stock': 1,
  'unsold': ['Casquette unie'],
});

SellerOrder _order(
  String status,
  List<String> actions, {
  int balance = 18000,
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
  'due_fcfa': 18000,
  'delivery_fee_fcfa': 1000,
  'balance_fcfa': balance,
  'money': {
    'items_fcfa': 18000,
    'delivery_fcfa': 0,
    'commission_rate': 5.00,
    'commission_fcfa': 900,
    'earnings_fcfa': 17100,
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
  final asked = <(DateTime, DateTime)>[];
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
        sort: any(named: 'sort'),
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
        GoRoute(path: SellerStatsPage.route, builder: (_, _) => const SellerStatsPage()),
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
          sellerStatsLoaderProvider.overrideWithValue((from, to) async {
            asked.add((from, to));
            return _stats;
          }),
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
    expect(
      find.descendant(of: find.byKey(const ValueKey('todo-to_confirm')), matching: find.text('2')),
      findsOneWidget,
    );
    expect(find.text('La plus ancienne attend depuis 1 h 40.'), findsOneWidget);
    expect(find.byKey(const ValueKey('todo-to_prepare')), findsOneWidget);
    // Mes chiffres, avant les boutons : articles seulement, sans pourcentage de commission.
    expect(_plain(tester.widget<Text>(find.byKey(const ValueKey('sales-total'))).data!), '185 500 F');
    expect(find.text('+18 %'), findsOneWidget);
    expect(find.text('10 terminées, 4 en cours'), findsOneWidget);
    expect(find.text('Commission déduite'), findsOneWidget);
    expect(find.textContaining('Commission de'), findsNothing);
    expect(
      tester.getTopLeft(find.text('Mes chiffres')).dy,
      lessThan(tester.getTopLeft(find.byKey(const ValueKey('my-orders'))).dy),
    );
    await tester.tap(find.byKey(const ValueKey('todo-to_confirm')));
    await tester.pumpAndSettle();
    expect(find.text('À confirmer 2'), findsOneWidget);
    expect(find.text('BurkiBuy est prévenu si une commande attend plus de 6 h.'), findsOneWidget);
    expect(find.byKey(const ValueKey('seller-order-3')), findsNothing);
    expect(find.byKey(const ValueKey('seller-order-4')), findsNothing);
    await tester.ensureVisible(find.byKey(const ValueKey('tab-done')));
    await tester.tap(find.byKey(const ValueKey('tab-done')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('seller-order-4')), findsOneWidget);
    expect(find.byKey(const ValueKey('seller-order-1')), findsNothing);
  });

  testWidgets('Commandes : toutes par défaut, recherche, étape faite depuis la liste', (tester) async {
    await pump(tester, SellerOrdersPage.route);
    expect(find.text('Toutes 17'), findsOneWidget);
    for (final id in ['1', '2', '3', '4']) {
      expect(find.byKey(ValueKey('seller-order-$id')), findsOneWidget);
    }
    expect(find.textContaining('Retrait chez vous'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('step-1')));
    await tester.pumpAndSettle();
    verify(() => shops.orderStep('1', 'confirm')).called(1);
    await tester.enterText(find.byKey(const ValueKey('orders-search')), '00124');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('seller-order-4')), findsOneWidget);
    expect(find.byKey(const ValueKey('seller-order-1')), findsNothing);
  });

  testWidgets('Mes statistiques : période, meilleurs articles, qualité, villes, articles à surveiller', (tester) async {
    await pump(tester, SellerStatsPage.route);
    for (final t in ['Meilleurs articles', 'T-shirt FasoSoft', '45 min', 'Bobo-Dioulasso', 'dont 3 déjà venus']) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    expect(find.text('1–7'), findsOneWidget);
    expect(find.text('41,5k'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('period-week')));
    await tester.pumpAndSettle();
    expect(asked.last.$2.difference(asked.last.$1).inDays, 6);
    await tester.scrollUntilVisible(
      find.text('Sans vente sur la période'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Sans vente sur la période'));
    await tester.pumpAndSettle();
    expect(find.text('Casquette unie'), findsOneWidget);
  });

  test('périodes et montants courts', () {
    final now = DateTime(2026, 12, 30);
    expect(StatsPeriod.days30.range(now).from, DateTime(2026, 12));
    expect(StatsPeriod.month.range(now).from, DateTime(2026, 12));
    expect(StatsPeriod.year.range(now).from, DateTime(2026));
    expect([shortAmount(900), shortAmount(48000), shortAmount(1250000)], ['900', '48k', '1,3M']);
    expect([statsDuration(45), statsDuration(130), statsDuration(4320)], ['45 min', '2 h 10', '3 jours']);
  });

  testWidgets('commande reçue : stock, client, gain ; confirmer ou refuser avec un motif', (tester) async {
    await pump(tester, SellerOrderPage.routeFor('o1'), order: _order('received', ['confirm', 'refuse']));
    expect(find.textContaining('À confirmer avant'), findsOneWidget);
    expect(find.text('Stock après cette vente : 7'), findsOneWidget);
    expect(find.text('Commission BurkiBuy, 5 %'), findsOneWidget);
    expect(find.byKey(const ValueKey('delivery-fee')), findsOneWidget, reason: 'livraison à part, pour le livreur');
    expect(_plain(tester.widget<Text>(find.byKey(const ValueKey('earnings'))).data!), '17 100 F');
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
    expect(_plain(tester.widget<Text>(find.byKey(const ValueKey('to-collect'))).data!), '18 000 F');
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
      order: _order('approved', const ['ready', 'refuse'], extra: {'proof_pending': true, 'proof_fcfa': 18000}),
    );
    expect(find.textContaining('Mobile money, en vérification : 18'), findsOneWidget);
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

  testWidgets('BurkiBuy livre : aucun bouton après « prête »', (tester) async {
    await pump(tester, SellerOrderPage.routeFor('o1'), order: _order('ready', const [], seller: false));
    expect(find.textContaining('BurkiBuy livre'), findsOneWidget);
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

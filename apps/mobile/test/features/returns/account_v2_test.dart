import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/design_system/components/mm_toast.dart';
import 'package:burkibuy/features/orders/data/orders_repository.dart';
import 'package:burkibuy/features/orders/presentation/checkout_page.dart' show myOrdersProvider;
import 'package:burkibuy/features/orders/presentation/my_orders_section.dart';
import 'package:burkibuy/features/returns/returns.dart';
import 'package:burkibuy/features/returns/returns_widgets.dart';
import 'package:burkibuy/features/catalog/domain/shop_display.dart';
import 'package:burkibuy/features/catalog/presentation/shop/shop_providers.dart';

class _Repo extends Mock implements ReturnsRepository {}

OrderSummary _o(String id, String status) => OrderSummary(
  id: id,
  number: 'BB-$id',
  status: status,
  fulfillment: Fulfillment.pickup,
  totalFcfa: 5000,
  createdAt: DateTime(2026, 12, 15),
  articles: 1,
);

void main() {
  tearDown(MmToast.hide);

  testWidgets('commandes par étape', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          myOrdersProvider.overrideWith((ref) async => [_o('1', 'received'), _o('2', 'delivered'), _o('3', 'closed')]),
        ],
        child: const MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: MyOrdersSection())),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('BB-1'), findsOneWidget);
    // La rangée d'étapes défile (le chip « À payer » s'est ajouté) : on amène « À noter » à l'écran.
    await tester.ensureVisible(find.byKey(const ValueKey('stage-review')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('stage-review')));
    await tester.pumpAndSettle();
    expect(find.text('BB-1'), findsNothing);
    expect(find.text('BB-2'), findsOneWidget);
    expect(find.text('À noter (1)'), findsOneWidget);
  });

  testWidgets('centre d\'aide : questions fréquentes', (tester) async {
    tester.view.physicalSize = const Size(1080, 3000);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          faqProvider.overrideWith((ref) async => [(q: 'Comment payer ?', a: 'À la réception.')]),
        ],
        child: const MaterialApp(home: HelpCenterPage()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Comment payer ?'));
    await tester.pumpAndSettle();
    expect(find.text('À la réception.'), findsOneWidget);
    expect(find.text('WhatsApp'), findsOneWidget);
    expect(find.text('Comment pouvons-nous\nvous aider ?'), findsOneWidget);
  });

  testWidgets('retour : demande envoyée pour une commande reçue', (tester) async {
    final repo = _Repo();
    when(() => repo.forOrder('o1')).thenAnswer((_) async => const []);
    when(
      () => repo.create(
        orderId: 'o1',
        orderItemId: 'i1',
        reason: 'size',
        wish: 'exchange',
        description: any(named: 'description'),
        photo: any(named: 'photo'),
        photoExtension: any(named: 'photoExtension'),
      ),
    ).thenAnswer((_) async {});
    registerFallbackValue(Uint8List(0));
    final order = OrderDetail.fromJson({
      'id': 'o1',
      'number': 'BB-000001',
      'status': 'collected',
      'fulfillment': 'pickup',
      'items_total_fcfa': 5000,
      'delivery_fee_fcfa': 0,
      'total_fcfa': 5000,
      'created_at': '2026-12-15T09:00:00Z',
      'items': [
        {'id': 'i1', 'title': 'T-shirt', 'product_name': 'T-shirt', 'quantity': 1, 'total_fcfa': 5000, 'lines': []},
      ],
      'events': [],
      'change_requests': [],
    });
    tester.view.physicalSize = const Size(1080, 3000);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [returnsRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
          home: Scaffold(body: OrderReturnsSection(order: order)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('return-start')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('return-send')));
    await tester.pumpAndSettle();
    verify(
      () => repo.create(
        orderId: 'o1',
        orderItemId: 'i1',
        reason: 'size',
        wish: 'exchange',
        description: any(named: 'description'),
        photo: any(named: 'photo'),
        photoExtension: any(named: 'photoExtension'),
      ),
    ).called(1);
  });

  testWidgets('retours fermés dans la console (lot F2) : pas de bouton, délai réglé affiché sinon', (tester) async {
    final repo = _Repo();
    when(() => repo.forOrder('o1')).thenAnswer((_) async => const []);
    final order = OrderDetail.fromJson({
      'id': 'o1',
      'number': 'BB-000001',
      'status': 'collected',
      'fulfillment': 'pickup',
      'items_total_fcfa': 5000,
      'delivery_fee_fcfa': 0,
      'total_fcfa': 5000,
      'created_at': '2026-12-15T09:00:00Z',
      'items': [
        {'id': 'i1', 'title': 'T-shirt', 'product_name': 'T-shirt', 'quantity': 1, 'total_fcfa': 5000, 'lines': []},
      ],
      'events': [],
      'change_requests': [],
    });
    Future<void> pump(ShopDisplay d) async {
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            returnsRepositoryProvider.overrideWithValue(repo),
            shopDisplayProvider.overrideWith((ref) async => d),
          ],
          child: MaterialApp(
            home: Scaffold(body: OrderReturnsSection(order: order)),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await pump(const ShopDisplay(returnDays: 10));
    expect(find.byKey(const ValueKey('return-start')), findsOneWidget);
    expect(find.textContaining('Dans les 10 jours'), findsOneWidget);
    await pump(const ShopDisplay(returnsEnabled: false));
    expect(find.byKey(const ValueKey('return-start')), findsNothing);
  });
}

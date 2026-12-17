import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:monmood/core/supabase/providers.dart';
import 'package:monmood/design_system/components/mm_toast.dart';
import 'package:monmood/features/catalog/data/catalog_repository.dart';
import 'package:monmood/features/catalog/domain/catalog_helpers.dart';
import 'package:monmood/features/catalog/presentation/admin/catalog_admin_providers.dart';
import 'package:monmood/features/orders/data/admin_orders_repository.dart';
import 'package:monmood/features/orders/presentation/admin/admin_new_order_page.dart';
import 'package:monmood/features/orders/presentation/admin/admin_orders_page.dart';
import 'package:monmood/features/pricing/data/pricing_repository.dart' show fcfa;
import 'package:monmood/features/profile/presentation/profile_providers.dart';

class _Repo extends Mock implements AdminOrdersRepository {}

const _p = 'p1';

void main() {
  late _Repo repo;
  setUpAll(() => registerFallbackValue(const NewOrderDraft()));
  setUp(() {
    repo = _Repo();
    when(() => repo.quoteLine(any(), any(), any())).thenAnswer((i) async => 5000 * (i.positionalArguments[2] as int));
    when(() => repo.createOrder(any())).thenAnswer((_) async => (id: 'o1', number: 'MM-000009'));
  });
  tearDown(MmToast.hide);

  test('brouillon : numéro, contrôles, paramètres envoyés', () {
    expect(normalizePhone('70 00 00 01'), '+22670000001');
    expect(normalizePhone('12'), isNull);
    const d = NewOrderDraft(phone: '70000001');
    expect(d.problem, 'Nom du client obligatoire pour un nouveau client.');
    const line = NewOrderLine(productId: _p, productName: 'T-shirt', variantId: 'v1', quantity: 2, totalFcfa: 10000);
    final ok = d.copyWith(lastName: 'Sawadogo', lines: [line], delivery: true, city: 'Ouaga', deliveryFee: () => 1500);
    expect(ok.problem, isNull);
    expect(ok.total, 11500);
    final params = ok.toParams();
    expect(params['p_customer'], {'phone': '70000001', 'last_name': 'Sawadogo', 'first_name': ''});
    expect(params['p_fulfillment'], 'delivery');
    expect(params['p_payment'], isNull);
  });

  Future<void> pump(WidgetTester tester, {Set<String> perms = const {'orders.manage', 'payments.record'}}) async {
    tester.view.physicalSize = const Size(1080, 5000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          adminOrdersRepositoryProvider.overrideWithValue(repo),
          myPermissionsProvider.overrideWith((ref) async => perms),
          citiesProvider.overrideWith((ref) async => const ['Ouagadougou']),
          adminProductsProvider.overrideWith(
            (ref, _) async => const [
              ProductSummary(id: _p, slug: 't', name: 'T-shirt', status: PublicationStatus.published),
            ],
          ),
          adminVariantsProvider.overrideWith(
            (ref, _) async => const [
              ProductVariant(id: 'v1', productId: _p, sku: 'TS-M', size: 'M', colorName: 'Noir'),
              ProductVariant(id: 'v2', productId: _p, sku: 'TS-L', size: 'L', colorName: 'Noir'),
            ],
          ),
        ],
        child: const MaterialApp(home: AdminNewOrderPage()),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, String label, String value) async {
    await tester.tap(find.widgetWithText(DropdownButtonFormField<String>, label));
    await tester.pumpAndSettle();
    await tester.tap(find.text(value).last);
    await tester.pumpAndSettle();
  }

  testWidgets('nouveau client, article au prix du serveur, commande créée', (tester) async {
    when(() => repo.findCustomer(any())).thenAnswer((_) async => null);
    await pump(tester);
    await tester.enterText(find.byKey(const ValueKey('new-order-phone')), '76123456');
    await tester.enterText(find.byKey(const ValueKey('new-order-last')), 'Sawadogo');
    await choose(tester, 'Article', 'T-shirt');
    await choose(tester, 'Couleur', 'Noir');
    await choose(tester, 'Taille', 'M');
    await tester.tap(find.byTooltip('Une de plus'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('add-line')));
    await tester.pumpAndSettle();
    verify(() => repo.quoteLine(_p, 'v1', 2)).called(1);
    expect(find.text('Noir · M · × 2'), findsOneWidget);
    expect(find.text(fcfa(10000)), findsWidgets);

    await tester.tap(find.byKey(const ValueKey('create-order')));
    await tester.pumpAndSettle();
    final d = verify(() => repo.createOrder(captureAny())).captured.single as NewOrderDraft;
    expect(d.phone, '76123456');
    expect(d.lastName, 'Sawadogo');
    expect(d.lines.single.quantity, 2);
  });

  testWidgets('client connu retrouvé par son numéro', (tester) async {
    when(
      () => repo.findCustomer(any()),
    ).thenAnswer((_) async => const FoundCustomer(id: 'c1', lastName: 'Ouédraogo', firstName: 'Awa', ordersCount: 3));
    await pump(tester);
    await tester.enterText(find.byKey(const ValueKey('new-order-phone')), '70000001');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('Client connu : Ouédraogo Awa · 3 commandes'), findsOneWidget);
    expect(find.byKey(const ValueKey('new-order-last')), findsNothing);
  });

  testWidgets('sans « Gérer les commandes » : page fermée', (tester) async {
    await pump(tester, perms: const {'orders.read'});
    expect(find.text('Cette page demande la permission « Gérer les commandes ».'), findsOneWidget);
  });
}

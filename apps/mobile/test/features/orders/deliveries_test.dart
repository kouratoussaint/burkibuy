import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/core/supabase/providers.dart';
import 'package:burkibuy/design_system/components/mm_toast.dart';
import 'package:burkibuy/features/orders/data/admin_orders_repository.dart';
import 'package:burkibuy/features/orders/presentation/admin/admin_deliveries_page.dart';
import 'package:burkibuy/features/orders/presentation/admin/admin_orders_page.dart';
import 'package:burkibuy/features/orders/presentation/order_detail_page.dart';

class _Repo extends Mock implements AdminOrdersRepository {}

DeliveryRow _row({String status = 'production_preparation', List<String> to = const ['out_for_delivery']}) =>
    DeliveryRow.fromJson({
      'id': 'o1',
      'number': 'MM-000001',
      'status': status,
      'contact_phone': '+22670000001',
      'total_fcfa': 6000,
      'articles': 1,
      'address': {'city': 'Ouagadougou', 'district': 'Gounghin', 'landmark': 'Marché'},
      'delivery_date': '2026-12-16',
      'courier_id': 'd1',
      'courier_name': 'Ali Ouédraogo',
      'customer_name': 'Awa Zongo',
      'transitions': [
        for (final t in to) {'to_status': t, 'requires_comment': t != 'delivered' && t != 'out_for_delivery'},
        {'to_status': 'cancelled', 'requires_comment': true},
      ],
    });

void main() {
  late _Repo repo;
  final opened = <Uri>[];
  setUp(() {
    repo = _Repo();
    opened.clear();
    when(
      () => repo.transition(
        any(),
        from: any(named: 'from'),
        to: any(named: 'to'),
        comment: any(named: 'comment'),
      ),
    ).thenAnswer((_) async {});
    when(
      () => repo.setDelivery(
        any(),
        courierId: any(named: 'courierId'),
        date: any(named: 'date'),
      ),
    ).thenAnswer((_) async {});
    when(repo.couriers).thenAnswer((_) async => [(id: 'd1', name: 'Ali Ouédraogo')]);
  });
  tearDown(MmToast.hide);

  Future<void> pump(WidgetTester tester, Set<String> perms, List<DeliveryRow> rows) async {
    when(() => repo.deliveries(all: any(named: 'all'))).thenAnswer((_) async => rows);
    tester.view.physicalSize = const Size(1080, 2600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          adminOrdersRepositoryProvider.overrideWithValue(repo),
          myPermissionsProvider.overrideWith((ref) async => perms),
          externalLinkLauncherProvider.overrideWithValue((uri) async {
            opened.add(uri);
            return true;
          }),
        ],
        child: const MaterialApp(home: AdminDeliveriesPage()),
      ),
    );
    await tester.pumpAndSettle();
  }

  test('lecture de courier_deliveries : annulation exclue des actions', () {
    expect(_row().transitions.map((t) => t.to), ['out_for_delivery']);
    expect(deliveryActionLabel('delivery_failed'), 'Échec de livraison');
  });

  testWidgets('livreur : sa livraison, appel, départ', (tester) async {
    await pump(tester, {'deliveries.manage', 'orders.read'}, [_row()]);
    expect(find.text('Mes livraisons'), findsNothing, reason: 'pas de vue « toutes » pour un livreur');
    expect(find.text('Awa Zongo'), findsOneWidget);
    expect(find.text('1 article'), findsOneWidget);
    expect(find.textContaining('À encaisser'), findsOneWidget);
    expect(find.text('Prévue le 16/12/2026'), findsOneWidget);
    await tester.tap(find.byTooltip('Appeler'));
    expect(opened.single.toString(), 'tel:+22670000001');
    await tester.tap(find.text('Partir en livraison'));
    await tester.pumpAndSettle();
    verify(() => repo.transition('o1', from: 'production_preparation', to: 'out_for_delivery')).called(1);
  });

  testWidgets('échec : motif obligatoire', (tester) async {
    await pump(
      tester,
      {'deliveries.manage'},
      [
        _row(status: 'out_for_delivery', to: ['delivered', 'delivery_failed']),
      ],
    );
    await tester.tap(find.text('Échec de livraison'));
    await tester.pumpAndSettle();
    final validate = find.widgetWithText(TextButton, 'Valider');
    expect(tester.widget<TextButton>(validate).onPressed, isNull);
    await tester.enterText(find.byKey(const ValueKey('outcome-comment')), 'Client absent');
    await tester.pump();
    await tester.tap(validate);
    await tester.pumpAndSettle();
    verify(() => repo.transition('o1', from: 'out_for_delivery', to: 'delivery_failed', comment: 'Client absent'))
        .called(1);
    verifyNever(
      () => repo.setDelivery(
        any(),
        courierId: any(named: 'courierId'),
        date: any(named: 'date'),
      ),
    );
  });

  testWidgets('responsable : toutes les livraisons et affectation', (tester) async {
    await pump(tester, {'orders.manage', 'deliveries.manage'}, [_row()]);
    await tester.tap(find.text('Toutes'));
    await tester.pumpAndSettle();
    verify(() => repo.deliveries(all: true)).called(1);
    expect(find.textContaining('livreur : Ali Ouédraogo'), findsOneWidget);
    await tester.tap(find.text('Livreur et date'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();
    verify(() => repo.setDelivery('o1', courierId: 'd1', date: DateTime(2026, 12, 16))).called(1);
  });

  testWidgets('sans permission : page fermée', (tester) async {
    await pump(tester, {'catalog.manage'}, const []);
    expect(find.textContaining('permission'), findsOneWidget);
  });
}

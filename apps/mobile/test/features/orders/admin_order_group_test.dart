import 'package:burkibuy/core/supabase/providers.dart';
import 'package:burkibuy/design_system/components/mm_toast.dart';
import 'package:burkibuy/features/orders/data/admin_orders_repository.dart';
import 'package:burkibuy/features/orders/presentation/admin/admin_order_group_page.dart';
import 'package:burkibuy/features/orders/presentation/admin/admin_orders_page.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';

class _Repo extends Mock implements AdminOrdersRepository {}

Map<String, dynamic> _part(int n, String shop, String status, {bool late = false}) => {
  'id': 'o$n',
  'number': 'BB-000123-$n',
  'status': status,
  'fulfillment': 'delivery',
  'handed_by': 'seller',
  'shop': {'id': 's$n', 'name': shop, 'city': 'Ouagadougou'},
  'created_at': DateTime.now().subtract(const Duration(hours: 6, minutes: 10)).toUtc().toIso8601String(),
  'items_total_fcfa': 18000,
  'delivery_fee_fcfa': 1000,
  'total_fcfa': 19000,
  'late': late,
  'reminded_at': late ? DateTime.now().toUtc().toIso8601String() : null,
  'steps': <String, dynamic>{},
  'items': [
    {'name': 'Robe', 'quantity': 1, 'total_fcfa': 18000},
  ],
};

AdminOrderGroup _group({bool manage = true}) => AdminOrderGroup.fromJson({
  'number': 'BB-000123',
  'customer': 'Zongo Mariam',
  'created_at': '2026-12-25T10:05:00Z',
  'city': 'Ouagadougou',
  'district': 'Gounghin',
  'total_fcfa': 32500,
  'can_manage': manage,
  'can_cancel': manage,
  'parts': [_part(1, 'Faso Électro', 'out_for_delivery'), _part(2, 'Awa Mode', 'received', late: true)],
});

void main() {
  late _Repo repo;
  setUp(() {
    repo = _Repo();
    when(() => repo.remindSeller(any())).thenAnswer((_) async {});
    when(
      () => repo.transition(
        any(),
        from: any(named: 'from'),
        to: any(named: 'to'),
        comment: any(named: 'comment'),
      ),
    ).thenAnswer((_) async {});
  });
  tearDown(MmToast.hide);

  Future<void> pump(WidgetTester tester, {bool manage = true}) async {
    when(() => repo.group('o1')).thenAnswer((_) async => _group(manage: manage));
    tester.view.physicalSize = const Size(390, 1700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          adminOrdersRepositoryProvider.overrideWithValue(repo),
          myPermissionsProvider.overrideWith((ref) async => const {'orders.read'}),
        ],
        child: const MaterialApp(home: AdminOrderGroupPage(orderId: 'o1')),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('vendeur en retard en tête : relancer, confirmer à sa place, annuler sa part', (tester) async {
    await pump(tester);
    expect(find.text('2 vendeurs'), findsOneWidget);
    expect(find.text('En retard'), findsOneWidget);
    expect(find.textContaining('Pas confirmée depuis 6 h 10. Rappel envoyé à'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Awa Mode')).dy,
      lessThan(tester.getTopLeft(find.text('Faso Électro')).dy),
      reason: 'le retard d’abord',
    );
    expect(find.byKey(const ValueKey('remind-BB-000123-1')), findsNothing, reason: 'déjà en route');
    await tester.tap(find.byKey(const ValueKey('remind-BB-000123-2')));
    await tester.pumpAndSettle();
    verify(() => repo.remindSeller('o2')).called(1);
    await tester.tap(find.byKey(const ValueKey('confirm-BB-000123-2')));
    await tester.pumpAndSettle();
    verify(() => repo.transition('o2', from: 'received', to: 'approved')).called(1);
    await tester.tap(find.byKey(const ValueKey('cancel-BB-000123-2')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('reason')), 'Ne répond pas');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('reason-confirm')));
    await tester.pumpAndSettle();
    verify(() => repo.transition('o2', from: 'received', to: 'cancelled', comment: 'Ne répond pas')).called(1);
  });

  testWidgets('lecture seule : aucun bouton d’action', (tester) async {
    await pump(tester, manage: false);
    expect(find.byKey(const ValueKey('remind-BB-000123-2')), findsNothing);
    expect(find.byKey(const ValueKey('cancel-BB-000123-2')), findsNothing);
  });
}

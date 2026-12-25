import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/core/supabase/providers.dart';
import 'package:burkibuy/design_system/components/mm_toast.dart';
import 'package:burkibuy/features/orders/data/orders_repository.dart';
import 'package:burkibuy/features/orders/data/payments_repository.dart';
import 'package:burkibuy/features/orders/presentation/admin/admin_payments_page.dart';
import 'package:burkibuy/features/orders/presentation/payments_widgets.dart';
import 'package:burkibuy/features/returns/returns.dart';

class _Repo extends Mock implements PaymentsRepository {}

OrderDetail _order({List<Map<String, dynamic>> payments = const [], int paid = 0}) => OrderDetail.fromJson({
  'id': 'o1',
  'number': 'BB-000001',
  'status': 'collected',
  'fulfillment': 'pickup',
  'contact_phone': '+22670000001',
  'items_total_fcfa': 10000,
  'delivery_fee_fcfa': 0,
  'total_fcfa': 10000,
  'created_at': '2026-12-15T09:30:00Z',
  'paid_fcfa': paid,
  'balance_fcfa': 10000 - paid,
  'payments': payments,
  'items': const [],
  'events': const [],
  'change_requests': const [],
});

final _receipt = {
  'id': 'p1',
  'receipt_number': 'REC-000001',
  'amount_fcfa': 4000,
  'method': 'mobile_money',
  'reference': 'OM-123',
  'received_at': '2026-12-15T10:00:00Z',
  'voided': false,
  'received_by': 'Fatou K.',
};

void main() {
  late _Repo repo;
  setUpAll(() => registerFallbackValue(PaymentMethod.cash));
  setUp(() {
    repo = _Repo();
    when(
      () => repo.record(
        any(),
        amountFcfa: any(named: 'amountFcfa'),
        method: any(named: 'method'),
        idempotencyKey: any(named: 'idempotencyKey'),
        reference: any(named: 'reference'),
        note: any(named: 'note'),
      ),
    ).thenAnswer((_) async => 'REC-000002');
    when(() => repo.voidPayment(any(), any())).thenAnswer((_) async {});
  });
  tearDown(MmToast.hide);

  Future<void> pump(WidgetTester tester, Widget child, Set<String> perms) async {
    tester.view.physicalSize = const Size(1080, 2600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          paymentsRepositoryProvider.overrideWithValue(repo),
          myPermissionsProvider.overrideWith((ref) async => perms),
        ],
        child: MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: child)),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('client : reçus, payé, reste à payer, sans action', (tester) async {
    await pump(tester, PaymentsTile(order: _order(payments: [_receipt], paid: 4000)), const {});
    expect(find.textContaining('REC-000001'), findsOneWidget);
    expect(find.textContaining('OM-123'), findsOneWidget);
    expect(find.textContaining('Fatou'), findsNothing, reason: 'nom de l’équipe masqué au client');
    expect(find.text('Encaisser'), findsNothing);
    expect(find.text('Annuler'), findsNothing);
    // Reçu PDF téléchargeable par le client (16/12/2026).
    expect(find.byKey(const ValueKey('receipt-pdf-REC-000001')), findsOneWidget);
  });

  testWidgets('caissier : encaisser le reste (Orange Money, référence)', (tester) async {
    var changed = 0;
    await pump(
      tester,
      PaymentsTile(
        order: _order(payments: [_receipt], paid: 4000),
        staff: true,
        onChanged: () => changed++,
      ),
      {'payments.record'},
    );
    expect(find.text('Annuler'), findsNothing, reason: 'payments.void requis');
    await tester.tap(find.text('Encaisser'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byKey(const ValueKey('payment-amount'))).controller!.text, '6000');
    expect(find.text('Mobile money'), findsNothing, reason: 'remplacé par Orange Money et Moov Money');
    expect(find.text('Moov Money'), findsOneWidget);
    await tester.tap(find.text('Orange Money'));
    await tester.enterText(find.widgetWithText(TextField, 'Référence de la transaction (facultatif)'), 'OM-456');
    await tester.tap(find.text('Enregistrer l’encaissement'));
    await tester.pumpAndSettle();
    verify(
      () => repo.record(
        'o1',
        amountFcfa: 6000,
        method: PaymentMethod.orangeMoney,
        idempotencyKey: any(named: 'idempotencyKey'),
        reference: 'OM-456',
        note: null,
      ),
    ).called(1);
    expect(changed, 1);
    expect(find.textContaining('reçu REC-000002'), findsOneWidget);
  });

  testWidgets('responsable : annulation avec motif', (tester) async {
    await pump(tester, PaymentsTile(order: _order(payments: [_receipt], paid: 4000), staff: true), {
      'payments.record',
      'payments.void',
    });
    await tester.tap(find.text('Annuler'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Erreur de montant');
    await tester.pump();
    await tester.tap(find.text('Annuler l’encaissement'));
    await tester.pumpAndSettle();
    verify(() => repo.voidPayment('p1', 'Erreur de montant')).called(1);
  });

  testWidgets('journal de caisse : total et répartition', (tester) async {
    when(() => repo.journal(any(), any())).thenAnswer(
      (_) async => (
        items: [
          JournalEntry.fromJson({..._receipt, 'order_id': 'o1', 'order_number': 'BB-000001'}),
        ],
        totalFcfa: 4000,
        byMethod: {PaymentMethod.mobileMoney: 4000},
        canVoid: false,
      ),
    );
    await pump(tester, const SizedBox(height: 1600, child: AdminPaymentsPage()), {'payments.record'});
    expect(find.byKey(const ValueKey('journal-total')), findsOneWidget);
    expect(find.textContaining('Mobile money : 4'), findsOneWidget);
    expect(find.text('BB-000001'), findsOneWidget);
    expect(find.text('Annuler'), findsNothing);
  });

  testWidgets('journal de caisse : nom du client au lieu de « Client » (lot R1)', (tester) async {
    when(() => repo.journal(any(), any())).thenAnswer(
      (_) async => (
        items: [
          JournalEntry.fromJson({
            ..._receipt,
            'order_id': 'o1',
            'order_number': 'BB-000001',
            'customer_id': 'c1',
            'customer_name': 'Zongo Awa',
          }),
        ],
        totalFcfa: 4000,
        byMethod: {PaymentMethod.mobileMoney: 4000},
        canVoid: false,
      ),
    );
    await pump(tester, const SizedBox(height: 1600, child: AdminPaymentsPage()), {'payments.record'});
    expect(find.text('Zongo Awa'), findsOneWidget);
    expect(find.text('Client'), findsNothing);
  });

  test('retour de la liste de l’équipe : client lu (lot R1)', () {
    final r = ReturnRequest.fromJson({
      'id': 'r1',
      'order_id': 'o1',
      'order_item_id': 'i1',
      'reason': 'size',
      'wish': 'exchange',
      'status': 'pending',
      'created_at': '2026-12-19T08:00:00Z',
      'orders': {'number': 'BB-000001'},
      'customer_id': 'c1',
      'customer_name': 'Zongo Awa',
    });
    expect(r.orderNumber, 'BB-000001');
    expect(r.customerId, 'c1');
    expect(r.customerName, 'Zongo Awa');
  });
}

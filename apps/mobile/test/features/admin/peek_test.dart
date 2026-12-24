import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/core/supabase/providers.dart';
import 'package:burkibuy/features/admin/presentation/peek_panels.dart';

class _Repo extends Mock implements PeekRepository {}

void main() {
  testWidgets('aperçus (D106) : client retrouvé par sa commande, commande ; second appui = fermer', (tester) async {
    final repo = _Repo();
    when(() => repo.customer(userId: null, orderId: 'o1')).thenAnswer(
      (_) async => {
        'id': 'c1',
        'name': 'Zongo Awa',
        'since': '2026-12-13T10:00:00Z',
        'city': 'Bobo-Dioulasso',
        'whatsapp': '+22670000001',
        'stats': {'orders_count': 4, 'ordered_fcfa': 69500},
        'reviews_count': 1,
      },
    );
    when(() => repo.order('o1')).thenAnswer(
      (_) async => {
        'id': 'o1',
        'number': 'MM-000131',
        'status': 'approved',
        'fulfillment': 'delivery',
        'city': 'Ouagadougou',
        'created_at': '2026-12-17T09:00:00Z',
        'total_fcfa': 9000,
        'paid_fcfa': 0,
        'articles': 2,
        'thumbs': <String>[],
      },
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          peekRepositoryProvider.overrideWithValue(repo),
          myPermissionsProvider.overrideWith((ref) async => {'customers.read', 'orders.read'}),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: PeekLinks(customerName: 'Zongo Awa', orderId: 'o1', orderNumber: 'MM-000131'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('peek-customer-o1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('panel-customer')), findsOneWidget);
    expect(find.textContaining('Bobo-Dioulasso'), findsOneWidget);
    expect(find.text('WhatsApp'), findsOneWidget);
    expect(find.text('Fiche client'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('peek-order-o1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('panel-customer')), findsNothing);
    expect(find.text('Commande MM-000131'), findsOneWidget);
    expect(find.text('Ouvrir la commande'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('peek-order-o1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('panel-order')), findsNothing);
  });
}

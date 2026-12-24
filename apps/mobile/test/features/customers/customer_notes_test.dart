import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/features/customers/data/customer_notes_repository.dart';
import 'package:burkibuy/features/customers/presentation/customer_notes_tile.dart';
import 'package:burkibuy/features/orders/data/admin_orders_repository.dart';
import 'package:burkibuy/features/orders/presentation/admin/admin_order_page.dart';

class _Notes extends Mock implements CustomerNotesRepository {}

final _items = [
  CustomerNote.fromJson({
    'id': 'n1',
    'body': 'Préfère être livrée après 17 h.',
    'created_at': '2026-12-17T10:12:00Z',
    'author': 'Moussa K.',
    'role': 'Administrateur',
    'can_edit': true,
  }),
  CustomerNote.fromJson({
    'id': 'n2',
    'body': 'Geste de 500 F déjà fait.',
    'created_at': '2026-12-02T16:40:00Z',
    'author': 'Salif B.',
    'role': 'Vendeur',
    'can_edit': false,
  }),
];

void main() {
  late _Notes repo;

  setUp(() {
    repo = _Notes();
    when(() => repo.list('c1')).thenAnswer((_) async => (items: _items, canAdd: true));
    when(() => repo.save(any(), any(), id: any(named: 'id'))).thenAnswer((_) async {});
    when(() => repo.delete(any())).thenAnswer((_) async {});
  });

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [customerNotesRepositoryProvider.overrideWithValue(repo)],
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: CustomerNotesTile(userId: 'c1', customerName: 'Zongo Awa'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('notes de l’équipe : liste privée, droits de modification', (tester) async {
    await pump(tester);
    expect(find.text('Notes de l’équipe'), findsOneWidget);
    expect(find.text('Visible de l’équipe seulement'), findsOneWidget);
    expect(find.text('Préfère être livrée après 17 h.'), findsOneWidget);
    expect(find.byKey(const ValueKey('customer-note-menu-n1')), findsOneWidget);
    expect(find.byKey(const ValueKey('customer-note-menu-n2')), findsNothing);
  });

  testWidgets('ajouter une note depuis la feuille', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const ValueKey('customer-note-add')));
    await tester.pumpAndSettle();
    expect(find.text('Note sur Zongo Awa'), findsOneWidget);
    expect(find.textContaining('jamais par le client'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('customer-note-field')), 'Appeler avant de passer.');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('customer-note-save')));
    await tester.pumpAndSettle();
    verify(() => repo.save('c1', 'Appeler avant de passer.')).called(1);
    expect(find.text('Note sur Zongo Awa'), findsNothing);
  });

  testWidgets('modifier puis supprimer sa note', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const ValueKey('customer-note-menu-n1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Modifier'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('customer-note-field')), 'Après 18 h.');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('customer-note-save')));
    await tester.pumpAndSettle();
    verify(() => repo.save('c1', 'Après 18 h.', id: 'n1')).called(1);
    await tester.tap(find.byKey(const ValueKey('customer-note-menu-n1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Supprimer').last);
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Supprimer')));
    await tester.pumpAndSettle();
    verify(() => repo.delete('n1')).called(1);
    expect(find.text('Note supprimée.'), findsOneWidget);
  });

  test('fiche commande : rappel de la dernière note lu depuis admin_get_order', () {
    final last = {'body': 'Préfère après 17 h.', 'created_at': '2026-12-17T10:12:00Z', 'author': 'Moussa K.'};
    expect(AdminOrderDetail.parseCustomerNotes({'count': 2, 'last': last})?.count, 2);
    expect(AdminOrderDetail.parseCustomerNotes({'count': 0, 'last': null}), isNull);
    expect(AdminOrderDetail.parseCustomerNotes(null), isNull);
  });

  testWidgets('fiche commande : rappel affiché', (tester) async {
    var opened = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CustomerNoteReminder(
            notes: (count: 2, body: 'Préfère après 17 h.', at: DateTime.utc(2026, 12, 17, 10), author: 'Moussa K.'),
            onOpen: () => opened = true,
          ),
        ),
      ),
    );
    expect(find.text('Note de l’équipe'), findsOneWidget);
    expect(find.text('« Préfère après 17 h. »'), findsOneWidget);
    expect(find.textContaining('2 notes'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('order-customer-notes')));
    expect(opened, isTrue);
  });
}

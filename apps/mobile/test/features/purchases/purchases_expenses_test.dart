import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/core/supabase/providers.dart';
import 'package:burkibuy/design_system/components/mm_toast.dart';
import 'package:burkibuy/features/expenses/data/expenses_repository.dart';
import 'package:burkibuy/features/expenses/presentation/expenses_page.dart';
import 'package:burkibuy/features/purchases/data/purchases_repository.dart';
import 'package:burkibuy/features/purchases/presentation/product_cost_tile.dart';
import 'package:burkibuy/features/purchases/presentation/suppliers_pages.dart';

class _Purchases extends Mock implements PurchasesRepository {}

class _Expenses extends Mock implements ExpensesRepository {}

const _costs = ProductCosts(
  productId: 'p1',
  canEdit: true,
  onHand: 62,
  price: 5000,
  promoPrice: 4000,
  cost: 2497,
  sizes: [(size: 'M', price: 5000, cost: null), (size: 'XXL', price: 6000, cost: null)],
  unknownSold: 0,
  receipts: [],
);

void main() {
  late _Purchases purchases;
  late _Expenses expenses;

  setUpAll(() => registerFallbackValue(DateTime(2026)));
  setUp(() {
    purchases = _Purchases();
    expenses = _Expenses();
  });
  tearDown(MmToast.hide);

  Future<void> pump(WidgetTester tester, Widget child, Set<String> perms) async {
    tester.view.physicalSize = const Size(1080, 3600);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          purchasesRepositoryProvider.overrideWithValue(purchases),
          expensesRepositoryProvider.overrideWithValue(expenses),
          myPermissionsProvider.overrideWith((ref) async => perms),
        ],
        child: MaterialApp(home: child),
      ),
    );
    await tester.pumpAndSettle();
  }

  test('calculs : marge et coût moyen pondéré (mêmes règles que le serveur)', () {
    expect(marginOf(5000, 2497), (amount: 2503, pct: 50));
    expect(marginOf(5000, null), isNull);
    expect(weightedCost(42, 2400, 20, 2700), 2497);
    expect(weightedCost(0, 2400, 20, 2700), 2700);
  });

  group('Fiche article › prix d’achat (C8)', () {
    testWidgets('invisible sans « Statistiques financières »', (tester) async {
      await pump(tester, const Scaffold(body: ProductCostTile(productId: 'p1')), {'catalog.manage'});
      expect(find.byKey(const ValueKey('product-cost')), findsNothing);
      verifyNever(() => purchases.costs(any()));
    });

    testWidgets('marges, prix par taille, enregistrement', (tester) async {
      when(() => purchases.costs('p1')).thenAnswer((_) async => _costs);
      when(() => purchases.saveCosts('p1', any(), any())).thenAnswer((_) async => _costs);
      await pump(
        tester,
        const Scaffold(
          body: SingleChildScrollView(child: ProductCostTile(productId: 'p1')),
        ),
        {'catalog.manage', 'stats.finance'},
      );
      expect(find.text('2 503 F · 50 %'), findsOneWidget);
      expect(find.text('1 503 F · 38 %'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('size-cost-XXL')), '3000');
      await tester.pumpAndSettle();
      expect(find.text('50 %'), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('product-cost-save')));
      await tester.pumpAndSettle();
      verify(() => purchases.saveCosts('p1', 2497, {'M': '', 'XXL': '3000'})).called(1);
    });
  });

  group('Fournisseurs (C10)', () {
    testWidgets('liste et fiche avec historique et total', (tester) async {
      when(() => purchases.suppliers(search: any(named: 'search'), includeInactive: true)).thenAnswer(
        (_) async => (
          canManage: true,
          canFinance: true,
          items: [
            Supplier(
              id: 's1',
              name: 'Atelier Wend Panga',
              phone: '+226 70 11 22 33',
              city: 'Ouagadougou',
              note: 'Livre sous 5 jours',
              active: true,
              receipts: 1,
              lastAt: DateTime(2026, 12, 17),
              total: 54000,
            ),
          ],
        ),
      );
      when(
        () => purchases.purchases(
          supplierId: 's1',
          productId: null,
          from: any(named: 'from'),
        ),
      ).thenAnswer(
        (_) async => (
          canFinance: true,
          pieces: 20,
          total: 54000,
          avgCost: 2700,
          items: [
            Purchase(
              id: 'r1',
              at: DateTime(2026, 12, 17),
              productId: 'p1',
              productName: 'T-shirt Burkina Fière',
              quantity: 20,
              invoiceRef: 'FAC-2026-118',
              unitCost: 2700,
              total: 54000,
            ),
          ],
        ),
      );
      await pump(tester, const AdminSuppliersPage(), {'stock.read', 'stock.manage'});
      expect(find.text('Atelier Wend Panga'), findsOneWidget);
      expect(find.text('54 000 F'), findsOneWidget);
      expect(find.byKey(const ValueKey('supplier-add')), findsOneWidget);
      await pump(tester, const AdminSupplierPage(supplierId: 's1'), {'stock.read'});
      expect(find.text('Livre sous 5 jours'), findsOneWidget);
      expect(find.text('T-shirt Burkina Fière'), findsOneWidget);
      expect(find.textContaining('20 × 2 700 F'), findsOneWidget);
      expect(find.text('54 000 F'), findsNWidgets(3), reason: 'acheté, ligne, total');
    });
  });

  group('Dépenses (C9)', () {
    final items = [
      Expense(
        id: 'e1',
        spentOn: DateTime(2026, 12, 1),
        amount: 35000,
        categoryId: 'c1',
        category: 'Loyer',
        method: 'cash',
        note: 'Loyer boutique',
      ),
      Expense(
        id: 'e2',
        spentOn: DateTime(2026, 12, 5),
        amount: 5000,
        categoryId: 'c2',
        category: 'Publicité',
        method: 'orange_money',
        note: 'Affiches',
        cancelledAt: DateTime(2026, 12, 6),
        cancelReason: 'Saisie en double',
      ),
    ];

    setUp(() {
      when(() => expenses.list(any(), any())).thenAnswer(
        (_) async => (total: 35000, count: 1, cancelled: 1, byCategory: [(name: 'Loyer', amount: 35000)], items: items),
      );
      when(() => expenses.categories()).thenAnswer(
        (_) async => [
          (id: 'c1', name: 'Loyer', active: true, used: true),
          (id: 'c3', name: 'Emballage', active: true, used: false),
        ],
      );
      when(
        () => expenses.save(
          id: any(named: 'id'),
          spentOn: any(named: 'spentOn'),
          amount: any(named: 'amount'),
          categoryId: any(named: 'categoryId'),
          method: any(named: 'method'),
          note: any(named: 'note'),
          proofPath: any(named: 'proofPath'),
        ),
      ).thenAnswer((_) async {});
      when(() => expenses.cancel(any(), any())).thenAnswer((_) async {});
    });

    testWidgets('sans la permission : page fermée', (tester) async {
      await pump(tester, AdminExpensesPage(now: DateTime(2026, 12, 17)), {'stats.finance'});
      expect(find.textContaining('permission « Dépenses »'), findsOneWidget);
      verifyNever(() => expenses.list(any(), any()));
    });

    testWidgets('liste, annulée barrée avec motif, nouvelle dépense, annulation', (tester) async {
      await pump(tester, AdminExpensesPage(now: DateTime(2026, 12, 17)), {'expenses.manage'});
      verify(() => expenses.list(DateTime(2026, 12), DateTime(2026, 12, 17))).called(1);
      expect(find.text('35 000 F'), findsWidgets);
      expect(find.text('Annulée : Saisie en double'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('expense-new')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('expense-amount')), '3000');
      await tester.tap(find.byKey(const ValueKey('expense-cat-Emballage')));
      await tester.tap(find.byKey(const ValueKey('expense-method-moov_money')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('expense-save')));
      await tester.pumpAndSettle();
      verify(() => expenses.save(spentOn: DateTime(2026, 12, 17), amount: 3000, categoryId: 'c3', method: 'moov_money'))
          .called(1);
      await tester.tap(find.byKey(const ValueKey('expense-e1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('expense-cancel')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('expense-cancel-reason')), 'Erreur de montant');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Annuler la dépense'));
      await tester.pumpAndSettle();
      verify(() => expenses.cancel('e1', 'Erreur de montant')).called(1);
    });
  });
}

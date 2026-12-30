import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/core/supabase/providers.dart';
import 'package:burkibuy/features/catalog/data/catalog_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import 'package:burkibuy/design_system/components/mm_toast.dart';
import 'package:burkibuy/features/customers/data/customers_repository.dart';
import 'package:burkibuy/features/customers/presentation/admin_customer_page.dart';
import 'package:burkibuy/features/customers/presentation/admin_customers_page.dart';
import 'package:burkibuy/features/orders/presentation/order_detail_page.dart' show externalLinkLauncherProvider;

class _Repo extends Mock implements CustomersRepository {}

const _awa = {
  'id': 'c1',
  'name': 'Awa Zongo',
  'email': 'awa@test.bf',
  'whatsapp': '+22670000001',
  'status': 'active',
  'created_at': '2026-12-01T09:00:00Z',
  'orders_count': 2,
  'cancelled_count': 1,
  'ordered_fcfa': 10000,
  'paid_fcfa': 4000,
  'balance_fcfa': 6000,
  'last_order_at': '2026-12-14T09:00:00Z',
};

Map<String, dynamic> _detail({String status = 'active', bool canManage = true}) => {
  ..._awa,
  'status': status,
  'first_name': 'Awa',
  'last_name': 'Zongo',
  'profile_completed': true,
  'is_staff': false,
  'reviews_count': 1,
  'can_manage': canManage,
  'insights': {
    'avg_basket_fcfa': 5000,
    'preferred_payment': 'orange_money',
    'sizes': ['L', 'M'],
    'top_category': 'T-shirts',
    'loyal': true,
  },
  'reviews': [
    {
      'rating': 4,
      'comment': 'Très bien',
      'product_name': 'T-shirt Faso Queen',
      'created_at': '2026-12-14T10:00:00Z',
      'status': 'visible',
    },
  ],
  'stats': {
    'orders_count': 2,
    'cancelled_count': 1,
    'ordered_fcfa': 10000,
    'paid_fcfa': 4000,
    'balance_fcfa': 6000,
    'last_order_at': '2026-12-14T09:00:00Z',
  },
  'addresses': [
    {'id': 'a1', 'label': 'Maison', 'city': 'Ouagadougou', 'district': 'Gounghin', 'is_default': true},
  ],
  'orders': [
    {
      'id': 'o2',
      'number': 'BB-000002',
      'status': 'cancelled',
      'fulfillment': 'pickup',
      'total_fcfa': 5000,
      'paid_fcfa': 0,
      'articles': 1,
      'created_at': '2026-12-14T09:00:00Z',
    },
    {
      'id': 'o1',
      'number': 'BB-000001',
      'status': 'approved',
      'fulfillment': 'pickup',
      'total_fcfa': 10000,
      'paid_fcfa': 4000,
      'articles': 2,
      'created_at': '2026-12-13T09:00:00Z',
    },
  ],
};

void main() {
  late _Repo repo;
  final opened = <Uri>[];
  setUpAll(() => registerFallbackValue(CustomerSort.recent));
  setUp(() {
    repo = _Repo();
    opened.clear();
    when(
      () => repo.list(
        search: any(named: 'search'),
        sort: any(named: 'sort'),
        page: any(named: 'page'),
      ),
    ).thenAnswer((_) async => (items: [CustomerRow.fromJson(_awa)], total: 1));
    when(() => repo.setSuspended(any(), suspended: any(named: 'suspended'))).thenAnswer((_) async {});
  });
  tearDown(MmToast.hide);

  Future<GoRouter> pump(WidgetTester tester, String location, Set<String> perms) async {
    tester.view.physicalSize = const Size(1080, 2800);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      initialLocation: location,
      routes: [
        GoRoute(path: AdminCustomersPage.route, builder: (_, _) => const AdminCustomersPage()),
        GoRoute(
          path: AdminCustomerPage.route,
          builder: (_, s) => AdminCustomerPage(customerId: s.pathParameters['id']!),
        ),
        GoRoute(path: '/admin/commandes/:id', builder: (_, s) => Text('commande ${s.pathParameters['id']}')),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          customersRepositoryProvider.overrideWithValue(repo),
          myPermissionsProvider.overrideWith((ref) async => perms),
          externalLinkLauncherProvider.overrideWithValue((uri) async {
            opened.add(uri);
            return true;
          }),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    return router;
  }

  testWidgets('liste : indicateurs, recherche et tri', (tester) async {
    await pump(tester, AdminCustomersPage.route, {'customers.read'});
    expect(find.text('Awa Zongo'), findsOneWidget);
    expect(find.textContaining('2 commandes'), findsOneWidget);
    expect(find.textContaining('reste 6'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'BB-000001');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    verify(() => repo.list(search: 'BB-000001', sort: CustomerSort.recent, page: 0)).called(1);
    await tester.tap(find.byKey(const ValueKey('customers-sort')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Montant commandé').last);
    await tester.pumpAndSettle();
    verify(() => repo.list(search: 'BB-000001', sort: CustomerSort.amount, page: 0)).called(1);
  });

  testWidgets('sans permission : page fermée', (tester) async {
    await pump(tester, AdminCustomersPage.route, const {});
    expect(find.text('Cette page demande la permission « Clients ».'), findsOneWidget);
    verifyNever(
      () => repo.list(
        search: any(named: 'search'),
        sort: any(named: 'sort'),
        page: any(named: 'page'),
      ),
    );
  });

  testWidgets('fiche : chiffres, adresses, historique, contact', (tester) async {
    when(() => repo.detail('c1')).thenAnswer((_) async => CustomerDetail.fromJson(_detail()));
    final router = await pump(tester, AdminCustomerPage.routeFor('c1'), {'customers.read', 'customers.manage'});
    Future<void> tab(String label) async {
      final t = find.descendant(of: find.byType(TabBar), matching: find.text(label));
      await tester.ensureVisible(t);
      await tester.pumpAndSettle();
      await tester.tap(t);
      await tester.pumpAndSettle();
    }

    expect(find.text('Awa Zongo'), findsOneWidget);
    expect(find.textContaining('dont 1 annulée'), findsOneWidget);
    expect(find.textContaining('Gounghin'), findsOneWidget);
    expect(find.text('Fidèle'), findsOneWidget);
    expect(find.text('Orange Money'), findsOneWidget, reason: 'paiement préféré');
    expect(find.text('L, M'), findsOneWidget, reason: 'tailles achetées');
    expect(find.text('T-shirts'), findsOneWidget);
    await tester.tap(find.text('Écrire'));
    expect(opened.single.toString(), 'https://wa.me/22670000001');
    await tab('Avis 1');
    expect(find.textContaining('Très bien'), findsOneWidget);
    await tab('Commandes 2');
    expect(find.textContaining('BB-000002'), findsOneWidget);
    expect(find.textContaining('reste 6'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('peek-order-o1')));
    await tester.pumpAndSettle();
    expect(router.state.uri.toString(), '/admin/clients/c1', reason: 'le numéro ouvre l’aperçu, pas la page');
    await tester.ensureVisible(find.byKey(const ValueKey('peek-order-o1')));
    await tester.pumpAndSettle();
    final number = tester.getRect(find.byKey(const ValueKey('peek-order-o1')));
    await tester.tapAt(number.bottomLeft + const Offset(4, 8));
    await tester.pumpAndSettle();
    expect(router.state.uri.toString(), '/admin/commandes/o1');
  });

  testWidgets('suspension confirmée puis réactivation proposée', (tester) async {
    var status = 'active';
    when(() => repo.detail('c1')).thenAnswer((_) async => CustomerDetail.fromJson(_detail(status: status)));
    await pump(tester, AdminCustomerPage.routeFor('c1'), {'customers.read', 'customers.manage'});
    await tester.tap(find.byKey(const ValueKey('customer-status')));
    await tester.pumpAndSettle();
    expect(find.textContaining('ne pourra plus passer de commande'), findsOneWidget);
    status = 'suspended';
    await tester.tap(find.text('Suspendre').last);
    await tester.pumpAndSettle();
    verify(() => repo.setSuspended('c1', suspended: true)).called(1);
    expect(find.text('Réactiver'), findsOneWidget);
    expect(find.text('Suspendu'), findsOneWidget);
  });

  testWidgets('lecture seule : pas de bouton de statut', (tester) async {
    when(() => repo.detail('c1')).thenAnswer((_) async => CustomerDetail.fromJson(_detail(canManage: false)));
    await pump(tester, AdminCustomerPage.routeFor('c1'), {'customers.read'});
    expect(find.byKey(const ValueKey('customer-status')), findsNothing);
  });

  test('compte suspendu : le message du serveur est montré au client', () {
    const msg = 'Votre compte est suspendu. Contactez la boutique.';
    expect(mapCatalogError(const PostgrestException(message: msg, code: '42501')).message, msg);
    expect(
      mapCatalogError(const PostgrestException(message: 'Permission insuffisante.', code: '42501')).message,
      'Vous n\'avez pas la permission d\'effectuer cette action.',
    );
  });
}

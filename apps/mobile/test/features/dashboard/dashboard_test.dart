import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:monmood/core/supabase/providers.dart';
import 'package:monmood/features/dashboard/data/dashboard_repository.dart';
import 'package:monmood/features/dashboard/presentation/admin_dashboard_page.dart';

class _Repo extends Mock implements DashboardRepository {}

Map<String, dynamic> json({bool finance = true, bool stock = true}) => {
  'from': '2026-12-09',
  'to': '2026-12-15',
  'can_finance': finance,
  'can_stock': stock,
  'orders': {
    'placed': 3,
    'cancelled': 1,
    'handed_over': 0,
    'by_status': {'received': 1, 'approved': 1, 'cancelled': 1},
  },
  'to_handle': {'to_confirm': 1, 'to_prepare': 1, 'ready_for_pickup': 0, 'out_for_delivery': 0, 'delivery_failed': 0},
  'finance': finance
      ? {
          'ordered_fcfa': 18000,
          'cashed_fcfa': 4000,
          'average_basket_fcfa': 9000,
          'outstanding_fcfa': 14000,
          'handed_over_unpaid_fcfa': 0,
        }
      : null,
  'days': [
    for (var i = 9; i <= 15; i++)
      {
        'day': '2026-12-${i.toString().padLeft(2, '0')}',
        'orders': i == 15 ? 2 : (i == 14 ? 1 : 0),
        if (finance) 'ordered_fcfa': i == 15 ? 15000 : 0,
        if (finance) 'cashed_fcfa': i == 15 ? 4000 : 0,
      },
  ],
  'top_products': [
    {'product_id': 'p1', 'name': 'T-shirt', 'quantity': 3, if (finance) 'amount_fcfa': 15000},
  ],
  'customers': {'new': 2, 'buyers': 2},
  'stock_alerts': stock
      ? {
          'count': 1,
          'items': [
            {
              'product_name': 'Casquette',
              'sku': 'CA-U',
              'size': 'U',
              'color_name': null,
              'available': 0,
              'threshold': 10,
            },
          ],
        }
      : null,
};

void main() {
  late _Repo repo;
  setUpAll(() => registerFallbackValue(DateTime(2026)));
  setUp(() => repo = _Repo());

  Future<GoRouter> pump(WidgetTester tester, Set<String> perms) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      initialLocation: AdminDashboardPage.route,
      routes: [
        GoRoute(path: AdminDashboardPage.route, builder: (_, _) => const AdminDashboardPage()),
        GoRoute(path: '/admin/commandes', builder: (_, s) => Text('commandes ${s.uri.queryParameters['statut']}')),
        GoRoute(path: '/admin/catalogue', builder: (_, _) => const Text('catalogue')),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dashboardRepositoryProvider.overrideWithValue(repo),
          myPermissionsProvider.overrideWith((ref) async => perms),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    return router;
  }

  testWidgets('responsable : indicateurs, montants, stock, définitions', (tester) async {
    when(() => repo.load(any(), any())).thenAnswer((_) async => Dashboard.fromJson(json()));
    await pump(tester, {'stats.read', 'stats.finance', 'stock.read', 'orders.read'});
    expect(find.text('du 09/12 au 15/12'), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('kpi-placed')), matching: find.text('3')), findsOneWidget);
    expect(find.byKey(const ValueKey('kpi-ordered')), findsOneWidget);
    expect(find.byKey(const ValueKey('kpi-outstanding')), findsOneWidget);
    expect(find.text('Maximum : 2 le 15/12'), findsOneWidget);
    expect(find.textContaining('3 vendus · 15'), findsOneWidget);
    expect(find.text('rupture'), findsOneWidget);
    await tester.tap(find.text('Définitions des indicateurs'));
    await tester.pumpAndSettle();
    expect(find.textContaining('quelle que soit la date de la commande'), findsOneWidget);
  });

  testWidgets('sans stats.finance ni stock.read : ni montants ni stock', (tester) async {
    when(() => repo.load(any(), any())).thenAnswer((_) async => Dashboard.fromJson(json(finance: false, stock: false)));
    await pump(tester, {'orders.read'});
    expect(find.byKey(const ValueKey('kpi-ordered')), findsNothing);
    expect(find.byKey(const ValueKey('kpi-outstanding')), findsNothing);
    expect(find.textContaining('FCFA'), findsNothing);
    expect(find.textContaining('Stock en alerte'), findsNothing);
    expect(find.text('3 vendus'), findsOneWidget);
  });

  testWidgets('« À confirmer » ouvre les commandes filtrées ; période changée', (tester) async {
    when(() => repo.load(any(), any())).thenAnswer((_) async => Dashboard.fromJson(json()));
    final router = await pump(tester, {'orders.read', 'stats.read'});
    await tester.tap(find.text('Aujourd’hui'));
    await tester.pumpAndSettle();
    final captured = verify(() => repo.load(captureAny(), captureAny())).captured;
    expect(captured[captured.length - 2], captured.last, reason: 'aujourd’hui : début = fin');
    await tester.tap(find.byKey(const ValueKey('handle-to_confirm')));
    await tester.pumpAndSettle();
    expect(router.state.uri.toString(), '/admin/commandes?statut=received');
  });

  testWidgets('sans permission : page fermée', (tester) async {
    await pump(tester, {'catalog.manage'});
    expect(find.textContaining('Cette page demande la permission'), findsOneWidget);
    verifyNever(() => repo.load(any(), any()));
  });
}

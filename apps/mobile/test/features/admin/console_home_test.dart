import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:burkibuy/core/supabase/providers.dart';
import 'package:burkibuy/features/admin/data/console_repository.dart';
import 'package:burkibuy/features/admin/data/unpaid_orders.dart';
import 'package:burkibuy/features/admin/presentation/console_home_page.dart';
import 'package:burkibuy/features/profile/presentation/profile_providers.dart';

void main() {
  testWidgets('accueil : montants du jour, tâches du rôle, ouverture de la liste', (tester) async {
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const ConsoleHomePage()),
        GoRoute(
          path: '/admin/captures',
          builder: (_, _) => const Scaffold(body: Text('Écran captures')),
        ),
        GoRoute(
          path: '/admin/definitions',
          builder: (_, _) => const Scaffold(body: Text('Écran définitions')),
        ),
      ],
    );
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          consoleOverviewProvider.overrideWith(
            (ref) async => ConsoleOverview.fromJson({
              'cashed_week': 312500,
              'sales_week': 640000,
              'cashed_today': 12500,
              'cashed_sellers_today': 27500,
              'orders_today': 3,
              'proofs': 2,
              'to_confirm': 0,
              'for_sellers': 33100,
              'to_collect': 193500,
              'to_collect_orders': 7,
            }),
          ),
          profileProvider.overrideWith((ref) => Future.error('x')),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    // Lot 3 : un bandeau sur 7 jours, puis ce qui attend, comme sur la console Web.
    expect(find.text('Encaissé par BurkiBuy, 7 jours'), findsOneWidget);
    expect(find.textContaining('312'), findsOneWidget);
    expect(find.textContaining('Pour les vendeurs'), findsOneWidget);
    expect(find.textContaining('Reste à encaisser'), findsOneWidget);
    expect(find.text('Captures à vérifier'), findsOneWidget);
    expect(find.byKey(const ValueKey('task-proofs')), findsOneWidget);
    expect(find.byKey(const ValueKey('task-to_confirm')), findsNothing, reason: 'rien à confirmer : pas de tuile');
    await tester.tap(find.byKey(const ValueKey('home-definitions')));
    await tester.pumpAndSettle();
    expect(find.text('Écran définitions'), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('task-proofs')));
    await tester.pumpAndSettle();
    expect(find.text('Écran captures'), findsOneWidget);
  });

  testWidgets('accueil : commandes pas encore encaissées, déjà remises en tête, ouverture de la commande', (
    tester,
  ) async {
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const ConsoleHomePage()),
        GoRoute(
          path: '/admin/commandes/:id',
          builder: (_, s) => Scaffold(body: Text('Commande ${s.pathParameters['id']}')),
        ),
      ],
    );
    tester.view.physicalSize = const Size(1080, 3200);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          consoleOverviewProvider.overrideWith((ref) async => ConsoleOverview.fromJson({'cashed_today': 0})),
          profileProvider.overrideWith((ref) => Future.error('x')),
          myPermissionsProvider.overrideWith((ref) async => {'payments.record'}),
          unpaidOrdersProvider.overrideWith(
            (ref) async => unpaidOrdersFromJson({
              'count': 2,
              'total_fcfa': 9000,
              'handed_over_count': 1,
              'handed_over_fcfa': 6000,
              'items': [
                {
                  'id': 'o1',
                  'number': 'BB-000098',
                  'customer': 'Zongo Awa',
                  'status': 'collected',
                  'total_fcfa': 10000,
                  'paid_fcfa': 4000,
                  'balance_fcfa': 6000,
                  'handed_over': true,
                },
                {
                  'id': 'o2',
                  'number': 'BB-000131',
                  'customer': 'Kaboré Issa',
                  'status': 'received',
                  'total_fcfa': 3000,
                  'paid_fcfa': 0,
                  'balance_fcfa': 3000,
                  'handed_over': false,
                },
              ],
            }),
          ),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Pas encore encaissées'), findsOneWidget);
    expect(find.text('Pas payée'), findsOneWidget);
    expect(find.textContaining('payé 4'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('unpaid-o1')));
    await tester.pumpAndSettle();
    expect(find.text('Commande o1'), findsOneWidget);
  });
}

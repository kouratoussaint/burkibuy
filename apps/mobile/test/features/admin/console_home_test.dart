import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:monmood/features/admin/data/console_repository.dart';
import 'package:monmood/features/admin/presentation/console_home_page.dart';
import 'package:monmood/features/profile/presentation/profile_providers.dart';

void main() {
  testWidgets('accueil : montants du jour, tâches du rôle, ouverture de la liste', (tester) async {
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const ConsoleHomePage()),
        GoRoute(
          path: '/admin/captures',
          builder: (_, _) => const Scaffold(body: Text('Écran captures')),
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
            (ref) async => ConsoleOverview.fromJson({'cashed_today': 12500, 'orders_today': 3, 'proofs': 2}),
          ),
          profileProvider.overrideWith((ref) => Future.error('x')),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Encaissé aujourd\'hui'), findsOneWidget);
    expect(find.textContaining('12'), findsWidgets);
    expect(find.byKey(const ValueKey('task-proofs')), findsOneWidget);
    expect(find.byKey(const ValueKey('task-to_confirm')), findsNothing, reason: 'compteur absent pour ce rôle');
    await tester.tap(find.byKey(const ValueKey('task-proofs')));
    await tester.pumpAndSettle();
    expect(find.text('Écran captures'), findsOneWidget);
  });
}

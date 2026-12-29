import 'package:burkibuy/core/widgets/not_found_page.dart';
import 'package:burkibuy/features/admin/presentation/console_definitions_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('lot C1 : adresse inconnue de la console, écran en français et retour à la console', (tester) async {
    final router = GoRouter(
      initialLocation: '/admin/plus',
      errorBuilder: (_, state) => NotFoundPage(location: state.uri.path),
      routes: [
        GoRoute(
          path: '/admin',
          builder: (_, _) => const Scaffold(body: Text('Console')),
        ),
      ],
    );
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    expect(find.text('Cette page n\'existe plus'), findsOneWidget);
    expect(find.textContaining('GoException'), findsNothing);
    await tester.tap(find.text('Aller à l\'accueil de la console'));
    await tester.pumpAndSettle();
    expect(find.text('Console'), findsOneWidget);
  });

  testWidgets('lot C1 : définitions des chiffres, les mêmes que sur le Web', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: ConsoleDefinitionsPage()));
    for (final t in [
      'Ventes',
      'Encaissé par BurkiBuy',
      'Encaissé par les vendeurs',
      'Pour les vendeurs',
      'Reste à encaisser',
    ]) {
      expect(find.text(t), findsOneWidget);
    }
  });
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/design_system/components/mm_toast.dart';
import 'package:burkibuy/features/catalog/data/catalog_repository.dart';
import 'package:burkibuy/features/profile/data/account_deletion_repository.dart';
import 'package:burkibuy/features/profile/presentation/delete_account_page.dart';

class _Repo extends Mock implements AccountDeletionRepository {}

void main() {
  late _Repo repo;
  setUp(() => repo = _Repo());
  tearDown(MmToast.hide);

  Future<GoRouter> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 4400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      initialLocation: DeleteAccountPage.route,
      routes: [
        GoRoute(
          path: DeleteAccountPage.route,
          builder: (_, _) => const DeleteAccountPage(afterDeletion: '/connexion'),
        ),
        GoRoute(
          path: '/connexion',
          builder: (_, _) => const Scaffold(body: Text('connexion')),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [accountDeletionRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    return router;
  }

  testWidgets('explique ce qui est effacé, annulé et gardé ; confirmation par SUPPRIMER', (tester) async {
    when(() => repo.preview()).thenAnswer((_) async => (isStaff: false, openOrders: 1, keptOrders: 2, reviews: 1));
    when(() => repo.deleteMyAccount(any())).thenAnswer((_) async {});
    final router = await pump(tester);
    expect(find.byKey(const ValueKey('open-orders')), findsOneWidget);
    expect(find.textContaining('Vos 2 commandes terminées et leurs paiements restent'), findsOneWidget);
    final button = find.widgetWithText(FilledButton, 'Supprimer mon compte');
    MmButtonFinder.expectDisabled(tester, 'Supprimer mon compte');
    await tester.enterText(find.byKey(const ValueKey('delete-confirm')), 'supprimer');
    await tester.pump();
    MmButtonFinder.expectDisabled(tester, 'Supprimer mon compte');
    await tester.enterText(find.byKey(const ValueKey('delete-confirm')), 'SUPPRIMER');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.delete_forever_outlined));
    await tester.pumpAndSettle();
    verify(() => repo.deleteMyAccount('SUPPRIMER')).called(1);
    expect(router.state.uri.toString(), '/connexion');
    expect(find.text('Votre compte a été supprimé.'), findsOneWidget);
    expect(button, findsNothing);
  });

  testWidgets('compte de l’équipe : suppression non proposée', (tester) async {
    when(() => repo.preview()).thenAnswer((_) async => (isStaff: true, openOrders: 0, keptOrders: 0, reviews: 0));
    await pump(tester);
    expect(find.textContaining('Ce compte fait partie de l’équipe'), findsOneWidget);
    expect(find.byKey(const ValueKey('delete-confirm')), findsNothing);
  });

  testWidgets('erreur du serveur affichée', (tester) async {
    when(() => repo.preview()).thenAnswer((_) async => (isStaff: false, openOrders: 0, keptOrders: 0, reviews: 0));
    when(() => repo.deleteMyAccount(any())).thenThrow(const CatalogFailure('Tapez SUPPRIMER pour confirmer.'));
    await pump(tester);
    await tester.enterText(find.byKey(const ValueKey('delete-confirm')), 'SUPPRIMER');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.delete_forever_outlined));
    await tester.pumpAndSettle();
    expect(find.text('Tapez SUPPRIMER pour confirmer.'), findsWidgets);
  });
}

/// Le bouton MmButton est désactivé quand onPressed est nul.
abstract final class MmButtonFinder {
  static void expectDisabled(WidgetTester tester, String label) {
    final buttons = tester.widgetList<ButtonStyleButton>(
      find.ancestor(
        of: find.byIcon(Icons.delete_forever_outlined),
        matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
      ),
    );
    expect(buttons, isNotEmpty);
    expect(buttons.every((b) => b.onPressed == null), isTrue);
  }
}

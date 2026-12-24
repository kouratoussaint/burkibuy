import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/features/legal/terms_update_page.dart';
import 'package:burkibuy/features/profile/data/profile_repository.dart';
import 'package:burkibuy/features/profile/presentation/profile_providers.dart';

class _Repo extends Mock implements ProfileRepository {}

void main() {
  testWidgets('nouvelle version : acceptation obligatoire, puis retour', (tester) async {
    final repo = _Repo();
    when(() => repo.acceptTerms('2026-12-16')).thenAnswer((_) async {});
    final router = GoRouter(
      initialLocation: '/accueil',
      routes: [
        GoRoute(
          path: '/accueil',
          builder: (_, _) => const Scaffold(body: Text('accueil')),
        ),
        GoRoute(
          path: TermsUpdatePage.route,
          builder: (_, s) => TermsUpdatePage(version: s.uri.queryParameters['version']!, signInRoute: '/connexion'),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [profileRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    router.push('${TermsUpdatePage.route}?version=2026-12-16');
    await tester.pumpAndSettle();
    expect(find.text('Nos conditions ont été mises à jour le 16/12/2026.'), findsOneWidget);
    expect(find.byType(BackButton), findsNothing);
    await tester.tap(find.text('J’accepte'));
    await tester.pumpAndSettle();
    verify(() => repo.acceptTerms('2026-12-16')).called(1);
    expect(find.text('accueil'), findsOneWidget);
  });
}

import 'package:burkibuy/core/router/app_router.dart';
import 'package:burkibuy/core/router/open_link.dart';
import 'package:burkibuy/core/rules/app_guide.dart';
import 'package:burkibuy/core/supabase/providers.dart';
import 'package:burkibuy/features/admin/domain/opening_page.dart';
import 'package:burkibuy/features/admin/data/rules_repository.dart' show OpeningPage;
import 'package:burkibuy/features/auth/data/auth_repository.dart';
import 'package:burkibuy/features/auth/presentation/splash_page.dart';
import 'package:burkibuy/features/daily/daily.dart';
import 'package:burkibuy/features/home/presentation/home_shell_page.dart' show homeAccountTab, homeTabRequestProvider;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Auth extends Mock implements AuthRepository {}

class _Daily extends Mock implements DailyRepository {}

void main() {
  late _Daily daily;
  late ProviderContainer scope;
  late GoRouter router;

  setUp(() {
    daily = _Daily();
    when(() => daily.opened(any())).thenAnswer((_) async {});
  });

  Future<void> start(WidgetTester tester, {Map<String, Object> prefs = const {GuideMemory.legacyKey: true}}) async {
    SharedPreferences.setMockInitialValues(prefs);
    Widget page(String t) => Scaffold(appBar: AppBar(), body: Text(t));
    router = GoRouter(
      routes: [
        GoRoute(
          path: Routes.splash,
          builder: (_, _) => const SplashPage(guideWait: Duration.zero),
        ),
        GoRoute(path: Routes.home, builder: (_, _) => page('accueil')),
        GoRoute(path: Routes.onboarding, builder: (_, _) => page('guide')),
        GoRoute(path: '/admin', builder: (_, _) => page('console')),
        GoRoute(path: '/offre-du-jour', builder: (_, s) => page('offre ${s.uri.queryParameters['article']}')),
        GoRoute(path: '/commandes/:id', builder: (_, s) => page('commande ${s.pathParameters['id']}')),
      ],
    );
    scope = ProviderContainer(
      overrides: [
        dailyRepositoryProvider.overrideWithValue(daily),
        authRepositoryProvider.overrideWithValue(_Auth()),
        currentUserIdProvider.overrideWithValue('u1'),
        appGuideProvider.overrideWith((ref) async => const AppGuide()),
      ],
    );
    addTearDown(scope.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: scope,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  }

  testWidgets('application fermée : la notification reste ouverte après le démarrage, Retour mène à l’accueil', (
    tester,
  ) async {
    await start(tester);
    scope.read(linkOpenerProvider)(router, '/offre-du-jour?article=p1&rdv=s1');
    await settle(tester);
    expect(find.text('offre p1'), findsOneWidget);
    verify(() => daily.opened('s1')).called(1);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('accueil'), findsOneWidget);
  });

  testWidgets('elle passe avant la page d’ouverture de l’équipe et avant le guide', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await OpeningMemory.save('u1', OpeningPage.team);
    final saved = {for (final k in (await SharedPreferences.getInstance()).getKeys()) k: 'team' as Object};
    await start(tester, prefs: saved);
    scope.read(linkOpenerProvider)(router, '/commandes/42');
    await settle(tester);
    expect(find.text('commande 42'), findsOneWidget);
    expect(find.text('console'), findsNothing);
  });

  testWidgets('application ouverte : écran posé par-dessus ; l’accueil ne s’empile pas', (tester) async {
    await start(tester);
    await settle(tester);
    expect(find.text('accueil'), findsOneWidget);
    scope.read(linkOpenerProvider)(router, '/commandes/7');
    await tester.pumpAndSettle();
    expect(find.text('commande 7'), findsOneWidget);
    scope.read(linkOpenerProvider)(router, '/accueil?onglet=compte');
    await tester.pumpAndSettle();
    expect(find.text('accueil'), findsOneWidget);
    expect(router.canPop(), isFalse);
    expect(scope.read(homeTabRequestProvider), homeAccountTab);
  });

  test('chaque lien envoyé par le serveur a son écran dans l’application', () {
    final auth = _Auth();
    when(() => auth.changes).thenAnswer((_) => const Stream.empty());
    final scope = ProviderContainer(overrides: [authRepositoryProvider.overrideWithValue(auth)]);
    addTearDown(scope.dispose);
    final config = scope.read(routerProvider).configuration;
    const id = '826d6934-54af-4c85-9cf6-b38ac2ed3a29';
    for (final (link, route) in const [
      ('/accueil', '/accueil'),
      ('/accueil?onglet=compte', '/accueil'),
      ('/offre-du-jour?article=$id', '/offre-du-jour'),
      ('/decouvrir/promo', '/decouvrir/:vue'),
      ('/decouvrir/nouveautes', '/decouvrir/:vue'),
      ('/boutiques', '/boutiques'),
      ('/boutique/$id', '/boutique/:id'),
      ('/boutique/produit/$id', '/boutique/produit/:id'),
      ('/boutique/produit/$id/questions', '/boutique/produit/:id/questions'),
      ('/panier', '/panier'),
      ('/commandes/$id', '/commandes/:id'),
      ('/profil/offres', '/profil/offres'),
      ('/profil/points', '/profil/points'),
      ('/profil/retours/$id', '/profil/retours/:id'),
      ('/ma-boutique', '/ma-boutique'),
      ('/ma-boutique/argent', '/ma-boutique/argent'),
      ('/ma-boutique/article/$id', '/ma-boutique/article/:id'),
      ('/ma-boutique/articles', '/ma-boutique/articles'),
      ('/ma-boutique/avis', '/ma-boutique/avis'),
      ('/ma-boutique/badge', '/ma-boutique/badge'),
      ('/ma-boutique/banniere', '/ma-boutique/banniere'),
      ('/ma-boutique/commandes/$id', '/ma-boutique/commandes/:id'),
      ('/ma-boutique/promotions', '/ma-boutique/promotions'),
      ('/ma-boutique/questions', '/ma-boutique/questions'),
      ('/ma-boutique/retours/$id', '/ma-boutique/retours/:id'),
      ('/ma-boutique/retraits', '/ma-boutique/retraits'),
      ('/admin/avis?vue=questions', '/admin/avis'),
      ('/admin/badges/$id', '/admin/badges/:id'),
      ('/admin/captures', '/admin/captures'),
      ('/admin/catalogue?section=stock', '/admin/catalogue'),
      ('/admin/clients/$id', '/admin/clients/:id'),
      ('/admin/commandes/$id', '/admin/commandes/:id'),
      ('/admin/commandes/$id/vendeurs', '/admin/commandes/:id/vendeurs'),
      ('/admin/livraisons', '/admin/livraisons'),
      ('/admin/marques', '/admin/marques'),
      ('/admin/retours', '/admin/retours'),
      ('/admin/retraits', '/admin/retraits'),
      ('/admin/retraits/$id', '/admin/retraits/:id'),
      ('/admin/signalements/$id', '/admin/signalements/:id'),
      ('/admin/tableau-de-bord', '/admin/tableau-de-bord'),
    ]) {
      final m = config.findMatch(Uri.parse(link));
      expect(m.isError, isFalse, reason: link);
      expect(m.fullPath, route, reason: link);
    }
  });
}

import 'package:burkibuy/core/router/app_router.dart';
import 'package:burkibuy/core/rules/app_guide.dart';
import 'package:burkibuy/core/supabase/providers.dart';
import 'package:burkibuy/features/admin/data/rules_repository.dart';
import 'package:burkibuy/features/admin/presentation/admin_guide_page.dart';
import 'package:burkibuy/features/auth/presentation/onboarding_page.dart';
import 'package:burkibuy/features/home/presentation/home_bubbles.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Rules extends Mock implements RulesRepository {}

/// Faux accueil : la recherche en haut, le panier, la barre du bas.
class _Home extends StatelessWidget {
  const _Home();

  @override
  Widget build(BuildContext context) => const Stack(
    children: [
      Scaffold(
        body: Column(
          children: [
            GuideTarget(
              spot: GuideSpot.cart,
              child: SizedBox(width: 48, height: 48, child: Text('panier')),
            ),
            GuideTarget(
              spot: GuideSpot.search,
              child: SizedBox(height: 50, width: 300, child: Text('recherche')),
            ),
          ],
        ),
        bottomNavigationBar: GuideTarget(
          spot: GuideSpot.articles,
          child: SizedBox(height: 64, child: Text('barre')),
        ),
      ),
      Positioned.fill(child: HomeBubblesLayer()),
    ],
  );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> pump(
    WidgetTester tester, {
    AppGuide guide = const AppGuide(),
    Size size = const Size(390, 844),
    double text = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      initialLocation: Routes.onboarding,
      routes: [
        GoRoute(path: Routes.onboarding, builder: (_, _) => const OnboardingPage()),
        GoRoute(path: Routes.home, builder: (_, _) => const _Home()),
      ],
    );
    final scope = ProviderContainer(overrides: [appGuideProvider.overrideWith((ref) async => guide)]);
    addTearDown(scope.dispose);
    await scope.read(appGuideProvider.future);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: scope,
        child: MaterialApp.router(
          routerConfig: router,
          builder: (c, child) => MediaQuery(
            data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(text)),
            child: child!,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> next(WidgetTester tester, [String key = 'guide-next']) async {
    await tester.tap(find.byKey(ValueKey(key)));
    await tester.pumpAndSettle();
  }

  testWidgets('commande pas à pas, protection, puis quatre bulles sur l’accueil', (tester) async {
    await pump(tester);
    expect(find.text('Suivez votre commande pas à pas'), findsOneWidget);
    expect(find.text('Recevez'), findsOneWidget);
    await next(tester);
    expect(find.text('Votre achat est protégé'), findsOneWidget);
    expect(find.text('7 jours pour un retour'), findsOneWidget);
    expect(find.text('Payez toujours dans BurkiBuy'), findsOneWidget);
    await next(tester);
    for (final (i, t) in ['Cherchez ici', 'Tous les articles', 'Votre panier', 'Votre compte'].indexed) {
      expect(find.text(t), findsOneWidget);
      expect(find.text('${i + 1} sur 4'), findsOneWidget);
      await next(tester, 'bubble-next');
    }
    expect(find.byKey(const ValueKey('bubble-next')), findsNothing);
    expect(GuideMemory.seen(await SharedPreferences.getInstance()), 1);
  });

  testWidgets('« Passer » mène à l’accueil, sans bulles', (tester) async {
    await pump(tester);
    await next(tester, 'guide-skip');
    expect(find.text('barre'), findsOneWidget);
    expect(find.byKey(const ValueKey('bubble-next')), findsNothing);
  });

  testWidgets('délai de retour réglé, retours fermés, partie coupée', (tester) async {
    const off = GuidePart(on: false, items: []);
    await pump(
      tester,
      guide: const AppGuide(order: off, bubbles: off, returnDays: 3),
    );
    expect(find.text('3 jours pour un retour'), findsOneWidget);
    expect(find.text('C’est parti'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await pump(
      tester,
      guide: const AppGuide(order: off, bubbles: off, returns: false),
    );
    expect(find.textContaining('pour un retour'), findsNothing);
    expect(find.text('BurkiBuy décide si besoin'), findsOneWidget);
  });

  testWidgets('petit téléphone et très grand texte : rien ne déborde', (tester) async {
    await pump(tester, size: const Size(320, 568), text: 1.6);
    await next(tester);
    await next(tester);
    for (var i = 0; i < 4; i++) {
      await next(tester, 'bubble-next');
    }
    expect(tester.takeException(), isNull);
  });

  test('textes incomplets de la console : ceux de l’application complètent', () {
    final g = AppGuide.fromJson({
      'version': 3,
      'order': {
        'on': false,
        'title': ' Ma commande ',
        'items': [
          {'title': 'Un', 'text': ''},
        ],
      },
    });
    expect((g.version, g.order.on, g.order.title, g.order.items.first.title), (3, false, 'Ma commande', 'Un'));
    expect(g.order.items.first.text, 'Plusieurs boutiques, un seul panier.');
    expect(g.order.items, hasLength(4));
    expect(AppGuide.fromJson(g.toJson()).toJson(), g.toJson());
  });

  testWidgets('console : couper une partie, changer un texte, montrer de nouveau', (tester) async {
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final rules = _Rules();
    when(rules.settings).thenAnswer((_) async => {'app.guide': const AppGuide().toJson()});
    when(rules.showGuideAgain).thenAnswer((_) async => 2);
    when(() => rules.save(any())).thenAnswer((_) async {});
    final router = GoRouter(
      initialLocation: '/reglages/guide',
      routes: [
        GoRoute(
          path: '/reglages',
          builder: (_, _) => const Text('réglages'),
          routes: [GoRoute(path: 'guide', builder: (_, _) => const AdminGuidePage())],
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          rulesRepositoryProvider.overrideWithValue(rules),
          myPermissionsProvider.overrideWith((ref) async => {'settings.manage'}),
          appGuideProvider.overrideWith((ref) async => const AppGuide()),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    await next(tester, 'guide-again');
    await next(tester, 'guide-again-go');
    verify(rules.showGuideAgain).called(1);
    await next(tester, 'guide-bubbles');
    await next(tester, 'guide-edit-order');
    await tester.enterText(find.byKey(const ValueKey('guide-title')), '');
    await tester.tap(find.text('Valider les textes'));
    await tester.pumpAndSettle();
    expect(find.text('À remplir'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('guide-title')), 'Ma commande');
    await tester.tap(find.text('Valider les textes'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5));
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();
    final sent = verify(() => rules.save(captureAny())).captured.single as Map<String, dynamic>;
    final g = AppGuide.fromJson(sent['app.guide']);
    expect((g.version, g.order.title, g.bubbles.on, g.protection.on), (2, 'Ma commande', false, true));
  });
}

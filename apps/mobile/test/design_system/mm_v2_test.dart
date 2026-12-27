import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/design_system/components/mm_v2.dart';
import 'package:burkibuy/design_system/theme.dart';
import 'package:burkibuy/features/catalog/data/shop_repository.dart';
import 'package:burkibuy/features/catalog/domain/shop_models.dart';
import 'package:burkibuy/features/catalog/presentation/shop/shop_providers.dart';
import 'package:burkibuy/features/catalog/presentation/shop/shop_widgets.dart';
import 'package:burkibuy/features/reviews/presentation/review_widgets.dart';

import '../features/catalog/shop_test_data.dart';

class _MockShop extends Mock implements ShopRepository {}

String _plain(WidgetTester tester, Finder f) => tester
    .widgetList<Text>(find.descendant(of: f, matching: find.byType(Text)))
    .map((t) => t.data ?? t.textSpan?.toPlainText() ?? '')
    .join(' | ')
    .replaceAll(RegExp(r'[\s  ]+'), ' ');

void main() {
  test('réseau coupé : message simple, sans détail technique', () {
    const raw = 'ClientException with SocketException: Failed host lookup: abc.supabase.co';
    expect(mmErrorMessage(Exception(raw), 'Impossible.'), 'Connexion impossible. Vérifiez votre réseau et réessayez.');
    expect(mmIsOffline(Exception(raw)), isTrue);
  });

  group('Prix v2', () {
    Future<void> pumpPrice(WidgetTester tester, Widget w, {double width = 140}) => tester.pumpWidget(
      MaterialApp(
        theme: MmTheme.light(),
        home: Scaffold(
          body: Center(
            child: SizedBox(width: width, child: w),
          ),
        ),
      ),
    );

    testWidgets('montant, devise, ancien prix et remise ; deux lignes', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpPrice(tester, const MmPrice(current: 4000, regular: 5000, discount: '−1 000 F'));
      expect(_plain(tester, find.byType(MmPrice)), '4 000 F | 5 000 F −1 000 F');
      expect(find.bySemanticsLabel(RegExp(r'^4.000 francs CFA$')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp(r'^Au lieu de 5.000 francs CFA, remise −1 000 F$')), findsOneWidget);
      await pumpPrice(tester, const MmPrice(current: 4000, regular: 5000));
      expect(_plain(tester, find.byType(MmPrice)), '4 000 F | 5 000 F', reason: 'carte : remise avant le nom');
      semantics.dispose();
    });

    testWidgets('sans promotion : une seule valeur, la seconde ligne reste réservée', (tester) async {
      await pumpPrice(tester, const MmPrice(current: 4000, regular: 4000));
      expect(_plain(tester, find.byType(MmPrice)), '4 000 F');
      final withPromo = tester.getSize(find.byType(MmPrice)).height;
      await pumpPrice(tester, const MmPrice(current: 4000, regular: 5000));
      expect(tester.getSize(find.byType(MmPrice)).height, withPromo);
    });

    testWidgets('grand montant dans une carte étroite, texte agrandi : rien ne déborde', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpPrice(tester, const MmPrice(current: 175000, regular: 210000, fromPrefix: true), width: 110);
      expect(tester.takeException(), isNull);
      expect(_plain(tester, find.byType(MmPrice)), startsWith('Dès 175 000 F'));
    });
  });

  group('Ligne note et ventes', () {
    Future<void> pumpLine(WidgetTester tester, Widget w) => tester.pumpWidget(MaterialApp(home: Scaffold(body: w)));

    testWidgets('ventes affichées seulement quand le réglage les laisse passer (seuil filtré en amont)', (
      tester,
    ) async {
      await pumpLine(tester, const MmRatingLine(average: 4.6, sold: 120));
      expect(_plain(tester, find.byType(MmRatingLine)), endsWith(' 4,6 · 120 vendus'));
      await pumpLine(tester, const MmRatingLine(average: 4.6));
      expect(_plain(tester, find.byType(MmRatingLine)), endsWith(' 4,6'));
      await pumpLine(tester, const MmRatingLine(sold: 1, stars: true));
      expect(_plain(tester, find.byType(MmRatingLine)), endsWith(' · 1 vendu'));
      expect(find.byIcon(Icons.star_outline_rounded), findsNWidgets(5), reason: 'sans note : étoiles vides');
      await pumpLine(tester, const MmRatingLine());
      expect(find.byType(Text), findsNothing);
      expect(tester.getSize(find.byType(MmRatingLine)).height, greaterThan(0), reason: 'hauteur réservée');
    });
  });

  group('Cartes v2 en grille (360 dp)', () {
    final catalog = ShopCatalog.fromJson(shopCatalogJson);

    Future<void> pumpGrid(WidgetTester tester, {double scale = 1}) async {
      tester.view.physicalSize = const Size(360 * 3, 900 * 3);
      tester.view.devicePixelRatio = 3;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final repo = _MockShop();
      when(repo.cachedFavorites).thenAnswer((_) async => <String>{});
      when(repo.fetchFavorites).thenAnswer((_) async => <String>{});
      when(() => repo.publicUrl(any())).thenReturn('');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            shopRepositoryProvider.overrideWithValue(repo),
            catalogImageLoaderProvider.overrideWithValue(
              (url, {required fit, required decodeWidth, required placeholder}) => placeholder,
            ),
            salesCountsProvider.overrideWith((ref) async => {'p-ts': 120, 'p-mug': 4}),
            ratingSummariesProvider.overrideWith((ref) async => {'p-ts': (average: 4.6, count: 38)}),
          ],
          child: MaterialApp(
            theme: MmTheme.light(),
            home: Scaffold(
              body: CustomScrollView(
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.all(10),
                    sliver: ProductGrid(products: catalog.products, onOpen: (_) {}),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    for (final scale in [1.0, 1.3]) {
      testWidgets('taille de texte ×$scale : cartes de même hauteur, rien de coupé', (tester) async {
        await pumpGrid(tester, scale: scale);
        expect(tester.takeException(), isNull, reason: 'aucun débordement');
        final cards = find.byType(ProductCard);
        expect(cards, findsNWidgets(2));
        expect(tester.getSize(cards.at(0)).height, tester.getSize(cards.at(1)).height);
        expect(find.textContaining('120 vendus', findRichText: true), findsOneWidget);
        expect(find.textContaining('4 vendus', findRichText: true), findsOneWidget);
        expect(find.textContaining('(38)', findRichText: true), findsNothing, reason: 'pas de nombre d’avis');
      });
    }
  });

  testWidgets('Barre du design mixte : cinq entrées, bouton central, appui et sélection, 360 dp sans débordement', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var picked = -1;
    const items = <MmNavItem>[
      (icon: Icons.home_outlined, selected: Icons.home, label: 'Accueil', badge: 0),
      (icon: Icons.category_outlined, selected: Icons.category, label: 'Catégories', badge: 0),
      (icon: Icons.grid_view_rounded, selected: Icons.grid_view_rounded, label: 'Articles', badge: 0),
      (icon: Icons.storefront_outlined, selected: Icons.storefront, label: 'Boutiques', badge: 0),
      (icon: Icons.person_outline, selected: Icons.person, label: 'Compte', badge: 2),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: MmCenterNav(items: items, selectedIndex: 0, onSelected: (i) => picked = i),
        ),
      ),
    );
    for (final l in ['Accueil', 'Catégories', 'Articles', 'Boutiques', 'Compte']) {
      expect(find.text(l), findsOneWidget);
    }
    expect(find.bySemanticsLabel('Compte, 2'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('nav-2')));
    expect(picked, 2);
    await tester.tap(find.text('Boutiques'));
    expect(picked, 3);
    expect(tester.takeException(), isNull);
  });

  group('États v2', () {
    testWidgets('erreur hors connexion : message et « Réessayer »', (tester) async {
      var retried = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MmErrorState(message: 'Connexion impossible.', offline: true, onRetry: () => retried++),
          ),
        ),
      );
      expect(find.text('Pas de connexion'), findsOneWidget);
      await tester.tap(find.text('Réessayer'));
      expect(retried, 1);
      expect(mmIsOffline(Exception('x')), isFalse);
    });

    testWidgets('liste en chargement : squelettes, sans débordement', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: MmListSkeleton())),
        ),
      );
      expect(find.byType(MmSkeleton), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });
}

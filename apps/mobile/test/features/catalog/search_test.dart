import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/design_system/theme.dart';
import 'package:burkibuy/features/catalog/data/shop_repository.dart';
import 'package:burkibuy/features/catalog/domain/shop_models.dart';
import 'package:burkibuy/features/catalog/presentation/shop/home_v2_widgets.dart';
import 'package:burkibuy/features/catalog/presentation/shop/search_page.dart';
import 'package:burkibuy/features/catalog/presentation/shop/shop_providers.dart';
import 'package:burkibuy/features/catalog/presentation/shop/shop_widgets.dart';

import 'shop_test_data.dart';

class _MockShop extends Mock implements ShopRepository {}

void main() {
  late _MockShop repo;
  setUp(() {
    repo = _MockShop();
    when(repo.cachedCatalog).thenAnswer((_) async => null);
    when(repo.fetchCatalog).thenAnswer((_) async => ShopCatalog.fromJson(shopCatalogJson));
    when(repo.recentSearches).thenAnswer((_) async => ['casquette']);
    when(repo.trendingSearches).thenAnswer((_) async => ['t-shirt']);
    when(() => repo.addRecentSearch(any())).thenAnswer((_) async {});
    when(() => repo.logSearch(any())).thenAnswer((_) async {});
    when(repo.clearRecentSearches).thenAnswer((_) async {});
    when(() => repo.publicUrl(any())).thenReturn('');
  });

  Future<List<SearchResult?>> pump(WidgetTester tester) async {
    final results = <SearchResult?>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          shopRepositoryProvider.overrideWithValue(repo),
          catalogImageLoaderProvider.overrideWithValue(
            (url, {required fit, required decodeWidth, required placeholder}) => placeholder,
          ),
        ],
        child: MaterialApp(
          theme: MmTheme.light(),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async => results.add(
                  await Navigator.of(context).push<SearchResult>(MaterialPageRoute(builder: (_) => const SearchPage())),
                ),
                child: const Text('ouvrir'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('ouvrir'));
    await tester.pumpAndSettle();
    return results;
  }

  testWidgets('sans saisie : récentes, tendances, catégories ; effacer les récentes', (tester) async {
    await pump(tester);
    expect(find.text('Recherches récentes'), findsOneWidget);
    expect(find.text('casquette'), findsOneWidget);
    expect(find.text('Tendances'), findsOneWidget);
    expect(find.text('t-shirt'), findsOneWidget);
    expect(find.text('Catégories'), findsOneWidget);
    await tester.tap(find.text('Effacer'));
    await tester.pumpAndSettle();
    verify(repo.clearRecentSearches).called(1);
  });

  testWidgets('saisie avec faute : suggestion, validation enregistrée et comptée', (tester) async {
    final results = await pump(tester);
    await tester.enterText(find.byKey(const ValueKey('search-field')), 'tshirt');
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('T-shirt unisexe'), findsOneWidget, reason: 'faute tolérée');
    await tester.tap(find.byKey(const ValueKey('search-all')));
    await tester.pumpAndSettle();
    expect(results.single?.query, 'tshirt');
    verify(() => repo.addRecentSearch('tshirt')).called(1);
    verify(() => repo.logSearch('tshirt')).called(1);
  });

  testWidgets('accueil : garanties et bannière en cours', (tester) async {
    final opened = <HomeBanner>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          homeBannersProvider.overrideWith(
            (ref) async => [
              const HomeBanner(id: 'b1', title: 'Soldes de fin d\'année', subtitle: '−30 %', linkKind: 'promo'),
            ],
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                HomeBannerCarousel(onOpen: opened.add),
                const GuaranteesStrip(),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Retour sous 7 jours'), findsOneWidget);
    expect(find.text('Livré en 24 à 48 h'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel(RegExp('Soldes')));
    expect(opened.single.linkKind, 'promo');
    expect(const HomeBanner(id: 'x', title: 'x', active: false).isLive(DateTime.now()), isFalse);
  });
}

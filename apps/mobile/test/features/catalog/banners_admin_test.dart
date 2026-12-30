import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/core/supabase/providers.dart';
import 'package:burkibuy/design_system/components/mm_toast.dart';
import 'package:burkibuy/features/catalog/data/banners_repository.dart';
import 'package:burkibuy/features/catalog/domain/shop_models.dart';
import 'package:burkibuy/features/catalog/presentation/admin/admin_home_banners_page.dart';
import 'package:burkibuy/features/catalog/presentation/admin/search_trends_card.dart';
import 'package:burkibuy/features/catalog/presentation/shop/shop_providers.dart';

class _Repo extends Mock implements BannersRepository {}

class _Trends extends Mock implements SearchTrendsRepository {}

void main() {
  setUpAll(() => registerFallbackValue(const HomeBanner(id: '', title: '')));
  tearDown(MmToast.hide);

  Future<_Repo> pump(
    WidgetTester tester,
    List<HomeBanner> banners, {
    Set<String> perms = const {'catalog.manage'},
    _Trends? trends,
  }) async {
    final repo = _Repo();
    final t = trends ?? _Trends();
    if (trends == null) {
      when(t.load).thenAnswer((_) async => (terms: const <SearchTrend>[], hidden: const <HiddenTerm>[]));
    }
    when(repo.list).thenAnswer((_) async => banners);
    when(() => repo.save(any(), id: any(named: 'id'))).thenAnswer((_) async {});
    when(() => repo.setActive(any(), any())).thenAnswer((_) async {});
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bannersRepositoryProvider.overrideWithValue(repo),
          searchTrendsRepositoryProvider.overrideWithValue(t),
          myPermissionsProvider.overrideWith((ref) async => perms),
          shopCatalogProvider.overrideWith(() => throw UnimplementedError()),
        ],
        child: const MaterialApp(home: AdminHomeBannersPage()),
      ),
    );
    await tester.pumpAndSettle();
    return repo;
  }

  testWidgets('sans bannière : état vide, création avec titre obligatoire', (tester) async {
    final repo = await pump(tester, const []);
    expect(find.text('Aucune bannière'), findsOneWidget);
    await tester.tap(find.text('Créer une bannière'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const ValueKey('banner-own-image')), 400);
    await tester.tap(find.byKey(const ValueKey('banner-own-image')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('banner-save')));
    await tester.pumpAndSettle();
    expect(find.text('Le titre est obligatoire.'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('banner-title')), 'Soldes de fin d\'année');
    await tester.tap(find.byKey(const ValueKey('banner-save')));
    await tester.pumpAndSettle();
    final saved = verify(() => repo.save(captureAny(), id: null)).captured.single as HomeBanner;
    expect(saved.title, 'Soldes de fin d\'année');
    expect(saved.linkKind, 'promo');
  });

  testWidgets('modèle Livraison (lot 4) : couleur et texte gardés pour les anciennes versions', (tester) async {
    final repo = await pump(tester, const []);
    await tester.tap(find.text('Créer une bannière'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const ValueKey('template-delivery')), 200);
    await tester.tap(find.byKey(const ValueKey('template-delivery')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('banner-save')));
    await tester.pumpAndSettle();
    final saved = verify(() => repo.save(captureAny(), id: null)).captured.single as HomeBanner;
    expect(saved.design!['template'], 'delivery');
    expect(saved.title, isNotEmpty);
    expect(saved.background, matches(r'^#[0-9A-F]{6}$'));
    expect(saved.linkKind, 'newest');
  });

  testWidgets('liste : état en ligne, masquer une bannière', (tester) async {
    final repo = await pump(tester, const [HomeBanner(id: 'b1', title: 'Nouveautés', linkKind: 'newest')]);
    expect(find.text('En ligne'), findsOneWidget);
    expect(find.text('Ouvre les nouveautés'), findsOneWidget);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    verify(() => repo.setActive('b1', false)).called(1);
  });

  testWidgets('sans la permission Catalogue : accès réservé', (tester) async {
    await pump(tester, const [], perms: {'orders.read'});
    expect(find.text('Accès réservé'), findsOneWidget);
  });

  testWidgets('recherches tendance : masquer un mot, l\'afficher à nouveau (lot S1)', (tester) async {
    final t = _Trends();
    when(t.load).thenAnswer(
      (_) async => (
        terms: [(term: 't-shirt', hits: 5, shown: true), (term: 'casquette', hits: 1, shown: false)],
        hidden: [(term: 'insulte', hiddenAt: DateTime(2026, 12, 19, 20, 30), hiddenBy: 'Ouédraogo Ali')],
      ),
    );
    when(() => t.setHidden(any(), hidden: any(named: 'hidden'))).thenAnswer((_) async {});
    await pump(tester, const [], trends: t);
    await tester.scrollUntilVisible(find.byKey(const ValueKey('trend-show-insulte')), 200);
    expect(find.text('5 appareils · proposé sur l\'accueil'), findsOneWidget);
    expect(find.text('Masqué le 19/12/2026 à 20:30 par Ouédraogo Ali'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('trend-hide-t-shirt')));
    await tester.pumpAndSettle();
    verify(() => t.setHidden('t-shirt', hidden: true)).called(1);
    await tester.tap(find.byKey(const ValueKey('trend-show-insulte')));
    await tester.pumpAndSettle();
    verify(() => t.setHidden('insulte', hidden: false)).called(1);
  });
}

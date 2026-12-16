import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:monmood/core/supabase/providers.dart';
import 'package:monmood/design_system/components/mm_toast.dart';
import 'package:monmood/features/catalog/data/banners_repository.dart';
import 'package:monmood/features/catalog/domain/shop_models.dart';
import 'package:monmood/features/catalog/presentation/admin/admin_home_banners_page.dart';
import 'package:monmood/features/catalog/presentation/shop/shop_providers.dart';

class _Repo extends Mock implements BannersRepository {}

void main() {
  setUpAll(() => registerFallbackValue(const HomeBanner(id: '', title: '')));
  tearDown(MmToast.hide);

  Future<_Repo> pump(
    WidgetTester tester,
    List<HomeBanner> banners, {
    Set<String> perms = const {'catalog.manage'},
  }) async {
    final repo = _Repo();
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
}

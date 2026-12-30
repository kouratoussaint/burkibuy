import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/core/supabase/providers.dart';
import 'package:burkibuy/design_system/components/mm_toast.dart';
import 'package:burkibuy/features/admin/data/test_data_repository.dart';
import 'package:burkibuy/features/admin/presentation/admin_test_data_page.dart';

class _Repo extends Mock implements TestDataRepository {}

void main() {
  late _Repo repo;
  setUpAll(() => registerFallbackValue((orders: false, reviews: false, products: false, categories: false)));
  setUp(() {
    repo = _Repo();
    when(repo.summary).thenAnswer((_) async => (products: 20, photos: 154, categories: 4, orders: 2, reviews: 1));
    when(() => repo.purge(any())).thenAnswer(
      (_) async => (
        orders: 2,
        reviews: 0,
        products: 20,
        keptProducts: 1,
        categories: 4,
        keptCategories: 0,
        photosLeft: 0,
      ),
    );
  });
  tearDown(MmToast.hide);

  Future<void> pump(WidgetTester tester, Set<String> perms) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          testDataRepositoryProvider.overrideWithValue(repo),
          myPermissionsProvider.overrideWith((ref) async => perms),
        ],
        child: const MaterialApp(home: AdminTestDataPage()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('réservé à settings.manage', (tester) async {
    await pump(tester, {'catalog.manage'});
    expect(find.textContaining('permission'), findsOneWidget);
    verifyNever(repo.summary);
  });

  testWidgets('articles cochés : commandes cochées d’office ; confirmation puis effacement', (tester) async {
    await pump(tester, {'settings.manage'});
    expect(find.text('20 articles, 154 photos, couleurs, tailles et stock'), findsOneWidget);
    await tester.tap(find.text('Articles et photos'));
    await tester.pump();
    expect(find.textContaining('cochées d’office'), findsOneWidget);
    await tester.tap(find.text('Effacer la sélection'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Effacer'));
    await tester.pumpAndSettle();
    verify(() => repo.purge((orders: true, reviews: false, products: true, categories: false))).called(1);
    expect(find.textContaining('Effacé : 20 articles, 2 commandes'), findsOneWidget);
    expect(find.textContaining('1 article gardé et retiré de la vente'), findsOneWidget);
  });
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/core/supabase/providers.dart';
import 'package:burkibuy/design_system/components/mm_toast.dart';
import 'package:burkibuy/features/catalog/data/catalog_repository.dart';
import 'package:burkibuy/features/catalog/domain/catalog_helpers.dart';
import 'package:burkibuy/features/catalog/presentation/admin/catalog_admin_providers.dart';
import 'package:burkibuy/features/promotions/admin_promotions_page.dart';
import 'package:burkibuy/features/promotions/promotions_repository.dart';

class _Repo extends Mock implements PromotionsRepository {}

void main() {
  late _Repo repo;
  setUpAll(() => registerFallbackValue(const PromoCode(id: null, code: '', kind: 'percent', value: 1)));
  setUp(() {
    repo = _Repo();
    when(repo.promotions).thenAnswer(
      (_) async => [
        Promotion.fromJson({
          'id': 'pr1',
          'name': 'Soldes',
          'kind': 'percent',
          'value': 20,
          'state': 'active',
          'category': null,
          'products': ['T-shirt'],
          'starts_at': null,
          'ends_at': null,
        }),
      ],
    );
    when(repo.codes).thenAnswer((_) async => const <PromoCode>[]);
    when(() => repo.endPromotion(any())).thenAnswer((_) async {});
    when(() => repo.saveCode(any())).thenAnswer((_) async {});
    when(
      () => repo.createPromotion(
        name: any(named: 'name'),
        kind: any(named: 'kind'),
        value: any(named: 'value'),
        productIds: any(named: 'productIds'),
        categoryId: any(named: 'categoryId'),
        startsAt: any(named: 'startsAt'),
        endsAt: any(named: 'endsAt'),
      ),
    ).thenAnswer((_) async => (products: 1, skipped: 0));
  });
  tearDown(MmToast.hide);

  test('libellé de la réduction', () {
    expect(discountText('percent', 20), '−20 %');
    expect(discountText('amount', 1500), '−1\u202F500 FCFA');
  });

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          promotionsRepositoryProvider.overrideWithValue(repo),
          myPermissionsProvider.overrideWith((ref) async => const {'catalog.manage'}),
          adminProductsProvider.overrideWith(
            (ref, _) async => const [
              ProductSummary(id: 'p1', slug: 't', name: 'T-shirt', status: PublicationStatus.published),
            ],
          ),
          adminCategoriesProvider.overrideWith((ref) async => const <CatalogCategory>[]),
        ],
        child: const MaterialApp(home: AdminPromotionsPage()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('liste, fin d’une promotion, nouvelle promotion, nouveau code', (tester) async {
    await pump(tester);
    expect(find.text('Soldes · −20 %'), findsOneWidget);
    await tester.tap(find.text('Terminer'));
    await tester.pumpAndSettle();
    verify(() => repo.endPromotion('pr1')).called(1);

    await tester.tap(find.byKey(const ValueKey('new-promotion')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('promotion-name')), 'Fin d’année');
    await tester.tap(find.text('T-shirt'));
    await tester.tap(find.byKey(const ValueKey('save-promotion')));
    await tester.pumpAndSettle();
    verify(
      () => repo.createPromotion(
        name: 'Fin d’année',
        kind: 'percent',
        value: 10,
        productIds: ['p1'],
        categoryId: null,
        startsAt: null,
        endsAt: null,
      ),
    ).called(1);

    await tester.tap(find.byKey(const ValueKey('new-code')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('code-field')), 'tabaski25');
    await tester.tap(find.byKey(const ValueKey('save-code')));
    await tester.pumpAndSettle();
    final saved = verify(() => repo.saveCode(captureAny())).captured.single as PromoCode;
    expect(saved.code, 'TABASKI25');
    expect(saved.oncePerCustomer, isTrue);
  });
}

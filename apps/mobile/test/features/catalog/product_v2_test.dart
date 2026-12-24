import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/design_system/components/mm_toast.dart';
import 'package:burkibuy/features/catalog/data/shop_repository.dart';
import 'package:burkibuy/features/catalog/domain/shop_models.dart';
import 'package:burkibuy/features/catalog/presentation/shop/product_v2_widgets.dart';
import 'package:burkibuy/features/catalog/presentation/shop/shop_providers.dart';

import 'shop_test_data.dart';

class _MockShop extends Mock implements ShopRepository {}

void main() {
  final catalog = ShopCatalog.fromJson(shopCatalogJson);
  final ts = catalog.productById('p-ts')!;
  const general = SizeGuide(
    id: 'g0',
    scope: 'default',
    title: 'Guide des tailles',
    columns: ['Taille', 'Poitrine'],
    rows: [
      ['M', '94 – 100'],
    ],
  );
  const mugs = SizeGuide(
    id: 'g1',
    scope: 'category',
    categoryId: 'c-vet',
    title: 'Vêtements',
    columns: ['Taille'],
    rows: [],
  );

  test('guide : article, puis catégorie (parente comprise), puis général', () {
    expect(
      sizeGuideFor([general, mugs], ts, catalog)?.id,
      'g1',
      reason: 'T-shirts est une sous-catégorie de Vêtements',
    );
    expect(sizeGuideFor([general], ts, catalog)?.id, 'g0');
    expect(sizeGuideFor(const [], ts, catalog), isNull);
  });

  test('articles semblables et arrivée estimée', () {
    expect(similarProducts(ts, catalog.products).map((p) => p.id), ['p-mug']);
    final now = DateTime(2026, 12, 16, 10);
    expect(estimatedArrival('bobo-dioulasso', {'Bobo-Dioulasso': 24}, 48, now: now), DateTime(2026, 12, 17, 10));
    expect(estimatedArrival('Koudougou', {'Bobo-Dioulasso': 24}, 48, now: now), DateTime(2026, 12, 18, 10));
  });

  testWidgets('guide des tailles en tableau', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: SizeGuideTable(guide: general)),
      ),
    );
    expect(find.text('Poitrine'), findsOneWidget);
    expect(find.text('94 – 100'), findsOneWidget);
  });

  testWidgets('stock faible et « Me prévenir du retour »', (tester) async {
    final repo = _MockShop();
    var alerts = <String>{};
    when(() => repo.lowStock('p-ts')).thenAnswer((_) async => {'v1': 2});
    when(repo.myAlerts).thenAnswer((_) async => alerts);
    when(() => repo.addAlert('p-ts', 'stock', variantId: 'v2')).thenAnswer((_) async {
      alerts = {ShopRepository.alertKey('p-ts', 'stock', 'v2')};
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [shopRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                const LowStockNote(productId: 'p-ts', variantId: 'v1'),
                BackInStockButton(product: ts, variantId: 'v2'),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Plus que 2 en stock'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('back-in-stock')));
    await tester.pumpAndSettle();
    verify(() => repo.addAlert('p-ts', 'stock', variantId: 'v2')).called(1);
    expect(find.text('Vous serez prévenu · Annuler'), findsOneWidget);
    MmToast.hide();
  });
}

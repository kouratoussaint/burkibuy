import 'dart:typed_data';

import 'package:burkibuy/core/supabase/providers.dart';
import 'package:burkibuy/features/admin/data/console_repository.dart';
import 'package:burkibuy/features/catalog/data/catalog_repository.dart';
import 'package:burkibuy/features/catalog/data/shop_repository.dart';
import 'package:burkibuy/features/catalog/domain/catalog_helpers.dart';
import 'package:burkibuy/features/catalog/domain/shop_models.dart';
import 'package:burkibuy/features/catalog/presentation/admin/admin_brands_page.dart';
import 'package:burkibuy/features/catalog/presentation/admin/brand_field.dart';
import 'package:burkibuy/features/catalog/presentation/admin/catalog_admin_providers.dart';
import 'package:burkibuy/features/catalog/presentation/shop/shop_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';

class _MockRepo extends Mock implements CatalogRepository {}

class _MockShop extends Mock implements ShopRepository {}

void main() {
  late _MockRepo repo;
  setUp(() => repo = _MockRepo());

  final shop = _MockShop();
  when(() => shop.publicUrl(any())).thenReturn('');

  Future<void> pump(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(360, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          catalogRepositoryProvider.overrideWithValue(repo),
          shopRepositoryProvider.overrideWithValue(shop),
          brandLogoPickerProvider.overrideWithValue(() async => Uint8List.fromList([1, 2, 3])),
          myPermissionsProvider.overrideWith((ref) async => const {'catalog.manage'}),
          consoleHeaderProvider.overrideWith((ref) => throw const CatalogFailure('')),
        ],
        child: MaterialApp(home: child),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('fiche article : marque choisie ou proposée', (tester) async {
    when(() => repo.listBrands()).thenAnswer((_) async => const [Brand(id: 'b1', name: 'Faso Danfani')]);
    Brand? brand;
    await pump(
      tester,
      Scaffold(
        body: StatefulBuilder(
          builder: (_, set) => BrandField(brand: brand, canPropose: true, onChanged: (b) => set(() => brand = b)),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('brand-field')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'faso danfani');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('brand-propose')), findsNothing, reason: 'elle est déjà dans la liste');
    await tester.tap(find.text('Faso Danfani'));
    await tester.pumpAndSettle();
    expect(brand?.id, 'b1');
    await tester.tap(find.byTooltip('Retirer la marque'));
    await tester.pumpAndSettle();
    expect(brand, isNull);
    await tester.tap(find.byKey(const ValueKey('brand-field')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), ' Zindo ');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('brand-propose')));
    await tester.pumpAndSettle();
    expect((brand?.name, brand?.id, brand?.pending), ('Zindo', null, true));
    expect(find.textContaining('BurkiBuy vérifie cette marque'), findsOneWidget);
    verifyNever(() => repo.proposeBrand(any()));
  });

  testWidgets('équipe : accepter, refuser avec un motif, cacher', (tester) async {
    when(() => repo.adminBrands()).thenAnswer(
      (_) async => const [
        Brand(id: 'n1', name: 'Zindo', pending: true, visible: false, products: 2, shopName: 'Awa Mode'),
        Brand(id: 'b1', name: 'Faso Danfani', products: 4),
      ],
    );
    when(() => repo.decideBrand(any(), any(), reason: any(named: 'reason'))).thenAnswer((_) async {});
    when(
      () => repo.saveBrand(
        id: any(named: 'id'),
        name: any(named: 'name'),
        visible: any(named: 'visible'),
      ),
    ).thenAnswer((_) async {});
    await pump(tester, const AdminBrandsPage());
    expect(find.text('Awa Mode, 2 articles'), findsOneWidget);
    await tester.tap(find.text('Accepter'));
    await tester.pumpAndSettle();
    verify(() => repo.decideBrand('n1', 'accept')).called(1);
    await tester.tap(find.text('Refuser'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('sheet-text')), 'Ce n’est pas une marque.');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Refuser').last);
    await tester.pumpAndSettle();
    verify(() => repo.decideBrand('n1', 'refuse', reason: 'Ce n’est pas une marque.')).called(1);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    verify(() => repo.saveBrand(id: 'b1', name: 'Faso Danfani', visible: false)).called(1);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('équipe : logo ajouté, puis retiré', (tester) async {
    registerFallbackValue(Uint8List(0));
    when(() => repo.adminBrands()).thenAnswer((_) async => const [Brand(id: 'b1', name: 'Faso Danfani', products: 4)]);
    when(() => repo.uploadBrandLogo(any())).thenAnswer((_) async => 'marques/x.png');
    when(
      () => repo.saveBrand(
        id: any(named: 'id'),
        name: any(named: 'name'),
        visible: any(named: 'visible'),
        logo: any(named: 'logo'),
      ),
    ).thenAnswer((_) async {});
    await pump(tester, const AdminBrandsPage());
    await tester.tap(find.text('Faso Danfani'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('brand-logo')));
    await tester.pumpAndSettle();
    expect(find.text('Changer'), findsOneWidget);
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();
    verify(() => repo.saveBrand(id: 'b1', name: 'Faso Danfani', visible: true, logo: (path: 'marques/x.png')))
        .called(1);
    await tester.tap(find.text('Faso Danfani'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('brand-logo')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('brand-logo-remove')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();
    // Toujours sans logo : rien à changer de ce côté.
    verify(() => repo.saveBrand(id: 'b1', name: 'Faso Danfani', visible: true)).called(1);
    await tester.pump(const Duration(seconds: 6));
  });

  test('catalogue du client : catégorie principale, types et marque', () {
    final catalog = ShopCatalog.fromJson({
      'categories': [
        {'id': 'a', 'parent_id': null, 'slug': 'mode', 'name': 'Mode'},
        {'id': 'b', 'parent_id': null, 'slug': 'maison', 'name': 'Maison'},
        {'id': 'a1', 'parent_id': 'a', 'slug': 'sacs', 'name': 'Sacs'},
        {'id': 'a2', 'parent_id': 'a', 'slug': 'robes', 'name': 'Robes'},
      ],
      'products': [
        {
          'id': 'p1',
          'slug': 'sac',
          'name': 'Sac à main',
          'category_id': 'a1',
          'brands': {'name': 'Zindo', 'status': 'published'},
        },
        {
          'id': 'p2',
          'slug': 'sac-2',
          'name': 'Pochette',
          'category_id': 'a1',
          'brands': {'name': 'Attente', 'status': 'draft'},
        },
      ],
      'fetched_at': '2026-12-25T10:00:00Z',
    });
    expect([for (final c in catalog.usedCategories) c.id], ['a', 'a1']);
    expect([for (final c in catalog.usedRoots) c.id], ['a']);
    expect([for (final c in catalog.usedTypes('a')) c.id], ['a1']);
    expect(catalog.rootOf('a1')?.id, 'a');
    expect([for (final p in catalog.products) p.brand], ['Zindo', null]);
    expect(const ShopFilter(query: 'zindo').apply(catalog).single.id, 'p1');
    expect(const ShopFilter(categoryId: 'a').apply(catalog), hasLength(2));
    expect(ShopCatalog.fromJson(catalog.toJson()).products.first.brand, 'Zindo');
  });

  test('marque envoyée avec l’article', () {
    const p = ProductDetail(
      id: '1',
      slug: 's',
      name: 'n',
      status: PublicationStatus.draft,
      brand: Brand(id: 'b1', name: 'Zindo'),
    );
    expect(p.toRow()['brand_id'], 'b1');
  });
}

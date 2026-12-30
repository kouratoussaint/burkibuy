import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/core/supabase/providers.dart';
import 'package:burkibuy/design_system/components/mm_toast.dart';
import 'package:burkibuy/design_system/theme.dart';
import 'package:burkibuy/features/catalog/data/catalog_repository.dart';
import 'package:burkibuy/features/catalog/domain/catalog_helpers.dart';
import 'package:burkibuy/features/catalog/presentation/admin/admin_catalog_page.dart';
import 'package:burkibuy/features/catalog/presentation/admin/admin_product_editor_page.dart';
import 'package:burkibuy/features/catalog/presentation/admin/catalog_admin_providers.dart';
import 'package:burkibuy/features/purchases/data/purchases_repository.dart';

class _MockRepo extends Mock implements CatalogRepository {}

/// Galerie du téléphone : deux photos choisies d'un coup.
class _Gallery extends ImagePickerPlatform {
  @override
  Future<List<XFile>> getMultiImageWithOptions({
    MultiImagePickerOptions options = const MultiImagePickerOptions(),
  }) async {
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
    );
    return [XFile.fromData(png, name: 'face.png'), XFile.fromData(png, name: 'dos.png')];
  }
}

class _MockStock extends Mock implements StockRepository {}

class _MockPurchases extends Mock implements PurchasesRepository {}

const _tshirt = ProductSummary(
  id: 'p1',
  slug: 't-shirt-unisexe',
  name: 'T-shirt unisexe',
  status: PublicationStatus.published,
  categoryName: 'T-shirts',
  colorCount: 2,
  sizeCount: 3,
);
const _mug = ProductSummary(id: 'p2', slug: 'mug-blanc', name: 'Mug blanc', status: PublicationStatus.draft);

void main() {
  setUpAll(() {
    registerFallbackValue(const ProductDetail(id: '', slug: '', name: '', status: PublicationStatus.draft));
    registerFallbackValue(Uint8List(0));
    registerFallbackValue(MediaKind.photo);
  });

  group('Utilitaires (identiques à l\'admin Web)', () {
    test('adresse web sans accents', () {
      expect(slugify('T-shirt Coton Bio'), 't-shirt-coton-bio');
      expect(slugify("  Sac d'été — Édition Faso ! "), 'sac-dete-edition-faso');
    });
    test(
      'SKU proposé',
      () => expect(suggestSku('t-shirt-coton-bio', 'M', 'Blanc cassé'), 'T-SHIRT-COTON-BIO-M-BLANC-CASSE'),
    );
    test('code couleur', () {
      expect(normalizeHex('ff7a00'), '#FF7A00');
      expect(normalizeHex('rouge'), isNull);
    });
    test('catégories : chaque type sous la sienne', () {
      const list = [('b', null), ('a1', 'a'), ('a', null), ('x', 'disparue')];
      expect(
        [for (final r in treeOrder(list, id: (c) => c.$1, parent: (c) => c.$2)) '${r.item.$1}${r.depth}'],
        ['b0', 'a0', 'a11', 'x0'],
      );
    });
    test('types de vues alignés sur la base', () {
      expect(MediaKind.faceFront.db, 'face_front');
      expect(MediaKind.parse('model_3d'), MediaKind.model3d);
    });
  });

  group('Catalogue admin Android', () {
    late _MockRepo repo;
    late _MockStock stock;
    var perms = <String>{'catalog.manage', 'stock.read', 'stock.manage'};
    late _MockPurchases purchases;

    setUp(() {
      perms = {'catalog.manage', 'stock.read', 'stock.manage'};
      purchases = _MockPurchases();
      when(
        () => purchases.suppliers(
          search: any(named: 'search'),
          includeInactive: any(named: 'includeInactive'),
        ),
      ).thenAnswer(
        (_) async => (
          canManage: true,
          canFinance: false,
          items: const [Supplier(id: 's1', name: 'Atelier Wend Panga', active: true, receipts: 0)],
        ),
      );
      when(
        () => purchases.receive(
          productId: any(named: 'productId'),
          quantity: any(named: 'quantity'),
          supplierId: any(named: 'supplierId'),
          unitCost: any(named: 'unitCost'),
          invoiceRef: any(named: 'invoiceRef'),
          invoicePath: any(named: 'invoicePath'),
        ),
      ).thenAnswer((_) async {});
      repo = _MockRepo();
      stock = _MockStock();
      when(
        () => stock.overview(
          search: any(named: 'search'),
          alertOnly: any(named: 'alertOnly'),
        ),
      ).thenAnswer(
        (_) async => const [
          StockRow(
            productId: 'p1',
            productName: 'T-shirt unisexe',
            colors: 2,
            sizes: 3,
            onHand: 8,
            reserved: 12,
            available: -4,
            threshold: 5,
            alert: StockAlert.shortage,
          ),
          StockRow(
            productId: 'p2',
            productName: 'Mug blanc',
            onHand: 20,
            reserved: 0,
            available: 20,
            threshold: 5,
            alert: StockAlert.ok,
          ),
        ],
      );
      when(() => stock.history(any())).thenAnswer((_) async => const []);
      when(() => repo.publicUrl(any())).thenReturn('https://cdn.test/x.webp');
      when(
        () => repo.listProducts(
          search: any(named: 'search'),
          status: any(named: 'status'),
          sort: any(named: 'sort'),
          platform: any(named: 'platform'),
        ),
      ).thenAnswer((_) async => [_tshirt, _mug]);
      when(() => repo.listCategories()).thenAnswer((_) async => const []);
    });
    tearDown(MmToast.hide);

    Future<GoRouter> pump(WidgetTester tester, String location) async {
      await tester.binding.setSurfaceSize(const Size(360, 1700));
      final router = GoRouter(
        initialLocation: location,
        routes: [
          GoRoute(path: AdminCatalogPage.route, builder: (_, _) => const AdminCatalogPage()),
          GoRoute(
            path: AdminProductEditorPage.route,
            builder: (_, s) {
              final id = s.pathParameters['id'];
              return AdminProductEditorPage(productId: id == 'nouveau' ? null : id);
            },
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            catalogRepositoryProvider.overrideWithValue(repo),
            stockRepositoryProvider.overrideWithValue(stock),
            purchasesRepositoryProvider.overrideWithValue(purchases),
            myPermissionsProvider.overrideWith((ref) async => perms),
          ],
          child: MaterialApp.router(theme: MmTheme.light(), routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      return router;
    }

    testWidgets('liste les produits avec catégorie, couleurs, tailles et statut', (tester) async {
      await pump(tester, AdminCatalogPage.route);
      expect(find.text('T-shirt unisexe'), findsOneWidget);
      expect(find.text('BurkiBuy, T-shirts'), findsOneWidget);
      expect(find.text('BurkiBuy, Sans catégorie'), findsOneWidget);
      expect(find.text('Publié'), findsOneWidget);
      expect(find.text('Brouillon'), findsWidgets);
    });

    testWidgets('actions groupées (C6) : appui long, sélection, publication', (tester) async {
      when(() => repo.bulkProducts(any(), any(), categoryId: any(named: 'categoryId')))
          .thenAnswer((_) async => (done: 2, archived: 0, skipped: const <String>[]));
      await pump(tester, AdminCatalogPage.route);
      await tester.longPress(find.text('T-shirt unisexe'));
      await tester.pump();
      await tester.tap(find.text('Mug blanc'));
      await tester.pumpAndSettle();
      expect(find.text('2 articles'), findsOneWidget);
      expect(find.byType(FloatingActionButton), findsNothing);
      await tester.tap(find.byKey(const ValueKey('selection-publish')));
      await tester.pumpAndSettle();
      verify(() => repo.bulkProducts(['p1', 'p2'], 'publish', categoryId: null)).called(1);
      expect(find.byKey(const ValueKey('bulk-bar')), findsNothing);
    });

    testWidgets('lot 2 : supprimer en groupe annonce ce qui sera archivé, puis confirme', (tester) async {
      when(() => repo.deletePreview(any())).thenAnswer((_) async => (deleted: 1, archived: 1, kept: 0));
      when(() => repo.bulkProducts(any(), 'delete', categoryId: any(named: 'categoryId')))
          .thenAnswer((_) async => (done: 1, archived: 1, skipped: const <String>[]));
      await pump(tester, AdminCatalogPage.route);
      await tester.longPress(find.text('T-shirt unisexe'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('selection-all')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('selection-delete')));
      await tester.pumpAndSettle();
      expect(find.text('Supprimer 2 articles ?'), findsOneWidget);
      expect(find.textContaining('1 article déjà vendu ou acheté sera archivé'), findsOneWidget);
      verifyNever(() => repo.bulkProducts(any(), any(), categoryId: any(named: 'categoryId')));
      await tester.tap(find.byKey(const ValueKey('confirm-delete')));
      await tester.pumpAndSettle();
      verify(() => repo.bulkProducts(['p1', 'p2'], 'delete', categoryId: null)).called(1);
      expect(find.text('1 article supprimé, 1 article archivé.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
    });

    testWidgets('filtre par statut', (tester) async {
      await pump(tester, AdminCatalogPage.route);
      await tester.tap(find.text('Brouillons'));
      await tester.pumpAndSettle();
      verify(() => repo.listProducts(search: '', status: PublicationStatus.draft)).called(1);
    });

    testWidgets('« + » ouvre la création ; choix du type, prix par combinaison, caractéristiques et stock (B72)', (
      tester,
    ) async {
      when(() => repo.listCategories()).thenAnswer(
        (_) async => const [
          CatalogCategory(id: 'c-tel', slug: 'telephone', name: 'Téléphone', status: PublicationStatus.published),
          CatalogCategory(
            id: 'c-phone',
            slug: 'smartphones',
            name: 'Smartphones',
            status: PublicationStatus.published,
            parentId: 'c-tel',
          ),
        ],
      );
      when(() => repo.categoryTemplate('c-phone')).thenAnswer(
        (_) async => const TypeTemplate(
          choices: [
            ProductChoice(name: 'Stockage', price: true, values: [ChoiceValue('256 Go'), ChoiceValue('512 Go')]),
            ProductChoice(name: 'RAM', price: true, values: [ChoiceValue('8 Go'), ChoiceValue('12 Go')]),
            ProductChoice(
              name: 'Couleur',
              color: true,
              values: [ChoiceValue('Noir', hex: '#111827')],
            ),
          ],
          features: [
            TemplateFeature(name: 'État', list: true, required: true, values: ['Neuf', 'Reconditionné', 'Occasion']),
            TemplateFeature(name: 'Garantie'),
          ],
        ),
      );
      when(
        () => repo.createProductFull(
          any(),
          choices: any(named: 'choices'),
          prices: any(named: 'prices'),
          features: any(named: 'features'),
          stock: any(named: 'stock'),
          threshold: any(named: 'threshold'),
        ),
      ).thenAnswer((_) async => 'p9');
      when(() => repo.getProduct('p9')).thenAnswer(
        (_) async => const ProductDetail(
          id: 'p9',
          slug: 'samsung-galaxy-s22-ultra',
          name: 'Samsung Galaxy S22 Ultra',
          status: PublicationStatus.draft,
        ),
      );
      when(() => repo.productOptions('p9')).thenAnswer((_) async => const ProductOptions(onHand: 20, threshold: 4));
      when(() => repo.listVariants('p9')).thenAnswer((_) async => const []);
      when(() => repo.listMedia('p9')).thenAnswer((_) async => const []);
      await pump(tester, AdminCatalogPage.route);
      await tester.binding.setSurfaceSize(const Size(360, 4200));
      await tester.tap(find.byTooltip('Ajouter un produit'));
      await tester.pumpAndSettle();
      expect(find.text('Nouveau produit'), findsOneWidget);
      expect(find.text('Aucun choix proposé pour ce type : l’article se vend tel quel.'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextFormField, 'Ex. Robe longue brodée'), 'Samsung Galaxy S22 Ultra');
      await tester.enterText(
        find.descendant(of: find.byKey(const ValueKey('start-stock')), matching: find.byType(TextField)),
        '20',
      );
      await tester.enterText(
        find.descendant(of: find.byKey(const ValueKey('start-threshold')), matching: find.byType(TextField)),
        '4',
      );
      await tester.tap(find.text('Sans catégorie'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Smartphones').last);
      await tester.pumpAndSettle();
      expect(find.text('Stockage'), findsOneWidget, reason: 'choix proposés pour les smartphones');
      expect(find.text('Taille'), findsNothing, reason: 'plus de taille imposée');
      await tester.tap(find.byKey(const ValueKey('value-stockage-512 Go')));
      await tester.tap(find.byKey(const ValueKey('value-ram-8 Go')));
      await tester.tap(find.byKey(const ValueKey('value-ram-12 Go')));
      await tester.tap(find.byKey(const ValueKey('value-couleur-Noir')));
      await tester.pumpAndSettle();
      expect(find.text('512 Go + 12 Go'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('combo-price-512 go|12 go')), '340000');
      await tester.enterText(find.byKey(const ValueKey('combo-price-512 go|8 go')), '300 000');
      await tester.tap(find.text('Créer le produit'));
      await tester.pumpAndSettle();
      expect(find.text('Indiquez « État » : obligatoire pour ce type de produit.'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('feature-État-Neuf')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Créer le produit'));
      await tester.pumpAndSettle();
      final captured = verify(
        () => repo.createProductFull(
          captureAny(),
          choices: captureAny(named: 'choices'),
          prices: captureAny(named: 'prices'),
          features: captureAny(named: 'features'),
          stock: 20,
          threshold: 4,
        ),
      ).captured;
      expect(captured.whereType<ProductDetail>().single.categoryId, 'c-phone');
      expect(
        [
          for (final c in captured.whereType<List<ProductChoice>>().single)
            (c.name, c.price, c.values.map((v) => v.value).join(', ')),
        ],
        [('Stockage', true, '512 Go'), ('RAM', true, '8 Go, 12 Go'), ('Couleur', false, 'Noir')],
      );
      expect(
        [for (final p in captured.whereType<List<ComboPrice>>().single) (p.values.join(' + '), p.price, p.available)],
        [('512 Go + 8 Go', 300000, true), ('512 Go + 12 Go', 340000, true)],
      );
      expect(
        [for (final f in captured.whereType<List<ProductFeature>>().single) (f.name, f.value)],
        [('État', 'Neuf')],
      );
      expect(find.text('Publier'), findsOneWidget);
      expect(find.text('Seuil d’alerte : 4'), findsOneWidget);
    });

    testWidgets('article existant : plusieurs photos à la fois, dans l’ordre (B98)', (tester) async {
      ImagePickerPlatform.instance = _Gallery();
      final sent = <int>[];
      when(
        () => repo.uploadMedia(
          productId: any(named: 'productId'),
          bytes: any(named: 'bytes'),
          extension: any(named: 'extension'),
          kind: any(named: 'kind'),
          altText: any(named: 'altText'),
          position: any(named: 'position'),
          variantId: any(named: 'variantId'),
        ),
      ).thenAnswer((i) async => sent.add(i.namedArguments[#position] as int));
      when(() => repo.getProduct('p1')).thenAnswer(
        (_) async => const ProductDetail(id: 'p1', slug: 'sac', name: 'Sac', status: PublicationStatus.published),
      );
      when(() => repo.productOptions('p1')).thenAnswer((_) async => const ProductOptions());
      when(() => repo.listVariants('p1')).thenAnswer((_) async => const []);
      when(() => repo.listMedia('p1')).thenAnswer(
        (_) async => const [
          ProductMedia(id: 'm1', productId: 'p1', kind: MediaKind.photo, path: 'products/p1/m1.webp', position: 4),
        ],
      );
      await pump(tester, AdminProductEditorPage.routeFor('p1'));
      await tester.binding.setSurfaceSize(const Size(360, 3000));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byType(TextButton), matching: find.text('Ajouter')).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Choisir dans la galerie'));
      await tester.pumpAndSettle();
      expect(find.text('Ajouter 2 photos'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('photos-add')));
      await tester.pumpAndSettle();
      expect(sent, [5, 6]);
      expect(find.text('2 photos ajoutées'), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
    });

    testWidgets('nouvel article : photos d’abord, puis nom et prix ; photos envoyées à la création', (tester) async {
      ImagePickerPlatform.instance = _Gallery();
      when(
        () => repo.createProductFull(
          any(),
          choices: any(named: 'choices'),
          prices: any(named: 'prices'),
          features: any(named: 'features'),
          stock: any(named: 'stock'),
          threshold: any(named: 'threshold'),
        ),
      ).thenAnswer((_) async => 'p9');
      final sent = <(String, int, String?)>[];
      when(
        () => repo.uploadMedia(
          productId: any(named: 'productId'),
          bytes: any(named: 'bytes'),
          extension: any(named: 'extension'),
          kind: any(named: 'kind'),
          altText: any(named: 'altText'),
          position: any(named: 'position'),
        ),
      ).thenAnswer((i) async {
        final a = i.namedArguments;
        sent.add((a[#productId] as String, a[#position] as int, a[#altText] as String?));
        if (a[#position] == 2) throw const CatalogFailure('Connexion coupée');
      });
      when(() => repo.getProduct('p9')).thenAnswer(
        (_) async => const ProductDetail(id: 'p9', slug: 'sac', name: 'Sac', status: PublicationStatus.draft),
      );
      when(() => repo.productOptions('p9')).thenAnswer((_) async => const ProductOptions());
      when(() => repo.listVariants('p9')).thenAnswer((_) async => const []);
      when(() => repo.listMedia('p9')).thenAnswer((_) async => const []);
      await pump(tester, AdminProductEditorPage.routeFor(null));
      await tester.binding.setSurfaceSize(const Size(360, 700));
      await tester.pumpAndSettle();
      double top(Finder f) => tester.getTopLeft(f).dy;
      expect(top(find.text('Photos (0)')), lessThan(top(find.text('Nom du produit'))));
      expect(top(find.text('Nom du produit')), lessThan(top(find.text('Prix de vente (FCFA)'))));
      expect(top(find.text('Prix de vente (FCFA)')), lessThan(top(find.text('Stock de départ'))));

      // Champ obligatoire hors de l'écran : l'écran y revient au lieu de créer un article sans nom.
      await tester.drag(find.byType(SingleChildScrollView).first, const Offset(0, -2500));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Créer le produit'));
      await tester.pumpAndSettle();
      expect(find.text('Indiquez le nom du produit.').hitTestable(), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextFormField, 'Ex. Robe longue brodée'), 'Sac');
      await tester.ensureVisible(find.byKey(const ValueKey('new-photos-gallery')));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(find.byKey(const ValueKey('new-photos-gallery')));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pumpAndSettle();
      expect(find.text('Photos (2)'), findsOneWidget);
      expect(find.text('Vignette'), findsOneWidget);
      await tester.tap(find.text('Créer le produit'));
      await tester.pumpAndSettle();
      expect(sent, [('p9', 1, 'Sac'), ('p9', 2, 'Sac')]);
      expect(find.text('Publier'), findsOneWidget, reason: 'une photo perdue n’empêche pas la création');
    });

    testWidgets('création sans la permission « Stock » : stock de départ masqué', (tester) async {
      perms = {'catalog.manage'};
      await pump(tester, AdminProductEditorPage.routeFor(null));
      await tester.binding.setSurfaceSize(const Size(360, 3200));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('start-stock')), findsNothing);
      expect(find.textContaining('L’article démarre à 0'), findsOneWidget);
    });

    testWidgets('catégorie obligatoire pour publier (lot C3)', (tester) async {
      when(() => repo.getProduct('p1')).thenAnswer(
        (_) async => const ProductDetail(
          id: 'p1',
          slug: 'bracelet',
          name: 'Bracelet',
          status: PublicationStatus.draft,
          priceFcfa: 3500,
        ),
      );
      when(() => repo.productOptions('p1')).thenAnswer((_) async => const ProductOptions());
      when(() => repo.listVariants('p1')).thenAnswer((_) async => const []);
      when(() => repo.listMedia('p1')).thenAnswer((_) async => const []);
      when(() => repo.updateProduct(any(), any())).thenAnswer((_) async {});
      await pump(tester, AdminProductEditorPage.routeFor('p1'));
      await tester.binding.setSurfaceSize(const Size(360, 3600));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Publier'));
      await tester.pumpAndSettle();
      expect(find.text('Obligatoire pour publier'), findsOneWidget);
      expect(find.text(noCategoryMessage), findsOneWidget);
      verifyNever(() => repo.updateProduct(any(), any()));
    });

    testWidgets('fiche article : stock global, choix repris, valeur ajoutée, prix par taille gardé (B72)', (
      tester,
    ) async {
      when(() => repo.getProduct('p1')).thenAnswer(
        (_) async => const ProductDetail(
          id: 'p1',
          slug: 't-shirt-unisexe',
          name: 'T-shirt unisexe',
          status: PublicationStatus.draft,
          priceFcfa: 5000,
        ),
      );
      when(() => repo.productOptions('p1')).thenAnswer(
        (_) async => const ProductOptions(
          colors: [ColorOption(name: 'Blanc', hex: '#FFFFFF', photos: 2)],
          choices: [
            ProductChoice(name: 'Taille', price: true, values: [ChoiceValue('M'), ChoiceValue('L')]),
            ProductChoice(
              name: 'Couleur',
              color: true,
              values: [ChoiceValue('Blanc', hex: '#FFFFFF')],
            ),
          ],
          prices: [
            ComboPrice(values: ['M']),
            ComboPrice(values: ['L'], price: 5500),
          ],
          onHand: 8,
          reserved: 2,
          threshold: 5,
        ),
      );
      when(() => repo.listVariants('p1')).thenAnswer((_) async => const []);
      when(() => repo.listMedia('p1')).thenAnswer((_) async => const []);
      when(() => repo.updateProduct(any(), any())).thenAnswer((_) async {});
      when(
        () => repo.setProductChoices(
          any(),
          choices: any(named: 'choices'),
          prices: any(named: 'prices'),
        ),
      ).thenAnswer((_) async => const ProductOptions());
      when(() => repo.setProductFeatures(any(), any())).thenAnswer((_) async {});
      await pump(tester, AdminProductEditorPage.routeFor('p1'));
      await tester.binding.setSurfaceSize(const Size(360, 3600));
      await tester.pumpAndSettle();
      expect(find.text('En stock'), findsOneWidget);
      expect(find.text('6'), findsOneWidget, reason: '8 en stock − 2 réservés');
      await tester.tap(find.byKey(const ValueKey('other-taille')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('other-value')), 'XL ; 2XL;xl ; ');
      await tester.pump();
      await tester.tap(find.text('Ajouter les 2'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('combo-on-m')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Enregistrer'));
      await tester.pumpAndSettle();
      final captured = verify(
        () => repo.setProductChoices(
          'p1',
          choices: captureAny(named: 'choices'),
          prices: captureAny(named: 'prices'),
        ),
      ).captured;
      expect(
        [for (final c in captured[0] as List<ProductChoice>) (c.name, c.values.map((v) => v.value).join(', '))],
        [('Taille', 'M, L, XL, 2XL'), ('Couleur', 'Blanc')],
      );
      expect(
        [for (final p in captured[1] as List<ComboPrice>) (p.values.single, p.price, p.available)],
        [('M', null, false), ('L', 5500, true), ('XL', null, true), ('2XL', null, true)],
      );
      verify(() => repo.setProductFeatures('p1', const [])).called(1);
    });

    testWidgets('photos : sélection de plusieurs photos à supprimer, glisser-déposer pour l\'ordre', (tester) async {
      ProductMedia m(String id, int pos) =>
          ProductMedia(id: id, productId: 'p1', kind: MediaKind.photo, path: 'products/p1/$id.webp', position: pos);
      when(() => repo.getProduct('p1')).thenAnswer(
        (_) async => const ProductDetail(
          id: 'p1',
          slug: 't-shirt-unisexe',
          name: 'T-shirt unisexe',
          status: PublicationStatus.published,
          priceFcfa: 5000,
        ),
      );
      when(() => repo.productOptions('p1')).thenAnswer((_) async => const ProductOptions());
      when(() => repo.listVariants('p1')).thenAnswer((_) async => const []);
      when(() => repo.listMedia('p1')).thenAnswer((_) async => [m('m1', 1), m('m2', 2), m('m3', 3)]);
      when(() => repo.deleteMediaMany('p1', any())).thenAnswer((_) async => 2);
      when(() => repo.reorderMedia('p1', any())).thenAnswer((_) async {});
      await pump(tester, AdminProductEditorPage.routeFor('p1'));
      await tester.binding.setSurfaceSize(const Size(360, 3600));
      await tester.pumpAndSettle();

      // Glisser-déposer : appui long sur la 3e photo, lâchée sur la 1re.
      final from = tester.getCenter(find.byKey(const ValueKey('media-m3')));
      final to = tester.getCenter(find.byKey(const ValueKey('media-m1')));
      final g = await tester.startGesture(from);
      await tester.pump(const Duration(milliseconds: 700));
      await g.moveTo(Offset.lerp(from, to, 0.5)!);
      await tester.pump();
      await g.moveTo(to);
      await tester.pump();
      await g.up();
      await tester.pumpAndSettle();
      verify(() => repo.reorderMedia('p1', ['m3', 'm1', 'm2'])).called(1);

      // Sélection : deux photos supprimées en une fois.
      await tester.tap(find.byKey(const ValueKey('media-select')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('media-m1')));
      await tester.tap(find.byKey(const ValueKey('media-m3')));
      await tester.pump();
      expect(find.text('2 sélectionnées'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('media-delete-selected')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('media-delete-confirm')));
      await tester.pumpAndSettle();
      final ids = verify(() => repo.deleteMediaMany('p1', captureAny())).captured.single as List<String>;
      expect(ids.toSet(), {'m1', 'm3'});
    });

    testWidgets('Stock : une ligne par article ; réception sur l\'article', (tester) async {
      await pump(tester, AdminCatalogPage.route);
      await tester.tap(find.text('Stocks'));
      await tester.pumpAndSettle();
      expect(find.text('T-shirt unisexe'), findsOneWidget, reason: 'une ligne par article');
      expect(find.text('2 couleurs · 3 tailles · seuil 5'), findsOneWidget);
      expect(find.text('12 réservés'), findsOneWidget);
      expect(find.text('28'), findsOneWidget, reason: 'pièces en stock : 8 + 20');
      await tester.tap(find.byKey(const ValueKey('stock-filter-low')));
      await tester.pumpAndSettle();
      expect(find.text('Mug blanc'), findsNothing);
      await tester.tap(find.text('2 couleurs · 3 tailles · seuil 5'));
      await tester.pumpAndSettle();
      expect(find.text('Disponible'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('stock-value')), '10');
      // P2-B : sans « Statistiques financières », pas de coût unitaire.
      expect(find.byKey(const ValueKey('receipt-unit-cost')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('stock-save')));
      await tester.pumpAndSettle();
      verify(() => purchases.receive(productId: 'p1', quantity: 10)).called(1);
    });

    testWidgets('P2-B : réception avec fournisseur et coût, aperçu du coût moyen pondéré', (tester) async {
      perms = {'stock.read', 'stock.manage', 'stats.finance'};
      when(() => purchases.costs('p1')).thenAnswer(
        (_) async => const ProductCosts(
          productId: 'p1',
          canEdit: false,
          onHand: 8,
          sizes: [],
          unknownSold: 0,
          receipts: [],
          cost: 2400,
        ),
      );
      await pump(tester, AdminCatalogPage.route);
      await tester.tap(find.text('Stocks'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('2 couleurs · 3 tailles · seuil 5'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('stock-value')), '20');
      await tester.tap(find.byKey(const ValueKey('receipt-supplier')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Atelier Wend Panga').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('receipt-unit-cost')), '2700');
      await tester.pumpAndSettle();
      // (8 × 2 400 + 20 × 2 700) ÷ 28 = 2 614 F
      expect(find.text('Nouveau prix d’achat : 2 614 F'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('stock-save')));
      await tester.tap(find.byKey(const ValueKey('stock-save')));
      await tester.pumpAndSettle();
      verify(() => purchases.receive(productId: 'p1', quantity: 20, supplierId: 's1', unitCost: 2700)).called(1);
    });

    testWidgets('Stock : inventaire d\'un article depuis la barre du bas', (tester) async {
      when(() => stock.count('p2', 18, null)).thenAnswer((_) async {});
      await pump(tester, AdminCatalogPage.route);
      await tester.tap(find.text('Stocks'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('stock-bar-count')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mug blanc').last);
      await tester.pumpAndSettle();
      expect(find.text('Quantité comptée en stock'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('stock-value')), '18');
      await tester.pumpAndSettle();
      expect(find.text('Écart enregistré : -2'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('stock-save')));
      await tester.pumpAndSettle();
      verify(() => stock.count('p2', 18, null)).called(1);
    });

    testWidgets('Responsable production (stock sans catalogue) : seule la section Stocks', (tester) async {
      perms = {'stock.read', 'stock.manage'};
      await pump(tester, AdminCatalogPage.route);
      expect(find.text('Produits'), findsNothing);
      expect(find.text('Stocks'), findsOneWidget);
      expect(find.text('T-shirt unisexe'), findsOneWidget);
      verifyNever(
        () => repo.listProducts(
          search: any(named: 'search'),
          status: any(named: 'status'),
          sort: any(named: 'sort'),
          platform: any(named: 'platform'),
        ),
      );
    });
  });
}

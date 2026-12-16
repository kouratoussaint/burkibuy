import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:monmood/core/supabase/providers.dart';
import 'package:monmood/design_system/components/mm_toast.dart';
import 'package:monmood/design_system/theme.dart';
import 'package:monmood/features/catalog/data/catalog_repository.dart';
import 'package:monmood/features/catalog/domain/catalog_helpers.dart';
import 'package:monmood/features/catalog/presentation/admin/admin_catalog_page.dart';
import 'package:monmood/features/catalog/presentation/admin/admin_product_editor_page.dart';
import 'package:monmood/features/catalog/presentation/admin/catalog_admin_providers.dart';

class _MockRepo extends Mock implements CatalogRepository {}

class _MockStock extends Mock implements StockRepository {}

const _tshirt = ProductSummary(
  id: 'p1',
  slug: 't-shirt-unisexe',
  name: 'T-shirt unisexe',
  status: PublicationStatus.published,
  categoryName: 'T-shirts',
  variantCount: 3,
);
const _mug = ProductSummary(id: 'p2', slug: 'mug-blanc', name: 'Mug blanc', status: PublicationStatus.draft);

void main() {
  setUpAll(
    () => registerFallbackValue(const ProductDetail(id: '', slug: '', name: '', status: PublicationStatus.draft)),
  );
  setUpAll(() => registerFallbackValue(<VariantDraft>[]));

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
    test('types de vues alignés sur la base', () {
      expect(MediaKind.faceFront.db, 'face_front');
      expect(MediaKind.parse('model_3d'), MediaKind.model3d);
    });
  });

  group('Catalogue admin Android', () {
    late _MockRepo repo;
    late _MockStock stock;
    var perms = <String>{'catalog.manage', 'stock.read', 'stock.manage'};

    setUp(() {
      perms = {'catalog.manage', 'stock.read', 'stock.manage'};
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
            variantId: 'v1',
            productId: 'p1',
            productName: 'T-shirt unisexe',
            sku: 'TS-M-BLANC',
            size: 'M',
            colorName: 'Blanc',
            onHand: 8,
            reserved: 12,
            available: -4,
            threshold: 5,
            alert: StockAlert.shortage,
          ),
          StockRow(
            variantId: 'v2',
            productId: 'p1',
            productName: 'T-shirt unisexe',
            sku: 'TS-L-BLANC',
            size: 'L',
            colorName: 'Blanc',
            onHand: 3,
            reserved: 0,
            available: 3,
            threshold: 5,
            alert: StockAlert.reorder,
          ),
        ],
      );
      when(() => stock.history('v1')).thenAnswer((_) async => const []);
      when(() => repo.publicUrl(any())).thenReturn('https://cdn.test/x.webp');
      when(
        () => repo.listProducts(
          search: any(named: 'search'),
          status: any(named: 'status'),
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
            myPermissionsProvider.overrideWith((ref) async => perms),
          ],
          child: MaterialApp.router(theme: MmTheme.light(), routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      return router;
    }

    testWidgets('liste les produits avec catégorie, variantes et statut', (tester) async {
      await pump(tester, AdminCatalogPage.route);
      expect(find.text('T-shirt unisexe'), findsOneWidget);
      expect(find.text('T-shirts · 3 variantes'), findsOneWidget);
      expect(find.text('Sans catégorie · 0 variante'), findsOneWidget);
      expect(find.text('Publié'), findsOneWidget);
      expect(find.text('Brouillon'), findsWidgets);
    });

    testWidgets('filtre par statut', (tester) async {
      await pump(tester, AdminCatalogPage.route);
      await tester.tap(find.text('Brouillons'));
      await tester.pumpAndSettle();
      verify(() => repo.listProducts(search: '', status: PublicationStatus.draft)).called(1);
    });

    testWidgets('« + » ouvre la création ; tailles, couleurs et stock saisis avec l\'article (D72)', (tester) async {
      when(() => repo.createProductWithVariants(any(), any())).thenAnswer((_) async => 'p9');
      when(() => repo.getProduct('p9')).thenAnswer(
        (_) async => const ProductDetail(
          id: 'p9',
          slug: 'casquette-faso',
          name: 'Casquette Faso',
          status: PublicationStatus.draft,
        ),
      );
      when(() => repo.listVariants('p9')).thenAnswer((_) async => const []);
      when(() => repo.listMedia('p9')).thenAnswer((_) async => const []);
      await pump(tester, AdminCatalogPage.route);
      await tester.binding.setSurfaceSize(const Size(360, 3200));
      await tester.tap(find.byTooltip('Ajouter un produit'));
      await tester.pumpAndSettle();
      expect(find.text('Nouveau produit'), findsOneWidget);
      expect(find.text('Tailles, couleurs et stock'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).first, 'Casquette Faso');
      await tester.tap(find.byKey(const ValueKey('vb-size-M')));
      await tester.tap(find.byKey(const ValueKey('vb-size-L')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('vb-color-0')), 'Noir');
      await tester.tap(find.byKey(const ValueKey('vb-add-color')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('vb-color-1')), 'Blanc');
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('vb-same')), '3');
      await tester.tap(find.byKey(const ValueKey('vb-same-apply')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(of: find.byKey(const ValueKey('vb-qty-M|noir')), matching: find.byType(TextField)),
        '5',
      );
      await tester.pumpAndSettle();
      expect(find.text('Quantité en stock (4 variantes, 14 pièces)'), findsOneWidget);
      await tester.tap(find.text('Créer le produit'));
      await tester.pumpAndSettle();
      final captured = verify(() => repo.createProductWithVariants(captureAny(), captureAny())).captured;
      expect((captured[0] as ProductDetail).slug, 'casquette-faso');
      expect(captured[1], [
        (size: 'M', colorName: 'Noir', colorHex: '#111827', quantity: 5),
        (size: 'L', colorName: 'Noir', colorHex: '#111827', quantity: 3),
        (size: 'M', colorName: 'Blanc', colorHex: '#FFFFFF', quantity: 3),
        (size: 'L', colorName: 'Blanc', colorHex: '#FFFFFF', quantity: 3),
      ]);
      expect(find.text('Variantes (0)'), findsOneWidget);
      expect(find.text('Publier'), findsOneWidget);
    });

    testWidgets('création sans la permission « Stock » : quantités masquées', (tester) async {
      perms = {'catalog.manage'};
      await pump(tester, AdminProductEditorPage.routeFor(null));
      await tester.binding.setSurfaceSize(const Size(360, 3200));
      await tester.pumpAndSettle();
      expect(find.text('Variantes (1)'), findsOneWidget);
      expect(find.textContaining('Les quantités se saisissent dans Stock'), findsOneWidget);
      expect(find.byKey(const ValueKey('vb-qty-|')), findsNothing);
    });

    testWidgets('fiche produit : variantes avec interrupteur de disponibilité', (tester) async {
      when(() => repo.getProduct('p1')).thenAnswer(
        (_) async => const ProductDetail(
          id: 'p1',
          slug: 't-shirt-unisexe',
          name: 'T-shirt unisexe',
          status: PublicationStatus.published,
        ),
      );
      when(() => repo.listVariants('p1')).thenAnswer(
        (_) async => const [
          ProductVariant(
            id: 'v1',
            productId: 'p1',
            sku: 'T-SHIRT-UNISEXE-M-BLANC',
            size: 'M',
            colorName: 'Blanc',
            colorHex: '#FFFFFF',
          ),
        ],
      );
      when(() => repo.listMedia('p1')).thenAnswer((_) async => const []);
      await pump(tester, AdminProductEditorPage.routeFor('p1'));
      expect(find.text('M · Blanc'), findsOneWidget);
      expect(find.byType(Switch), findsOneWidget);
      expect(find.text('Repasser en brouillon'), findsOneWidget);
    });

    testWidgets('Stocks : groupé par article ; entrée de stock sur une variante', (tester) async {
      when(() => stock.receive('v1', 10, null)).thenAnswer((_) async {});
      await pump(tester, AdminCatalogPage.route);
      await tester.tap(find.text('Stocks'));
      await tester.pumpAndSettle();
      expect(find.text('T-shirt unisexe'), findsOneWidget, reason: 'une carte par article');
      expect(find.text('Articles à commander'), findsOneWidget);
      expect(find.text('Rupture : 1'), findsOneWidget);
      expect(find.text('Stock bas : 1'), findsOneWidget);
      await tester.tap(find.text('T-shirt unisexe'));
      await tester.pumpAndSettle();
      expect(find.text('réservé 12 · dispo -4'), findsOneWidget);
      await tester.tap(find.byTooltip('Historique et seuil').first);
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Quantité reçue'), '10');
      await tester.tap(find.text('Enregistrer'));
      await tester.pumpAndSettle();
      verify(() => stock.receive('v1', 10, null)).called(1);
    });

    testWidgets('Stocks : toutes les variantes d\'un coup, puis une seule, en une opération', (tester) async {
      when(() => stock.applyMany(any(), note: any(named: 'note'))).thenAnswer((_) async => 2);
      await pump(tester, AdminCatalogPage.route);
      await tester.tap(find.text('Stocks'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('T-shirt unisexe'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('bulk-p1')), '10');
      await tester.tap(find.byKey(const ValueKey('bulk-apply-p1')));
      await tester.pumpAndSettle();
      expect(find.text('18'), findsOneWidget, reason: '8 + 10');
      expect(find.text('13'), findsOneWidget, reason: '3 + 10');
      await tester.tap(find.descendant(of: find.byKey(const ValueKey('step-v2')), matching: find.byIcon(Icons.add)));
      await tester.pumpAndSettle();
      expect(find.text('14'), findsOneWidget);
      await tester.tap(find.text('Enregistrer (2)'));
      await tester.pumpAndSettle();
      final items =
          verify(() => stock.applyMany(captureAny(), note: any(named: 'note'))).captured.single
              as List<({String variantId, bool add, int quantity})>;
      expect(items, [(variantId: 'v1', add: true, quantity: 10), (variantId: 'v2', add: true, quantity: 11)]);
    });

    testWidgets('Responsable production (stock sans catalogue) : seule la section Stocks', (tester) async {
      perms = {'stock.read', 'stock.manage'};
      await pump(tester, AdminCatalogPage.route);
      expect(find.text('Produits'), findsNothing);
      expect(find.text('Stocks'), findsOneWidget);
      expect(find.text('T-shirt unisexe'), findsOneWidget);
      await tester.tap(find.text('T-shirt unisexe'));
      await tester.pumpAndSettle();
      expect(find.text('M · Blanc'), findsOneWidget);
      verifyNever(
        () => repo.listProducts(
          search: any(named: 'search'),
          status: any(named: 'status'),
        ),
      );
    });
  });
}

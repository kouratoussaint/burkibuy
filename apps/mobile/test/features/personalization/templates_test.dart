import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mm_design_engine/mm_design_engine.dart' as engine;
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/core/supabase/providers.dart';
import 'package:burkibuy/design_system/components/mm_toast.dart';
import 'package:burkibuy/design_system/theme.dart';
import 'package:burkibuy/features/catalog/data/catalog_repository.dart';
import 'package:burkibuy/features/catalog/domain/catalog_helpers.dart';
import 'package:burkibuy/features/catalog/presentation/admin/catalog_admin_providers.dart';
import 'package:burkibuy/features/catalog/presentation/shop/product_page.dart';
import 'package:burkibuy/features/personalization/data/templates_repository.dart';
import 'package:burkibuy/features/personalization/data/zones_repository.dart';
import 'package:burkibuy/features/personalization/presentation/admin_templates_page.dart';
import 'package:burkibuy/features/personalization/presentation/admin_zones_page.dart';
import 'package:burkibuy/features/personalization/presentation/collections_page.dart';
import 'package:burkibuy/features/personalization/presentation/editor/design_canvas.dart';
import 'package:burkibuy/features/personalization/presentation/editor/design_editor_page.dart';
import 'package:burkibuy/features/personalization/presentation/templates_providers.dart';

import 'creation_fakes.dart';
import 'templates_fakes.dart';

class _MockZones extends Mock implements ZonesRepository {}

const _zone = PersonalizationZone(
  id: tplZone,
  productId: tplProduct,
  code: 'poitrine',
  name: 'Poitrine',
  face: SupportFace.front,
  widthMm: 280,
  heightMm: 360,
  safeMarginMm: 10,
  status: ZoneStatus.active,
);

void main() {
  test('code d\'un modèle d\'après son nom', () {
    expect(templateCode('Drapeau & prénom'), 'drapeau-prenom');
    expect(templateCode('  Équipe du Faso 2026 '), 'equipe-du-faso-2026');
    expect(templateCode('A'), 'modele-a');
  });

  test('catalogue public : collections non vides seulement, modèles par collection', () {
    final catalog = TemplateCatalog(
      collections: const [
        TemplateCollection(id: 'col1', name: 'Africa Style'),
        TemplateCollection(id: 'col2', name: 'Vide'),
      ],
      templates: [
        fakeTemplate(),
        fakeTemplate(id: 't2', collectionId: null),
      ],
    );
    expect(catalog.visibleCollections.map((c) => c.name), ['Africa Style']);
    expect(catalog.of(null).single.id, 't2');
  });

  group('Écrans', () {
    late FakeTemplatesRepository templates;
    late _MockZones zones;
    late FakeCreationsRepository server;

    setUp(() {
      templates = FakeTemplatesRepository(
        templates: [
          fakeTemplate(),
          fakeTemplate(id: 't2', name: 'Maillot officiel', customizable: false),
        ],
      );
      zones = _MockZones();
      server = FakeCreationsRepository();
      when(() => zones.activeZonesFor(tplProduct, any())).thenAnswer((_) async => const [_zone]);
      when(() => zones.zones(tplProduct)).thenAnswer((_) async => const [_zone]);
    });
    tearDown(MmToast.hide);

    Future<void> pump(WidgetTester tester, String location, {Set<String> perms = const {}}) async {
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final router = GoRouter(
        initialLocation: location,
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const Scaffold(body: HomeCollectionsSection()),
          ),
          GoRoute(
            path: CollectionsPage.route,
            builder: (_, s) => CollectionsPage(collectionId: s.uri.queryParameters['collection']),
          ),
          GoRoute(
            path: ProductPage.route,
            builder: (_, s) => Scaffold(body: Text('Produit ${s.uri.queryParameters['modele']}')),
          ),
          GoRoute(
            path: DesignEditorPage.route,
            builder: (_, s) => DesignEditorPage(
              productId: s.pathParameters['productId']!,
              variantId: s.uri.queryParameters['variante']!,
              templateId: s.uri.queryParameters['modele'],
            ),
          ),
          GoRoute(path: AdminTemplatesPage.route, builder: (_, _) => const AdminTemplatesPage()),
          GoRoute(
            path: DesignEditorPage.templateRoute,
            builder: (_, s) => DesignEditorPage.template(authorTemplateId: s.pathParameters['templateId']!),
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            templatesRepositoryProvider.overrideWithValue(templates),
            zonesRepositoryProvider.overrideWithValue(zones),
            myPermissionsProvider.overrideWith((_) async => perms),
            adminProductsProvider.overrideWith(
              (ref, f) async => const [
                ProductSummary(
                  id: tplProduct,
                  slug: 't-shirt',
                  name: 'T-shirt unisexe',
                  status: PublicationStatus.published,
                ),
              ],
            ),
            ...creationOverrides(tempStore(), server),
          ],
          child: MaterialApp.router(theme: MmTheme.light(), routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('Accueil « Nos collections » → collection → modèle sur la fiche produit', (tester) async {
      await pump(tester, '/');
      expect(find.text('Nos collections'), findsOneWidget);
      expect(find.text('Africa Style'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Collection Africa Style'));
      await tester.pumpAndSettle();
      expect(find.text('Drapeau et prénom'), findsOneWidget);
      expect(find.text('T-shirt unisexe · tel quel'), findsOneWidget, reason: 'D12 : modèle non personnalisable');
      await tester.tap(find.text('Drapeau et prénom'));
      await tester.pumpAndSettle();
      expect(find.text('Produit t1'), findsOneWidget);
    });

    testWidgets('création d\'après un modèle : élément figé protégé, prénom modifiable', (tester) async {
      await pump(tester, DesignEditorPage.routeFor(tplProduct, 'v2', productName: 'T-shirt', templateId: 't1'));
      final c = tester.widget<DesignCanvas>(find.byType(DesignCanvas)).controller;
      expect(c.zone.elements.map((e) => e.id), ['flag', 'name']);
      expect(c.editor.document.variantId, 'v2');
      expect(c.editor.document.templateVersionId, 'tv-t1');
      c.select('flag');
      expect(c.delete, throwsA(isA<engine.EditRefused>()));
      c.select('name');
      c.updateText((t) => t.copyWith(text: 'Awa'));
      await tester.pump(const Duration(seconds: 2)); // fin de la pause de sauvegarde automatique
      await settleIo(tester, until: () => server.server.isNotEmpty);
      final saved = server.server.values.single.c;
      expect(saved.templateVersionId, 'tv-t1');
      expect(saved.title, 'Drapeau et prénom');
    });

    testWidgets('équipe : liste, nouveau modèle → atelier, figer, publier', (tester) async {
      await pump(tester, AdminTemplatesPage.route, perms: {'templates.manage', 'templates.publish'});
      expect(find.text('Africa Style'), findsOneWidget);
      expect(find.text('Publié · v1'), findsNWidgets(2));
      expect(find.text('Commander seul'), findsOneWidget);

      await tester.tap(find.byTooltip('Nouveau modèle'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('template-product')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('T-shirt unisexe').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('template-name')), 'Faso Mood');
      await tester.tap(find.text('Créer et concevoir'));
      await tester.pumpAndSettle();

      expect(find.text('Modèle : Faso Mood'), findsOneWidget);
      final c = tester.widget<DesignCanvas>(find.byType(DesignCanvas)).controller;
      c.addShape(engine.ShapeKind.rectangle);
      await tester.pump();
      await tester.tap(find.byTooltip('Figer pour le client'));
      await tester.pump();
      expect(c.selected!.editable, isFalse);
      expect(find.byTooltip('Rendre modifiable'), findsOneWidget);

      await tester.tap(find.text('Publier'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Publier').last);
      await tester.pumpAndSettle();
      expect(templates.published, ['new1']);
      expect(templates.drafts['new1']!['zones'][0]['elements'][0]['editable'], isFalse);
      expect(find.text('Version 1 du modèle publiée.'), findsOneWidget);
    });

    testWidgets('équipe sans « Publier » : enregistrer seulement', (tester) async {
      templates.templates.add(fakeTemplate(id: 't3', published: false, status: PublicationStatus.draft));
      await pump(tester, DesignEditorPage.routeForTemplate('t3'), perms: {'templates.manage'});
      expect(find.text('Publier'), findsNothing);
      await tester.tap(find.text('Enregistrer'));
      await tester.pumpAndSettle();
      expect(templates.drafts.containsKey('t3'), isTrue);
      expect(find.text('Brouillon du modèle enregistré.'), findsOneWidget);
    });
  });
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/core/supabase/providers.dart';
import 'package:burkibuy/design_system/components/mm_toast.dart';
import 'package:burkibuy/design_system/theme.dart';
import 'package:burkibuy/features/catalog/data/catalog_repository.dart';
import 'package:burkibuy/features/catalog/domain/catalog_helpers.dart';
import 'package:burkibuy/features/catalog/presentation/admin/catalog_admin_providers.dart';
import 'package:burkibuy/features/personalization/data/zones_repository.dart';
import 'package:burkibuy/features/personalization/presentation/admin_zones_page.dart';

class _MockZones extends Mock implements ZonesRepository {}

class _MockCatalog extends Mock implements CatalogRepository {}

const _zone = PersonalizationZone(
  id: 'z1',
  productId: 'p1',
  code: 'poitrine-centre',
  name: 'Poitrine (centrale)',
  face: SupportFace.front,
  widthMm: 280,
  heightMm: 360,
  safeMarginMm: 10,
  techniques: ['dtf'],
  version: 2,
  status: ZoneStatus.active,
);

void main() {
  setUpAll(() => registerFallbackValue(_zone));

  test('affichage en cm comme la maquette ADM-06', () {
    expect(cm(280), '28 cm');
    expect(cm(255), '25,5 cm');
  });

  group('Zones de personnalisation (ADM-06)', () {
    late _MockZones zones;
    late _MockCatalog catalog;
    var perms = <String>{'zones.manage'};

    setUp(() {
      perms = {'zones.manage'};
      zones = _MockZones();
      catalog = _MockCatalog();
      when(
        () => catalog.listProducts(
          search: any(named: 'search'),
          status: any(named: 'status'),
        ),
      ).thenAnswer(
        (_) async => const [
          ProductSummary(id: 'p1', slug: 't-shirt', name: 'T-shirt unisexe', status: PublicationStatus.published),
        ],
      );
      when(() => zones.zones('p1')).thenAnswer((_) async => const [_zone]);
      when(zones.techniques).thenAnswer(
        (_) async => const [Technique(code: 'sublimation', name: 'Sublimation'), Technique(code: 'dtf', name: 'DTF')],
      );
    });
    tearDown(MmToast.hide);

    Future<void> pump(WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 900));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            zonesRepositoryProvider.overrideWithValue(zones),
            catalogRepositoryProvider.overrideWithValue(catalog),
            myPermissionsProvider.overrideWith((ref) async => perms),
          ],
          child: MaterialApp(theme: MmTheme.light(), home: const AdminZonesPage()),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('tuile : nom, L × H en cm, statut', (tester) async {
      await pump(tester);
      expect(find.text('T-shirt unisexe'), findsOneWidget);
      expect(find.text('Poitrine (centrale)'), findsOneWidget);
      expect(find.text('L : 28 cm   H : 36 cm'), findsOneWidget);
      expect(find.text('Active'), findsOneWidget);
    });

    testWidgets('création : code proposé, marge contrôlée, enregistrement en brouillon', (tester) async {
      when(() => zones.save(any())).thenAnswer((_) async {});
      await pump(tester);
      await tester.tap(find.byTooltip('Ajouter une zone'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextFormField, 'Ex. Poitrine (centrale)'), 'Dos (complet)');
      await tester.enterText(find.widgetWithText(TextFormField, 'Largeur'), '300');
      await tester.enterText(find.widgetWithText(TextFormField, 'Hauteur'), '400');
      await tester.enterText(find.widgetWithText(TextFormField, 'Marge'), '250');
      await tester.pump();
      expect(find.textContaining('La marge doit laisser'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextFormField, 'Marge'), '10');
      await tester.pump();
      await tester.tap(find.text('DTF'));
      await tester.pump();
      await tester.ensureVisible(find.text('Enregistrer'));
      await tester.tap(find.text('Enregistrer'));
      await tester.pumpAndSettle();
      final saved = verify(() => zones.save(captureAny())).captured.single as PersonalizationZone;
      expect(saved.code, 'dos-complet');
      expect(saved.widthMm, 300);
      expect(saved.safeMarginMm, 10);
      expect(saved.techniques, ['dtf']);
      expect(saved.status, ZoneStatus.draft);
    });

    testWidgets('sans zones.manage : message, aucune zone chargée', (tester) async {
      perms = {'templates.manage'};
      await pump(tester);
      expect(find.textContaining('nécessitent la permission'), findsOneWidget);
      verifyNever(() => zones.zones(any()));
    });
  });
}

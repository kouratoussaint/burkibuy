import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mm_design_engine/mm_design_engine.dart' as engine;
import 'package:mocktail/mocktail.dart';
import 'package:monmood/design_system/components/mm_toast.dart';
import 'package:monmood/design_system/theme.dart';
import 'package:monmood/features/personalization/data/creation_store.dart';
import 'package:monmood/features/personalization/data/zones_repository.dart';
import 'package:monmood/features/personalization/presentation/admin_zones_page.dart';
import 'package:monmood/features/personalization/presentation/editor/design_canvas.dart';
import 'package:monmood/features/personalization/presentation/editor/design_editor_page.dart';
import 'package:monmood/features/personalization/presentation/my_creations_page.dart';

import 'creation_fakes.dart';

class _MockZones extends Mock implements ZonesRepository {}

const _p = '20000000-0000-4000-8000-000000000001';
const _v = '30000000-0000-4000-8000-000000000001';
const _zoneId = '40000000-0000-4000-8000-000000000001';
String _id(int n) => '60000000-0000-4000-8000-${n.toString().padLeft(12, '0')}';

LocalCreation _creation(int n, {String title = 'T-shirt BF', SyncState state = SyncState.pending}) => LocalCreation(
  id: _id(n),
  productId: _p,
  variantId: _v,
  productName: 'T-shirt classique',
  title: title,
  updatedAt: DateTime(2026, 12, 14, 9, 30),
  state: state,
  document: const engine.CreationDocument(
    productId: _p,
    variantId: _v,
    zones: [
      engine.ZoneDesign(
        zoneId: _zoneId,
        zoneCode: 'poitrine',
        widthMm: 280,
        heightMm: 360,
        safeMarginMm: 10,
        elements: [
          engine.ShapeElement(id: 'shape-1', box: engine.Box(x: 0.5, y: 0.5, w: 0.4, h: 0.3), fill: '#FF7A00'),
        ],
      ),
    ],
  ).toJson(),
);

void main() {
  late CreationStore store;
  late FakeCreationsRepository server;
  late _MockZones zones;

  setUp(() {
    store = tempStore();
    server = FakeCreationsRepository();
    zones = _MockZones();
    when(() => zones.activeZonesFor(_p, _v)).thenAnswer(
      (_) async => const [
        PersonalizationZone(
          id: _zoneId,
          productId: _p,
          code: 'poitrine',
          name: 'Poitrine',
          face: SupportFace.front,
          widthMm: 280,
          heightMm: 360,
          safeMarginMm: 10,
          status: ZoneStatus.active,
        ),
      ],
    );
  });
  tearDown(MmToast.hide);

  Future<void> pump(WidgetTester tester, Widget home) async {
    await tester.binding.setSurfaceSize(const Size(360, 780));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(body: home),
        ),
        GoRoute(path: MyCreationsPage.route, builder: (_, _) => const MyCreationsPage()),
        GoRoute(
          path: DesignEditorPage.existingRoute,
          builder: (_, s) => DesignEditorPage.existing(creationId: s.pathParameters['creationId']!),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [zonesRepositoryProvider.overrideWithValue(zones), ...creationOverrides(store, server)],
        child: MaterialApp.router(theme: MmTheme.light(), routerConfig: router),
      ),
    );
    await settleIo(tester, rounds: 30);
  }

  testWidgets('onglet Créer (planche 12 n° 8) : modes de création et « Mes créations »', (tester) async {
    await tester.runAsync(() => store.write(_creation(1)));
    var free = 0;
    await pump(tester, CreateTab(onCreateFree: () => free++));
    expect(find.text('Créer mon article'), findsOneWidget);
    expect(find.text('Utiliser un modèle'), findsOneWidget);
    expect(find.text('Mes créations'), findsOneWidget);
    expect(find.bySemanticsLabel('T-shirt BF'), findsOneWidget);
    expect(server.server.containsKey(_id(1)), isTrue, reason: 'brouillon en attente renvoyé à l\'ouverture');

    await tester.tap(find.text('Utiliser un modèle'));
    await tester.pump();
    expect(find.textContaining('lot 4.6'), findsOneWidget);
    await tester.tap(find.text('Créer librement'));
    expect(free, 1);

    await tester.tap(find.text('Voir tout'));
    await tester.pumpAndSettle();
    await settleIo(tester, rounds: 10);
    expect(find.text('Modifiée le 14/12/2026 à 09:30'), findsOneWidget);
    expect(find.text('T-shirt classique'), findsOneWidget);
  });

  testWidgets('« Mes créations » : hors connexion, badge « Sur ce téléphone »', (tester) async {
    server.offline = true;
    await tester.runAsync(() => store.write(_creation(1)));
    await pump(tester, const MyCreationsPage());
    expect(find.text('T-shirt BF'), findsOneWidget);
    expect(find.text('Sur ce téléphone'), findsOneWidget);
  });

  testWidgets('conflit : le client choisit « L\'autre version »', (tester) async {
    await tester.runAsync(() async {
      await store.write(_creation(1, state: SyncState.synced).copyWith(baseRevision: 1));
      server.server[_id(1)] = (revision: 1, c: _creation(1), versions: 0);
      server.editElsewhere(_id(1), title: 'Version tablette', document: _creation(1).document);
      await store.write(
        (await store.read(_id(1)))!.copyWith(state: SyncState.pending, updatedAt: DateTime(2026, 12, 14, 10)),
      );
    });
    await pump(tester, const MyCreationsPage());
    await settleIo(tester, until: () => find.text('Modifiée ailleurs').evaluate().isNotEmpty);
    expect(find.text('Modifiée ailleurs'), findsOneWidget);
    await tester.tap(find.text('T-shirt BF'));
    await tester.pumpAndSettle();
    expect(find.text('Modifiée sur un autre appareil'), findsOneWidget);
    await tester.tap(find.text('L\'autre version'));
    await settleIo(tester, until: () => find.text('Version tablette').evaluate().isNotEmpty);
    expect(find.text('Version tablette'), findsOneWidget);
    expect(find.text('Modifiée ailleurs'), findsNothing);
  });

  testWidgets('reprise dans l\'atelier : le document enregistré est rouvert', (tester) async {
    await tester.runAsync(() => store.write(_creation(1, state: SyncState.synced).copyWith(baseRevision: 1)));
    server.server[_id(1)] = (revision: 1, c: _creation(1), versions: 0);
    await pump(tester, const MyCreationsPage());
    await tester.tap(find.text('T-shirt BF'));
    await settleIo(tester, until: () => find.byType(DesignCanvas).evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    final c = tester.widget<DesignCanvas>(find.byType(DesignCanvas)).controller;
    expect(c.zone.elements.single.id, 'shape-1');
    expect(c.editor.canUndo, isFalse);
    expect(find.byTooltip('Enregistré'), findsOneWidget);
  });
}

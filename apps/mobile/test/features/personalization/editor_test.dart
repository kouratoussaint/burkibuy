import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mm_design_engine/mm_design_engine.dart' as engine;
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/design_system/components/mm_toast.dart';
import 'package:burkibuy/design_system/theme.dart';
import 'package:burkibuy/features/personalization/data/zones_repository.dart';
import 'package:burkibuy/features/personalization/domain/editor_fonts.dart';
import 'package:burkibuy/features/personalization/presentation/admin_zones_page.dart';
import 'package:burkibuy/features/personalization/presentation/editor/design_canvas.dart';
import 'package:burkibuy/features/personalization/presentation/editor/design_editor_controller.dart';
import 'package:burkibuy/features/personalization/presentation/editor/design_editor_page.dart';

import 'creation_fakes.dart';

class _MockZones extends Mock implements ZonesRepository {}

const _frontId = '40000000-0000-4000-8000-000000000001';
const _backId = '40000000-0000-4000-8000-000000000002';

const _front = PersonalizationZone(
  id: _frontId,
  productId: 'p1',
  code: 'poitrine-centre',
  name: 'Poitrine',
  face: SupportFace.front,
  widthMm: 280,
  heightMm: 360,
  safeMarginMm: 10,
  status: ZoneStatus.active,
);

const _back = PersonalizationZone(
  id: _backId,
  productId: 'p1',
  code: 'dos',
  name: 'Dos',
  face: SupportFace.back,
  widthMm: 300,
  heightMm: 400,
  allowedElementTypes: ['text'],
  status: ZoneStatus.active,
);

engine.TextElement _text(String t, {double size = 30}) => engine.TextElement(
  id: '',
  box: const engine.Box(x: 0.5, y: 0.5, w: 0.1, h: 0.1),
  text: t,
  fontFamily: 'Poppins',
  fontWeight: 700,
  fontSizeMm: size,
);

DesignEditorController _controller() {
  var n = 0;
  return DesignEditorController(
    productId: '20000000-0000-4000-8000-000000000001',
    variantId: '30000000-0000-4000-8000-000000000001',
    zones: const [
      EditorZone(zone: _front),
      EditorZone(zone: _back),
    ],
    newId: (t) => '${t.name}-${++n}',
  );
}

void main() {
  test('polices M13 : 13 familles, graisses proposées seulement si disponibles', () {
    expect(editorFonts, hasLength(13));
    expect(editorFont('Anton').weights, [400]);
    expect(editorFont('Montserrat').closestWeight(600), 700);
    expect(editorFont('Oswald').variations(700)!.single.value, 700);
    expect(editorFont('Pacifico').variations(700), isNull);
    expect(editorFont('Police retirée').family, 'Poppins');
  });

  test('zones d\'une variante : la zone propre à la variante remplace la zone commune de même code', () {
    const specific = PersonalizationZone(
      id: 'z-v',
      productId: 'p1',
      variantId: 'v2',
      code: 'poitrine-centre',
      name: 'Poitrine (XXL)',
      face: SupportFace.front,
      widthMm: 300,
      heightMm: 380,
      status: ZoneStatus.active,
    );
    const draft = PersonalizationZone(
      id: 'z-d',
      productId: 'p1',
      code: 'manche',
      name: 'Manche',
      face: SupportFace.left,
      widthMm: 80,
      heightMm: 80,
    );
    final all = [_front, _back, specific, draft];
    expect(resolveVariantZones(all, 'v1').map((z) => z.id), [_frontId, _backId]);
    expect(resolveVariantZones(all, 'v2').map((z) => z.id), [_backId, 'z-v']);
  });

  group('Contrôleur de l\'éditeur (Lot 07 §4)', () {
    test('ajout de texte : centré, boîte à la taille du contenu, sélectionné', () {
      final c = _controller();
      c.addText(_text('BurkiBuy'));
      final e = c.selected! as engine.TextElement;
      expect(e.box.x, 0.5);
      expect(e.box.y, 0.5);
      final size = c.frame.sizeMm(e.box);
      expect(size.width, greaterThan(size.height));
      expect(c.issues, isEmpty);
    });

    test('un texte plus large que la zone sûre est réduit pour y entrer entièrement', () {
      final c = _controller();
      c.addText(_text('Un très long texte pour la poitrine', size: 60));
      final b = c.frame.boundsOfMm(c.selected!.box);
      expect(b.within(c.frame.safeAreaMm, eps: 1e-6), isTrue);
      expect((c.selected! as engine.TextElement).fontSizeMm, lessThan(60));
    });

    test('éléments autorisés par zone : pas de forme sur le dos', () {
      final c = _controller()..selectZone(_backId);
      expect(() => c.addShape(engine.ShapeKind.rectangle), throwsA(isA<engine.EditRefused>()));
      c.addText(_text('DOS'));
      expect(c.zone.elements, hasLength(1));
    });

    test('glisser : aimantation sur le centre, une seule étape d\'historique', () {
      final c = _controller()..addShape(engine.ShapeKind.ellipse);
      c.beginGesture(GestureMode.move);
      c.dragBy(40, 0);
      expect(c.guides, contains(engine.Guide.centerHorizontal));
      c.dragBy(1.2, 0.5); // 1,2 mm du centre : recalé
      expect(c.frame.toMmX(c.selected!.box.x), closeTo(140, 1e-9));
      expect(c.guides, containsAll([engine.Guide.centerVertical, engine.Guide.centerHorizontal]));
      c.dragBy(60, -30);
      c.endGesture();
      expect(c.guides, isEmpty);
      expect(c.frame.toMmX(c.selected!.box.x), closeTo(200, 1e-9));
      c.undo();
      expect(c.selected!.box.x, 0.5);
      c.undo();
      expect(c.zone.elements, isEmpty);
      expect(c.selected, isNull);
    });

    test('pincer : le texte grandit avec sa boîte, rotation aimantée à 45°', () {
      final c = _controller()..addText(_text('BF', size: 20));
      final before = c.selected! as engine.TextElement;
      c.beginGesture(GestureMode.pinch);
      c.transformBy(factor: 1.5, rotationDeg: 44);
      c.endGesture();
      final after = c.selected! as engine.TextElement;
      expect(after.fontSizeMm, closeTo(before.fontSizeMm * 1.5, 1e-9));
      expect(after.box.w, closeTo(before.box.w * 1.5, 1e-9));
      expect(after.box.rotation, 45);
    });

    test('taille bornée : jamais sous 5 mm', () {
      final c = _controller()..addShape(engine.ShapeKind.rectangle);
      c.beginGesture(GestureMode.resize);
      c.transformBy(factor: 0.001);
      c.endGesture();
      final s = c.frame.sizeMm(c.selected!.box);
      expect(s.height, closeTo(5, 1e-9));
    });

    test('élément verrouillé : geste et suppression refusés, déverrouillage possible', () {
      final c = _controller()..addShape(engine.ShapeKind.triangle);
      c.toggleLock();
      expect(() => c.beginGesture(GestureMode.move), throwsA(isA<engine.EditRefused>()));
      expect(c.delete, throwsA(isA<engine.EditRefused>()));
      c.toggleLock();
      c.delete();
      expect(c.zone.elements, isEmpty);
    });

    test('hors zone : avertissement en erreur, détection du doigt sur une boîte tournée', () {
      final c = _controller()..addShape(engine.ShapeKind.rectangle);
      c.beginGesture(GestureMode.move);
      c.dragBy(130, 0);
      c.endGesture();
      expect(c.issueOf(c.selected!.id)!.kind, engine.IssueKind.overflowsZone);

      final d = _controller()..addShape(engine.ShapeKind.rectangle);
      d.beginGesture(GestureMode.rotate);
      d.transformBy(rotationDeg: 90);
      d.endGesture();
      final s = d.frame.sizeMm(d.selected!.box); // plus large que haut avant rotation
      expect(d.hitTest(engine.Vec(140, 180 + s.width / 2 - 1))?.id, d.selected!.id);
      expect(d.hitTest(engine.Vec(140 + s.width / 2 - 1, 180)), isNull);
    });

    test('couleur : texte et forme ; refus sans sélection', () {
      final c = _controller();
      expect(() => c.setColor('#EF4444'), throwsA(isA<engine.EditRefused>()));
      c.addText(_text('A'));
      c.setColor('#EF4444');
      expect((c.selected! as engine.TextElement).color, '#EF4444');
      c.addShape(engine.ShapeKind.rectangle);
      c.setColor('#10B981');
      expect((c.selected! as engine.ShapeElement).fill, '#10B981');
    });

    test('le document produit respecte le contrat JSON (ADR-003)', () {
      final c = _controller()
        ..addText(_text('Ouaga'))
        ..addShape(engine.ShapeKind.ellipse)
        ..duplicate();
      final errors = engine.validateDocumentJson(c.editor.document.toJson());
      expect(errors, isEmpty);
    });
  });

  group('Atelier de création (maquette « Mon design »)', () {
    late _MockZones zones;
    late FakeCreationsRepository server;

    setUp(() {
      zones = _MockZones();
      server = FakeCreationsRepository();
      when(() => zones.activeZonesFor('p1', 'v1')).thenAnswer((_) async => const [_front, _back]);
    });
    tearDown(MmToast.hide);

    Future<void> pump(WidgetTester tester, {Size size = const Size(360, 780), double textScale = 1}) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (context, _) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => context.push(DesignEditorPage.routeFor('p1', 'v1')),
                  child: const Text('Ouvrir'),
                ),
              ),
            ),
          ),
          GoRoute(
            path: DesignEditorPage.route,
            builder: (_, state) => DesignEditorPage(
              productId: state.pathParameters['productId']!,
              variantId: state.uri.queryParameters['variante']!,
            ),
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [zonesRepositoryProvider.overrideWithValue(zones), ...creationOverrides(tempStore(), server)],
          child: MediaQuery(
            data: MediaQueryData(size: size, textScaler: TextScaler.linear(textScale)),
            child: MaterialApp.router(theme: MmTheme.light(), routerConfig: router),
          ),
        ),
      );
      await tester.tap(find.text('Ouvrir'));
      await tester.pumpAndSettle();
    }

    DesignEditorController controllerOf(WidgetTester tester) =>
        tester.widget<DesignCanvas>(find.byType(DesignCanvas)).controller;

    testWidgets('écran de la maquette : outils, zones, dimensions', (tester) async {
      await pump(tester);
      expect(find.text('Mon design'), findsOneWidget);
      for (final label in ['Texte', 'Image', 'Éléments', 'Couleur', 'Calques', 'Enregistrer', 'Aperçu 3D']) {
        expect(find.text(label), findsWidgets, reason: label);
      }
      expect(find.text('Face avant · Poitrine'), findsOneWidget);
      expect(find.text('Zone imprimable : 28 cm × 36 cm'), findsOneWidget);
      await tester.ensureVisible(find.text('Dos · Dos', skipOffstage: false));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dos · Dos'));
      await tester.pumpAndSettle();
      expect(find.text('Zone imprimable : 30 cm × 40 cm'), findsOneWidget);
    });

    testWidgets('forme : ajout, sélection, déplacement au doigt, annuler', (tester) async {
      await pump(tester);
      await tester.tap(find.text('Éléments'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Cercle / ellipse'));
      await tester.pumpAndSettle();
      final c = controllerOf(tester);
      expect(c.selected, isA<engine.ShapeElement>());
      expect(find.byTooltip('Dupliquer'), findsOneWidget);

      final canvas = find.byKey(const Key('design-canvas'));
      await tester.drag(canvas, const Offset(0, 80));
      await tester.pumpAndSettle();
      expect(c.selected!.box.y, greaterThan(0.55));
      await tester.tap(find.byTooltip('Annuler'));
      await tester.pumpAndSettle();
      expect(c.selected!.box.y, 0.5);
    });

    testWidgets('texte : ajout depuis le panneau, puis modification', (tester) async {
      await pump(tester);
      await tester.tap(find.text('Texte'));
      await tester.pumpAndSettle();
      expect(find.text('Ajouter un texte'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('text-content')), 'Wend Kuuni');
      await tester.ensureVisible(find.text('Anton', skipOffstage: false));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Anton'));
      await tester.pump();
      await tester.tap(find.text('Ajouter'));
      await tester.pumpAndSettle();
      final c = controllerOf(tester);
      final t = c.selected! as engine.TextElement;
      expect(t.text, 'Wend Kuuni');
      expect(t.fontFamily, 'Anton');
      expect(t.fontWeight, 400);

      await tester.tap(find.byTooltip('Modifier'));
      await tester.pumpAndSettle();
      expect(find.text('Modifier le texte'), findsOneWidget);
      await tester.tap(find.byTooltip('À gauche'));
      await tester.tap(find.text('Appliquer'));
      await tester.pumpAndSettle();
      expect((c.selected! as engine.TextElement).align, engine.TextAlign.left);
    });

    testWidgets('calques : liste, masquer ; Enregistrer crée la version 1', (tester) async {
      await pump(tester);
      final c = controllerOf(tester)
        ..addShape(engine.ShapeKind.rectangle)
        ..addText(_text('Top'));
      await tester.pump();
      await tester.tap(find.text('Calques').last);
      await tester.pumpAndSettle();
      expect(find.text('« Top »'), findsOneWidget);
      expect(find.text('Rectangle'), findsOneWidget);
      await tester.tap(find.byTooltip('Masquer').first);
      await tester.pumpAndSettle();
      expect(c.zone.elements.last.visible, isFalse);
      Navigator.of(tester.element(find.text('« Top »'))).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Enregistrer'));
      await settleIo(tester, until: () => find.text('Version 1 enregistrée.').evaluate().isNotEmpty);
      expect(find.text('Version 1 enregistrée.'), findsOneWidget);
      expect(server.server.values.single.versions, 1);
    });

    testWidgets('quitter : pas de confirmation, le brouillon est gardé', (tester) async {
      await pump(tester);
      controllerOf(tester).addShape(engine.ShapeKind.rectangle);
      await tester.pump();
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await settleIo(tester, until: () => server.server.isNotEmpty);
      expect(find.text('Ouvrir'), findsOneWidget);
      expect(server.server.values.single.c.document['zones'], isNotEmpty);
    });

    testWidgets('« Aperçu 3D » : aperçu 2D de repli, zone par zone', (tester) async {
      await pump(tester);
      controllerOf(tester).addText(_text('BF'));
      await tester.pump();
      await tester.tap(find.text('Aperçu 3D'));
      await tester.pumpAndSettle();
      expect(find.text('Aperçu'), findsOneWidget);
      expect(find.textContaining('Aperçu 2D'), findsOneWidget);
      expect(find.text('Zone imprimable : 28 cm × 36 cm'), findsOneWidget);
      await tester.tap(find.text('Dos · Dos').last);
      await tester.pumpAndSettle();
      expect(find.text('Cette zone est vide.'), findsOneWidget);
    });

    testWidgets('sans zone active : message, aucun éditeur', (tester) async {
      when(() => zones.activeZonesFor('p1', 'v1')).thenAnswer((_) async => const []);
      await pump(tester);
      expect(find.textContaining('pas encore de zone de personnalisation'), findsOneWidget);
      expect(find.byType(DesignCanvas), findsNothing);
    });

    testWidgets('petit écran 360 dp, texte agrandi × 1,3, élément sélectionné : aucun débordement', (tester) async {
      await pump(tester, size: const Size(360, 640), textScale: 1.3);
      controllerOf(tester).addText(_text('Ok'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byTooltip('Supprimer'), findsOneWidget);
    });
  });
}

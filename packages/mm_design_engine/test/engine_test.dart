import 'dart:convert';
import 'dart:io';

import 'package:mm_design_engine/mm_design_engine.dart';
import 'package:test/test.dart';

const _zoneId = '40000000-0000-4000-8000-000000000001';

CreationDocument _doc({
  double width = 280,
  double height = 360,
  double margin = 10,
  List<DesignElement> elements = const [],
}) => CreationDocument(
  productId: '20000000-0000-4000-8000-000000000001',
  variantId: '30000000-0000-4000-8000-000000000001',
  zones: [
    ZoneDesign(
      zoneId: _zoneId,
      zoneCode: 'poitrine-centre',
      widthMm: width,
      heightMm: height,
      safeMarginMm: margin,
      elements: elements,
    ),
  ],
);

const _text = TextElement(
  id: 'txt-1',
  box: Box(x: 0.5, y: 0.5, w: 0.5, h: 0.1),
  text: 'Burkina Faso',
  fontFamily: 'Poppins',
  fontWeight: 700,
  fontSizeMm: 30,
);

Map<String, dynamic> _fixture(String name) =>
    jsonDecode(File('../creation_schema/fixtures/$name').readAsStringSync()) as Map<String, dynamic>;

void main() {
  group('Géométrie (Lot 07 §3 : mm exacts, sans déformation)', () {
    const f = ZoneFrame(280, 360, safeMarginMm: 10);

    test('conversion normalisé ↔ mm exacte sur chaque axe', () {
      final s = f.sizeMm(const Box(x: 0.5, y: 0.5, w: 0.5, h: 0.25));
      expect(s.width, 140);
      expect(s.height, 90);
      final b = f.boxFromMm(centerXMm: 140, centerYMm: 180, widthMm: 140, heightMm: 90);
      expect(b.w, 0.5);
      expect(b.h, 0.25);
    });

    test('image importée : proportions physiques conservées sur une zone non carrée', () {
      final b = f.fitAspect(2.0); // image deux fois plus large que haute
      final s = f.sizeMm(b);
      expect(s.width / s.height, closeTo(2.0, 1e-9));
      expect(f.boundsOfMm(b).within(f.safeAreaMm), isTrue);
    });

    test('rotation : coins et rectangle englobant', () {
      final b = f.boundsOfMm(const Box(x: 0.5, y: 0.5, w: 100 / 280, h: 100 / 360, rotation: 45));
      expect(b.width, closeTo(100 * 1.41421356, 1e-6));
      expect(b.height, closeTo(100 * 1.41421356, 1e-6));
    });

    test('angles ramenés dans ]-180, 180] et aimantés', () {
      expect(normalizeAngle(270), -90);
      expect(normalizeAngle(-190), 170);
      expect(snapAngle(88), 90);
      expect(snapAngle(80), 80);
      expect(snapAngle(-2), 0);
    });
  });

  group('Document et contrat partagé', () {
    test('lecture puis écriture du document d\'exemple : identique', () {
      final json = _fixture('valide-tshirt-avant.json');
      final doc = CreationDocument.fromJson(json);
      expect(doc.zones.single.elements.map((e) => e.type), [ElementType.image, ElementType.text, ElementType.shape]);
      expect(jsonDecode(jsonEncode(doc.toJson())), json);
    });

    test('le validateur Dart donne le même verdict que le JSON Schema (Ajv) sur tous les exemples', () {
      final dir = Directory('../creation_schema/fixtures');
      final files = dir.listSync().whereType<File>().where((f) => f.path.endsWith('.json')).toList();
      expect(files.length, greaterThanOrEqualTo(4));
      for (final f in files) {
        final name = f.uri.pathSegments.last;
        final issues = validateDocumentJson(jsonDecode(f.readAsStringSync()));
        expect(issues.isEmpty, name.startsWith('valide'), reason: '$name : $issues');
      }
    });

    test('messages précis : couleur invalide et propriété inconnue', () {
      expect(validateDocumentJson(_fixture('invalide-couleur.json')).single.toString(), contains('elements[0].color'));
      expect(validateDocumentJson(_fixture('invalide-champ-inconnu.json')).single.toString(), contains('prix'));
    });

    test('un document produit par le moteur est toujours valide', () {
      final editor = DesignEditor(_doc());
      editor.add(_zoneId, _text);
      editor.add(
        _zoneId,
        const ShapeElement(id: '', box: Box(x: 0.2, y: 0.2, w: 0.1, h: 0.1), shape: ShapeKind.ellipse),
      );
      expect(validateDocumentJson(jsonDecode(jsonEncode(editor.document.toJson()))), isEmpty);
    });
  });

  group('Migrations (Lot 07 §11)', () {
    test('document plus récent que l\'application : refus explicite', () {
      expect(
        () => migrateDocument(_fixture('invalide-version-future.json')),
        throwsA(isA<MigrationException>().having((e) => e.message, 'message', contains('mettez à jour'))),
      );
    });

    test('chaîne de migrations appliquée dans l\'ordre', () {
      Map<String, dynamic> v1to2(Map<String, dynamic> j) => {...j, 'schema_version': 2, 'ajout_v2': true};
      final out = migrateDocument({'schema_version': 1}, migrations: {1: v1to2}, target: 2);
      expect(out, {'schema_version': 2, 'ajout_v2': true});
      expect(
        () => migrateDocument({'schema_version': 1}, migrations: const {}, target: 2),
        throwsA(isA<MigrationException>()),
      );
    });
  });

  group('Éditeur (Lot 07 §4)', () {
    late DesignEditor editor;
    var n = 0;
    setUp(() {
      n = 0;
      editor = DesignEditor(_doc(), newId: (t) => '${t.name}-${++n}');
    });

    test('ajout, déplacement en mm, mise à l\'échelle proportionnelle, rotation aimantée', () {
      final id = editor.add(_zoneId, _text);
      editor.moveMm(_zoneId, id, 28, -36);
      var box = editor.element(_zoneId, id).box;
      expect(box.x, closeTo(0.6, 1e-12));
      expect(box.y, closeTo(0.4, 1e-12));
      final before = editor.document.zone(_zoneId)!.frame.sizeMm(box);
      editor.scale(_zoneId, id, 1.5);
      box = editor.element(_zoneId, id).box;
      final after = editor.document.zone(_zoneId)!.frame.sizeMm(box);
      expect(after.width / after.height, closeTo(before.width / before.height, 1e-12));
      editor.rotate(_zoneId, id, 46);
      expect(editor.element(_zoneId, id).box.rotation, 45);
    });

    test('mise à l\'échelle : la taille du texte et le contour suivent la boîte', () {
      final id = editor.add(_zoneId, _text);
      editor.scale(_zoneId, id, 2);
      expect((editor.element(_zoneId, id) as TextElement).fontSizeMm, 60);
      final s = editor.add(
        _zoneId,
        const ShapeElement(id: 's', box: Box(x: 0.5, y: 0.5, w: 0.2, h: 0.2), strokeWidthMm: 1.5),
      );
      editor.scale(_zoneId, s, 0.5);
      expect((editor.element(_zoneId, s) as ShapeElement).strokeWidthMm, 0.75);
    });

    test('geste : aperçus successifs, une seule étape d\'historique, refus si verrouillé', () {
      final id = editor.add(_zoneId, _text);
      final start = editor.element(_zoneId, id);
      for (final x in [0.52, 0.55, 0.6]) {
        editor.previewElement(_zoneId, start.copyWithBase(box: start.box.copyWith(x: x)));
      }
      editor.commitGesture();
      expect(editor.element(_zoneId, id).box.x, 0.6);
      editor.undo();
      expect(editor.element(_zoneId, id).box.x, 0.5);
      editor.toggleLock(_zoneId, id);
      expect(
        () => editor.previewElement(_zoneId, start.copyWithBase(box: start.box.copyWith(x: 0.7))),
        throwsA(isA<EditRefused>()),
      );
    });

    test('modèle : figer un élément, puis le rendre modifiable', () {
      final id = editor.add(_zoneId, _text);
      editor.setEditable(_zoneId, id, false);
      expect(editor.element(_zoneId, id).editable, isFalse);
      expect(() => editor.moveMm(_zoneId, id, 5, 0), throwsA(isA<EditRefused>()));
      expect(() => editor.delete(_zoneId, id), throwsA(isA<EditRefused>()));
      editor.setEditable(_zoneId, id, true);
      editor.moveMm(_zoneId, id, 5, 0);
      editor.undo();
      editor.undo();
      expect(editor.element(_zoneId, id).editable, isFalse);
    });

    test('duplication au-dessus de l\'original, décalée de 5 mm', () {
      final id = editor.add(_zoneId, _text);
      final copy = editor.duplicate(_zoneId, id);
      final zone = editor.document.zone(_zoneId)!;
      expect(zone.elements.map((e) => e.id), [id, copy]);
      expect(zone.frame.toMmX(zone.elements[1].box.x - zone.elements[0].box.x), closeTo(5, 1e-9));
    });

    test('calques : avant, arrière, premier plan, arrière-plan', () {
      final a = editor.add(_zoneId, _text);
      final b = editor.add(_zoneId, _text.copyWithBase(id: 'b'));
      final c = editor.add(_zoneId, _text.copyWithBase(id: 'c'));
      List<String> order() => editor.document.zone(_zoneId)!.elements.map((e) => e.id).toList();
      editor.sendToBack(_zoneId, c);
      expect(order(), [c, a, b]);
      editor.bringForward(_zoneId, c);
      expect(order(), [a, c, b]);
      editor.bringToFront(_zoneId, a);
      expect(order(), [c, b, a]);
    });

    test('annuler / rétablir, et une seule étape par geste', () {
      final id = editor.add(_zoneId, _text);
      for (var i = 1; i <= 10; i++) {
        editor.preview(
          (d) => d.withZone(
            d.zone(_zoneId)!.withElements([
              editor.element(_zoneId, id).copyWithBase(box: editor.element(_zoneId, id).box.copyWith(x: 0.5 + i / 100)),
            ]),
          ),
        );
      }
      editor.commitGesture();
      expect(editor.element(_zoneId, id).box.x, closeTo(0.6, 1e-12));
      expect(editor.undo(), isTrue);
      expect(editor.element(_zoneId, id).box.x, 0.5);
      expect(editor.undo(), isTrue);
      expect(editor.document.zone(_zoneId)!.elements, isEmpty);
      expect(editor.undo(), isFalse);
      expect(editor.redo(), isTrue);
      expect(editor.redo(), isTrue);
      expect(editor.element(_zoneId, id).box.x, closeTo(0.6, 1e-12));
    });

    test('un nouveau changement efface le « rétablir » ; historique limité', () {
      final small = DesignEditor(_doc(), historyLimit: 3, newId: (t) => '${t.name}-${++n}');
      final id = small.add(_zoneId, _text);
      for (var i = 0; i < 5; i++) {
        small.moveMm(_zoneId, id, 1, 0);
      }
      var undos = 0;
      while (small.undo()) {
        undos++;
      }
      expect(undos, 3);
      small.moveMm(_zoneId, id, 1, 0);
      expect(small.canRedo, isFalse);
    });

    test('éléments figés par un modèle et éléments verrouillés protégés', () {
      final fixed = editor.add(_zoneId, _text.copyWithBase(id: 'modele', editable: false));
      expect(() => editor.moveMm(_zoneId, fixed, 1, 1), throwsA(isA<EditRefused>()));
      expect(() => editor.delete(_zoneId, fixed), throwsA(isA<EditRefused>()));
      expect(() => editor.duplicate(_zoneId, fixed), throwsA(isA<EditRefused>()));
      final id = editor.add(_zoneId, _text);
      editor.toggleLock(_zoneId, id);
      expect(() => editor.scale(_zoneId, id, 2), throwsA(isA<EditRefused>()));
      editor.toggleVisible(_zoneId, id);
      expect(editor.element(_zoneId, id).visible, isFalse);
      editor.toggleLock(_zoneId, id);
      editor.delete(_zoneId, id);
      expect(editor.document.zone(_zoneId)!.elements.map((e) => e.id), [fixed]);
    });

    test('le document d\'origine n\'est jamais modifié (versions immuables)', () {
      final original = _doc();
      final e = DesignEditor(original);
      e.add(_zoneId, _text);
      expect(original.zone(_zoneId)!.elements, isEmpty);
    });
  });

  group('Contrôle de zone (Lot 07 §4, §9)', () {
    ZoneDesign zoneWith(List<DesignElement> elements) => _doc(elements: elements).zone(_zoneId)!;

    test('élément bien placé : aucun avertissement', () {
      expect(checkZone(zoneWith([_text])), isEmpty);
    });

    test('hors zone, débordement et marge de sécurité', () {
      final issues = checkZone(
        zoneWith([
          _text.copyWithBase(id: 'dehors', box: const Box(x: 2, y: 2, w: 0.1, h: 0.1)),
          _text.copyWithBase(id: 'deborde', box: const Box(x: 0.95, y: 0.5, w: 0.2, h: 0.1)),
          _text.copyWithBase(id: 'bord', box: const Box(x: 0.5, y: 0.5, w: 0.98, h: 0.1)),
          _text.copyWithBase(id: 'cache', box: const Box(x: 2, y: 2, w: 0.1, h: 0.1), visible: false),
        ]),
      );
      expect(
        {for (final i in issues) i.elementId: i.kind},
        {'dehors': IssueKind.outsideZone, 'deborde': IssueKind.overflowsZone, 'bord': IssueKind.outsideSafeArea},
      );
      expect(issues.firstWhere((i) => i.elementId == 'deborde').severity, IssueSeverity.error);
    });

    test('la rotation est prise en compte (un élément qui tient droit peut déborder tourné)', () {
      // 252 × 216 mm : tient droit dans 280 × 360 mm ; tourné de 45°, il fait ≈ 331 mm de large.
      final droit = _text.copyWithBase(box: const Box(x: 0.5, y: 0.5, w: 0.9, h: 0.6));
      expect(
        checkZone(
          zoneWith([droit]).withElements([droit]),
          minDpi: null,
        ).where((i) => i.kind == IssueKind.overflowsZone),
        isEmpty,
      );
      final tourne = droit.copyWithBase(box: droit.box.copyWith(rotation: 45));
      expect(checkZone(zoneWith([tourne])).single.kind, IssueKind.overflowsZone);
    });

    test('résolution : aucun contrôle sans seuil de l\'atelier ; avertissement sous le seuil fourni', () {
      const assetId = '50000000-0000-4000-8000-000000000001';
      const img = ImageElement(
        id: 'img',
        box: Box(x: 0.5, y: 0.5, w: 254 / 280, h: 254 / 360),
        assetId: assetId,
      );
      final zone = zoneWith([img]).withElements([img]);
      const asset = (widthPx: 1500, heightPx: 1500); // 254 mm = 10 pouces → 150 ppp
      expect(effectiveDpi(img, zone.frame, asset), closeTo(150, 1e-9));
      final noThreshold = checkZone(zone, assets: {assetId: asset});
      expect(noThreshold.where((i) => i.kind == IssueKind.lowResolution), isEmpty);
      final withThreshold = checkZone(zone, minDpi: 200, assets: {assetId: asset});
      expect(withThreshold.where((i) => i.kind == IssueKind.lowResolution).single.message, contains('150 ppp'));
    });

    test('métriques : rectangle englobant rogné à la zone, couleurs, comptes', () {
      final m = zoneMetrics(
        zoneWith([
          _text,
          const ShapeElement(
            id: 's',
            box: Box(x: 0.5, y: 0.25, w: 0.5, h: 0.5),
            fill: '#FF7A00',
            stroke: '#111827',
            strokeWidthMm: 1,
          ),
          _text.copyWithBase(id: 'deborde', box: const Box(x: 1, y: 0.5, w: 0.2, h: 0.1)),
        ]),
      );
      expect(m.elementCount, 3);
      expect(m.colors, {'#111827', '#FF7A00'});
      expect(m.countsByType[ElementType.text], 2);
      expect(m.bboxMm!.right, 280);
      expect(m.bboxMm!.top, 0);
    });
  });

  group('Guides (Lot 07 §4)', () {
    const f = ZoneFrame(280, 360, safeMarginMm: 10);

    test('aimantation sur les axes centraux à 2 mm près', () {
      // Centre à 141,4 mm et 178,9 mm : recalé sur 140 et 180.
      final r = snapBox(Box(x: 141.4 / 280, y: 178.9 / 360, w: 0.2, h: 0.1), f);
      expect(f.toMmX(r.box.x), closeTo(140, 1e-9));
      expect(f.toMmY(r.box.y), closeTo(180, 1e-9));
      expect(r.guides, {Guide.centerVertical, Guide.centerHorizontal});
    });

    test('aimantation sur les bords de la zone sûre, rotation comprise', () {
      // Boîte 56 × 36 mm tournée de 90° : 36 mm de large ; bord gauche à 11 mm → 10 mm.
      final r = snapBox(Box(x: 29 / 280, y: 0.3, w: 0.2, h: 0.1, rotation: 90), f);
      expect(f.boundsOfMm(r.box).left, closeTo(10, 1e-9));
      expect(r.guides, {Guide.safeLeft});
    });

    test('loin des repères : boîte inchangée, aucun repère', () {
      const box = Box(x: 0.3, y: 0.3, w: 0.2, h: 0.1);
      final r = snapBox(box, f);
      expect(r.box, box);
      expect(r.guides, isEmpty);
    });
  });
}

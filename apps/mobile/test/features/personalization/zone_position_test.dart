import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:burkibuy/features/personalization/data/models_3d.dart';
import 'package:burkibuy/features/personalization/data/zones_repository.dart';
import 'package:burkibuy/features/personalization/presentation/preview/model_texture.dart';
import 'package:burkibuy/features/personalization/presentation/zone_position_editor.dart';

final _catalog = Model3dCatalog.fromJson(
  jsonDecode(File('assets/models_3d/models_3d.json').readAsStringSync()) as Map<String, dynamic>,
);

void main() {
  final tshirt = _catalog.byKey('tshirt')!;
  final mug = _catalog.byKey('mug')!;

  group('position enregistrée (preview_box)', () {
    test('taille à l’échelle de la face, zone gardée sur la face', () {
      final face = tshirt.faceFor(SupportFace.front); // 720 × 720 mm
      final b = boxAt(face, 360, 144, const Offset(0.5, 0.8));
      expect(b.w, 0.5);
      expect(b.h, 0.2);
      expect((b.x, b.y), (0.25, 0.7));
      final edge = boxAt(face, 360, 144, const Offset(0.05, 0.99));
      expect(edge.x, 0, reason: 'pas de débordement à gauche');
      expect(edge.y + edge.h, closeTo(1, 1e-9), reason: 'pas de débordement en bas');
    });

    test('tour complet (mug) : la zone peut passer le bord', () {
      final b = boxAt(mug.faceFor(SupportFace.front), 90, 70, const Offset(0.02, 0.5));
      expect(centerOf(b).dx, closeTo(0.02 + 0, 0.2));
    });

    test('l’aperçu 3D utilise la position enregistrée', () {
      final box = boxAt(tshirt.faceFor(SupportFace.front), 360, 144, const Offset(0.5, 0.8));
      final zone = PersonalizationZone(
        productId: 'p',
        code: 'avant-bas',
        name: 'Avant bas',
        face: SupportFace.front,
        widthMm: 360,
        heightMm: 144,
        previewBox: box,
      );
      final size = textureSizeFor(tshirt, maxWidth: 2048);
      final p = placeZone(tshirt, zone, size);
      expect(p.rect.center.dy / p.face.height, closeTo(0.8, 0.001));
      expect(zone.toRow()['preview_box'], {'x': box.x, 'y': box.y, 'w': box.w, 'h': box.h});
    });
  });

  testWidgets('éditeur : curseurs, glisser au doigt, retour à la position par défaut', (tester) async {
    PreviewBox? value;
    Widget build() => MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) => SingleChildScrollView(
            child: ZonePositionEditor(
              model: tshirt,
              face: SupportFace.front,
              widthMm: 360,
              heightMm: 144,
              value: value,
              onChanged: (b) => setState(() => value = b),
            ),
          ),
        ),
      ),
    );
    await tester.pumpWidget(build());
    expect(find.textContaining('Face avant'), findsOneWidget);
    final defaultButton = find.text('Position par défaut du modèle');
    expect(
      tester.widget<TextButton>(find.ancestor(of: defaultButton, matching: find.byType(TextButton))).onPressed,
      isNull,
    );

    await tester.drag(find.byType(Slider).last, const Offset(400, 0));
    await tester.pump();
    expect(value, isNotNull);
    expect(value!.y + value!.h, closeTo(1, 1e-9), reason: 'vertical au maximum : zone en bas de la face');

    final face = find.byKey(const Key('zone-position-face'));
    await tester.tapAt(tester.getTopLeft(face) + const Offset(5, 5));
    await tester.pump();
    expect((value!.x, value!.y), (0, 0), reason: 'zone ramenée dans la face');

    await tester.tap(defaultButton);
    await tester.pump();
    expect(value, isNull);
  });

  testWidgets('sans modèle 3D : explication, rien à régler', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ZonePositionEditor(
            model: null,
            face: SupportFace.front,
            widthMm: 100,
            heightMm: 100,
            value: null,
            onChanged: (_) {},
          ),
        ),
      ),
    );
    expect(find.textContaining('Choisissez d\'abord un modèle 3D'), findsOneWidget);
    expect(find.byType(Slider), findsNothing);
  });
}

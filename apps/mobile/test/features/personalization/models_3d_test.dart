import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mm_design_engine/mm_design_engine.dart' as engine;
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/core/supabase/providers.dart';
import 'package:burkibuy/features/catalog/data/catalog_repository.dart';

import 'glb_inspection_test.dart' show makeGlb, validGltf;

import 'package:burkibuy/features/personalization/data/models_3d.dart';
import 'package:burkibuy/features/personalization/data/zones_repository.dart';
import 'package:burkibuy/features/personalization/presentation/admin_zones_page.dart';
import 'package:burkibuy/features/personalization/presentation/editor/design_editor_controller.dart';
import 'package:burkibuy/features/personalization/presentation/editor/preview_page.dart';
import 'package:burkibuy/features/personalization/presentation/preview/model_3d_providers.dart';
import 'package:burkibuy/features/personalization/presentation/preview/model_texture.dart';

class _Repo extends Mock implements Product3dRepository {}

Map<String, dynamic> _json() =>
    jsonDecode(File('assets/models_3d/models_3d.json').readAsStringSync()) as Map<String, dynamic>;
final _catalog = Model3dCatalog.fromJson(_json());

/// Partie JSON d'un fichier GLB (en-tête 12 octets, puis bloc JSON).
Map<String, dynamic> _gltfJson(String path) {
  final bytes = File(path).readAsBytesSync();
  final data = ByteData.sublistView(bytes);
  expect(data.getUint32(0, Endian.little), 0x46546C67, reason: '$path : signature glTF');
  final length = data.getUint32(12, Endian.little);
  return jsonDecode(utf8.decode(bytes.sublist(20, 20 + length))) as Map<String, dynamic>;
}

PersonalizationZone _zone(
  SupportFace face, {
  double w = 100,
  double h = 50,
  ({double x, double y, double w, double h})? box,
}) => PersonalizationZone(
  id: 'z-${face.name}',
  productId: 'p1',
  code: face.name,
  name: face.label,
  face: face,
  widthMm: w,
  heightMm: h,
  status: ZoneStatus.active,
  previewBox: box,
);

void main() {
  group('modèles provisoires embarqués', () {
    test('description identique à celle de packages/creation_schema', () {
      expect(
        File('assets/models_3d/models_3d.json').readAsStringSync(),
        File('../../packages/creation_schema/models_3d.json').readAsStringSync(),
      );
    });

    test('mêmes modèles que la liste acceptée par la base', () {
      final sql = File('../../supabase/migrations/20261214210000_modeles_3d.sql').readAsStringSync();
      final list = RegExp(r'model_key in \(([^)]*)\)').firstMatch(sql)!.group(1)!;
      final keys = RegExp(r"'([a-z-]+)'").allMatches(list).map((m) => m.group(1)).toList();
      expect(keys, _catalog.models.map((m) => m.key).toList());
    });

    test('chaque modèle : fichier GLB, matériau « impression », faces valides, provisoire', () {
      expect(_catalog.models, hasLength(5));
      for (final m in _catalog.models) {
        expect(m.provisional, isTrue, reason: m.key);
        final gltf = _gltfJson('assets/models_3d/${m.file}');
        final materials = [for (final mat in (gltf['materials'] as List<dynamic>)) (mat as Map)['name']];
        expect(materials, contains('impression'), reason: m.key);
        expect(m.faces, contains(m.defaultFace), reason: m.key);
        for (final f in m.faces.values) {
          expect(f.uv.left >= 0 && f.uv.top >= 0 && f.uv.right <= 1 && f.uv.bottom <= 1, isTrue, reason: m.key);
          expect(f.mm.width > 0 && f.mm.height > 0, isTrue);
          // Pixels carrés : le rapport largeur/hauteur de la face est celui des millimètres.
          final px = Size(f.uv.width * m.textureSize.width, f.uv.height * m.textureSize.height);
          expect((px.width / px.height) / (f.mm.width / f.mm.height), closeTo(1, 0.02), reason: m.key);
        }
      }
    });
  });

  group('placement des zones', () {
    final mug = _catalog.byKey('mug')!;
    final tshirt = _catalog.byKey('tshirt')!;
    final coque = _catalog.byKey('coque')!;

    test('mug : zone avant à l’échelle, centrée en face de l’anse, dessinée aussi de l’autre côté', () {
      final size = textureSizeFor(mug);
      final p = placeZone(mug, _zone(SupportFace.front, w: 90, h: 70), size);
      expect(p.pxPerMm, closeTo(size.width / 258, 0.01));
      expect(p.rect.width, closeTo(90 * p.pxPerMm, 0.01));
      expect(p.rect.center.dx, closeTo(size.width / 2, 0.5));
      expect(p.copies, [-size.width, 0, size.width]);
    });

    test('tee-shirt : le dos va dans la moitié droite de la texture', () {
      final size = textureSizeFor(tshirt, maxWidth: 2048);
      final p = placeZone(tshirt, _zone(SupportFace.back, w: 300, h: 400), size);
      expect(p.face.left, size.width / 2);
      expect(p.rect.left, greaterThan(size.width / 2));
      expect(p.copies, [0]);
    });

    test('position d’aperçu de la zone prioritaire sur le centre par défaut', () {
      final size = textureSizeFor(tshirt, maxWidth: 2048);
      final p = placeZone(tshirt, _zone(SupportFace.front, box: (x: 0.6, y: 0.2, w: 0.2, h: 0.1)), size);
      expect(p.rect.center.dx / p.face.width, closeTo(0.7, 0.001));
      expect(p.rect.center.dy / p.face.height, closeTo(0.25, 0.001));
    });

    test('face absente du modèle : face principale (coque : dos)', () {
      final size = textureSizeFor(coque);
      final p = placeZone(coque, _zone(SupportFace.front, w: 60, h: 120), size);
      expect(p.face, Offset.zero & size);
    });
  });

  test('texture : couleur de la variante partout, création dans sa zone', () async {
    final mug = _catalog.byKey('mug')!;
    final zone = _zone(SupportFace.front, w: 80, h: 60);
    const design = engine.ZoneDesign(
      zoneId: 'z-front',
      zoneCode: 'front',
      widthMm: 80,
      heightMm: 60,
      elements: [engine.ShapeElement(id: 's', box: engine.Box(x: 0.5, y: 0.5, w: 1, h: 1), fill: '#FF0000')],
    );
    final png = await composeTexture(
      model: mug,
      zones: [(zone: zone, design: design)],
      support: const Color(0xFF1E3A8A),
    );
    final codec = await ui.instantiateImageCodec(png);
    final image = (await codec.getNextFrame()).image;
    final size = textureSizeFor(mug);
    expect((image.width, image.height), (size.width.toInt(), size.height.toInt()));
    final pixels = (await image.toByteData())!;
    int rgbAt(Offset o) {
      final i = (o.dy.toInt() * image.width + o.dx.toInt()) * 4;
      return (pixels.getUint8(i) << 16) | (pixels.getUint8(i + 1) << 8) | pixels.getUint8(i + 2);
    }

    final p = placeZone(mug, zone, size);
    expect(rgbAt(p.rect.center), 0xFF0000, reason: 'création au centre de la zone');
    expect(rgbAt(const Offset(2, 2)), 0x1E3A8A, reason: 'couleur de la variante hors zone');
  });

  group('écrans', () {
    late _Repo repo;
    setUpAll(() => registerFallbackValue(Uint8List(0)));
    setUp(() {
      repo = _Repo();
      when(() => repo.setModel(any(), any(), previousPath: any(named: 'previousPath'))).thenAnswer((_) async {});
      when(() => repo.publicUrl(any())).thenAnswer((i) => 'https://stockage.test/${i.positionalArguments.first}');
    });

    List<Override> overrides({
      required void Function(Uint8List? texture, ValueChanged<Object> onError) onView,
      PickedGlb? picked,
    }) => [
      glbPickerProvider.overrideWithValue(() async => picked),
      product3dRepositoryProvider.overrideWithValue(repo),
      model3dCatalogProvider.overrideWith((ref) async => _catalog),
      model3dViewBuilderProvider.overrideWithValue(({required src, required texture, required onError}) {
        onView(texture, onError);
        return Center(child: Text('vue 3D $src'));
      }),
      myPermissionsProvider.overrideWith((ref) async => {'zones.manage'}),
    ];

    DesignEditorController controller() => DesignEditorController(
      productId: 'p1',
      variantId: 'v1',
      zones: [EditorZone(zone: _zone(SupportFace.front, w: 280, h: 360))],
    );

    testWidgets('article avec modèle : vue 3D, modèle provisoire signalé, texture posée, retour 2D possible', (
      tester,
    ) async {
      when(() => repo.model('p1')).thenAnswer((_) async => const ProductModel3dRow(key: 'tshirt'));
      Uint8List? texture;
      await tester.pumpWidget(
        ProviderScope(
          overrides: overrides(onView: (t, _) => texture = t),
          child: MaterialApp(
            home: PreviewPage(controller: controller(), supportHex: '#1E3A8A'),
          ),
        ),
      );
      await tester.runAsync(() async {
        for (var i = 0; i < 20 && texture == null; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
        }
      });
      expect(find.text('vue 3D assets/models_3d/tshirt.glb'), findsOneWidget);
      expect(find.textContaining('Modèle 3D provisoire'), findsOneWidget);
      expect(texture, isNotNull, reason: 'texture de la création préparée');

      await tester.tap(find.text('Zones à plat (2D)'));
      await tester.pumpAndSettle();
      expect(find.text('Zone imprimable : 28 cm × 36 cm'), findsOneWidget);
    });

    testWidgets('3D impossible sur le téléphone : aperçu 2D avec explication', (tester) async {
      when(() => repo.model('p1')).thenAnswer((_) async => const ProductModel3dRow(key: 'mug'));
      ValueChanged<Object>? fail;
      await tester.pumpWidget(
        ProviderScope(
          overrides: overrides(onView: (_, onError) => fail = onError),
          child: MaterialApp(home: PreviewPage(controller: controller())),
        ),
      );
      await tester.pumpAndSettle();
      fail!(StateError('WebView'));
      await tester.pumpAndSettle();
      expect(find.textContaining('n\'a pas pu s\'afficher'), findsOneWidget);
      expect(find.text('Vue 3D'), findsNothing);
    });

    testWidgets('article sans modèle : aperçu 2D', (tester) async {
      when(() => repo.model('p1')).thenAnswer((_) async => null);
      await tester.pumpWidget(
        ProviderScope(
          overrides: overrides(onView: (_, _) => fail('pas de vue 3D')),
          child: MaterialApp(home: PreviewPage(controller: controller())),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('pas encore de modèle 3D'), findsOneWidget);
    });

    testWidgets('admin : choix du modèle 3D d’un produit', (tester) async {
      when(() => repo.model('p1')).thenAnswer((_) async => null);
      await tester.pumpWidget(
        ProviderScope(
          overrides: overrides(onView: (_, _) {}),
          child: const MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(child: Model3dTile(productId: 'p1')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Aucun (aperçu 2D)'), findsOneWidget);
      await tester.tap(find.text('Aucun (aperçu 2D)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mug (provisoire)').last);
      await tester.pumpAndSettle();
      verify(() => repo.setModel('p1', 'mug')).called(1);
    });

    testWidgets('modèle de l’atelier : fichier du stockage, faces décrites par le fichier, non provisoire', (
      tester,
    ) async {
      const layout = {
        'default_face': 'front',
        'texture': [1024, 512],
        'faces': {
          'front': {
            'uv': [0, 0, 0.5, 1],
            'mm': [520, 700],
            'center': [0.5, 0.35],
          },
        },
      };
      when(() => repo.model('p1')).thenAnswer(
        (_) async => const ProductModel3dRow(
          key: 'tshirt',
          storagePath: 'p1/a.glb',
          fileName: 'tshirt-atelier.glb',
          fileSize: 834512,
          layout: layout,
          credit: {'title': 'T Shirt', 'author': 'funlab117', 'license': 'CC-BY-4.0'},
        ),
      );
      Uint8List? texture;
      await tester.pumpWidget(
        ProviderScope(
          overrides: overrides(onView: (t, _) => texture = t),
          child: MaterialApp(home: PreviewPage(controller: controller())),
        ),
      );
      await tester.runAsync(() async {
        for (var i = 0; i < 20 && texture == null; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
        }
      });
      expect(find.text('vue 3D https://stockage.test/p1/a.glb'), findsOneWidget);
      expect(find.textContaining('Modèle 3D provisoire'), findsNothing);
      expect(
        find.text('Modèle 3D : « T Shirt » — funlab117 — licence CC-BY-4.0, modifié par BurkiBuy.'),
        findsOneWidget,
      );
      final codec = await tester.runAsync(() => ui.instantiateImageCodec(texture!));
      final frame = await tester.runAsync(() => codec!.getNextFrame());
      expect(frame!.image.width, 1024, reason: 'taille de texture décrite par le fichier');
    });

    testWidgets('admin : modèle de l’atelier en place, remplacé par un modèle provisoire', (tester) async {
      when(() => repo.model('p1')).thenAnswer(
        (_) async => const ProductModel3dRow(
          key: 'tshirt',
          storagePath: 'p1/a.glb',
          fileName: 'tshirt-atelier.glb',
          fileSize: 834512,
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: overrides(onView: (_, _) {}),
          child: const MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(child: Model3dTile(productId: 'p1')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Modèle de l\'atelier : tshirt-atelier.glb'), findsOneWidget);
      expect(find.textContaining('0,8 Mo'), findsOneWidget);
      await tester.tap(find.text('Modèle de l\'atelier : tshirt-atelier.glb'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mug (provisoire)').last);
      await tester.pumpAndSettle();
      verify(() => repo.setModel('p1', 'mug', previousPath: 'p1/a.glb')).called(1);
    });

    testWidgets('admin : dépôt du modèle de l’atelier depuis le téléphone, contrôlé avant envoi', (tester) async {
      when(() => repo.model('p1')).thenAnswer((_) async => const ProductModel3dRow(key: 'tshirt'));
      when(
        () => repo.upload(
          productId: any(named: 'productId'),
          key: any(named: 'key'),
          bytes: any(named: 'bytes'),
          fileName: any(named: 'fileName'),
          fileId: any(named: 'fileId'),
          layout: any(named: 'layout'),
          previousPath: any(named: 'previousPath'),
        ),
      ).thenAnswer((_) async {});
      final bytes = makeGlb(validGltf(triangles: 1500));
      await tester.pumpWidget(
        ProviderScope(
          overrides: overrides(
            onView: (_, _) {},
            picked: (name: 'tshirt-atelier.glb', size: bytes.length, bytes: bytes),
          ),
          child: const MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(child: Model3dTile(productId: 'p1')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Déposer le modèle de l\'atelier'));
      await tester.pumpAndSettle();
      expect(find.textContaining('1500 triangles'), findsOneWidget);
      expect(find.textContaining('ne décrit pas ses faces'), findsOneWidget);
      await tester.tap(find.text('Enregistrer ce modèle'));
      await tester.pumpAndSettle();
      final call = verify(
        () => repo.upload(
          productId: 'p1',
          key: 'tshirt',
          bytes: captureAny(named: 'bytes'),
          fileName: 'tshirt-atelier.glb',
          fileId: captureAny(named: 'fileId'),
          layout: null,
          previousPath: null,
        ),
      )..called(1);
      expect(call.captured.first, bytes);
      expect(find.textContaining('Modèle de l\'atelier enregistré'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('admin : fichier refusé au contrôle, rien n’est envoyé', (tester) async {
      when(() => repo.model('p1')).thenAnswer((_) async => null);
      final bytes = makeGlb({
        ...validGltf(),
        'materials': [
          {'name': 'tissu'},
        ],
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: overrides(onView: (_, _) {}, picked: (name: 'mauvais.glb', size: bytes.length, bytes: bytes)),
          child: const MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(child: Model3dTile(productId: 'p1')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Déposer le modèle de l\'atelier'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Aucun matériau nommé'), findsOneWidget);
      expect(find.text('Enregistrer ce modèle'), findsNothing);
      expect(find.text('Fermer'), findsOneWidget);
    });

    testWidgets('admin : enregistrement refusé, la liste revient au modèle enregistré', (tester) async {
      when(() => repo.model('p1')).thenAnswer((_) async => null);
      when(() => repo.setModel('p1', 'tshirt'))
          .thenThrow(const CatalogFailure('Vous n\'avez pas la permission d\'effectuer cette action.'));
      await tester.pumpWidget(
        ProviderScope(
          overrides: overrides(onView: (_, _) {}),
          child: const MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(child: Model3dTile(productId: 'p1')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Aucun (aperçu 2D)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tee-shirt (provisoire)').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('permission'), findsOneWidget);
      expect(find.text('Aucun (aperçu 2D)'), findsOneWidget);
      expect(find.text('Tee-shirt (provisoire)'), findsNothing);
      await tester.pump(const Duration(seconds: 5));
    });
  });
}

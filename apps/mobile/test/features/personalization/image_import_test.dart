import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mm_design_engine/mm_design_engine.dart' as engine;
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/design_system/components/mm_toast.dart';
import 'package:burkibuy/design_system/theme.dart';
import 'package:burkibuy/features/personalization/data/image_preparer.dart';
import 'package:burkibuy/features/personalization/data/imports_repository.dart';
import 'package:burkibuy/features/personalization/data/zones_repository.dart';
import 'package:burkibuy/features/personalization/domain/image_import_rules.dart';
import 'package:burkibuy/features/personalization/presentation/admin_zones_page.dart';
import 'package:burkibuy/features/personalization/presentation/editor/design_canvas.dart';
import 'package:burkibuy/features/personalization/presentation/editor/design_editor_controller.dart';
import 'package:burkibuy/features/personalization/presentation/editor/design_editor_page.dart';
import 'package:burkibuy/features/personalization/presentation/editor/image_import.dart';

import 'creation_fakes.dart';

class _MockZones extends Mock implements ZonesRepository {}

const _frontId = '40000000-0000-4000-8000-000000000001';
const _backId = '40000000-0000-4000-8000-000000000002';

const _front = PersonalizationZone(
  id: _frontId,
  productId: 'p1',
  code: 'poitrine',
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

Uint8List _png(int w, int h, {bool alpha = false}) =>
    img.encodePng(img.Image(width: w, height: h, numChannels: alpha ? 4 : 3)..clear(img.ColorRgb8(255, 122, 0)));

Uint8List _jpg(int w, int h) => img.encodeJpg(img.Image(width: w, height: h)..clear(img.ColorRgb8(16, 185, 129)));

String _uuid(int n) => '50000000-0000-4000-8000-${n.toString().padLeft(12, '0')}';

class _FakeImporter implements ImageImporter {
  _FakeImporter(this.preview);
  final ui.Image preview;
  Object? prepareError;
  bool? rights;
  int uploads = 0;

  @override
  Future<Uint8List?> pick(ImageSource source) async => Uint8List.fromList(const [1, 2, 3]);

  @override
  Future<PreparedImage> prepare(Uint8List bytes) async {
    if (prepareError != null) throw prepareError!;
    return PreparedImage(
      bytes: bytes,
      mime: 'image/png',
      widthPx: 1200,
      heightPx: 600,
      sha256: sha256.convert(bytes).toString(),
      previewBytes: bytes,
      previewMime: 'image/png',
      preview: preview,
      converted: true,
    );
  }

  @override
  Future<ImportedAsset> upload(PreparedImage image, {required bool rightsConfirmed}) async {
    rights = rightsConfirmed;
    uploads++;
    return ImportedAsset(
      id: _uuid(uploads),
      widthPx: image.widthPx,
      heightPx: image.heightPx,
      mime: image.mime,
      previewPath: 'x/${_uuid(uploads)}/apercu.png',
    );
  }
}

DesignEditorController _controller() => DesignEditorController(
  productId: '20000000-0000-4000-8000-000000000001',
  variantId: '30000000-0000-4000-8000-000000000001',
  zones: const [
    EditorZone(zone: _front),
    EditorZone(zone: _back),
  ],
);

void main() {
  group('Règles M14', () {
    test('format réel d\'après les premiers octets', () {
      expect(detectFormat(_png(2, 2)), SourceFormat.png);
      expect(detectFormat(_jpg(2, 2)), SourceFormat.jpeg);
      expect(
        detectFormat(Uint8List.fromList([...'RIFF'.codeUnits, 0, 0, 0, 0, ...'WEBPVP8 '.codeUnits])),
        SourceFormat.webp,
      );
      expect(detectFormat(Uint8List.fromList([0, 0, 0, 24, ...'ftypheic'.codeUnits, 0, 0, 0, 0])), SourceFormat.heic);
      expect(detectFormat(Uint8List.fromList('GIF89a......'.codeUnits)), isNull);
      expect(detectFormat(Uint8List.fromList('<svg xmlns="http://www.w3.org/2000/svg">'.codeUnits)), isNull);
      expect(detectFormat(Uint8List.fromList('%PDF-1.7'.codeUnits)), isNull);
    });

    test('identifiant d\'asset : UUID v4', () {
      expect(newAssetId(), matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));
    });

    testWidgets('PNG conforme : original envoyé tel quel, copie allégée PNG, empreinte', (tester) async {
      final source = _png(2000, 1000, alpha: true);
      final p = (await tester.runAsync(() => prepareImage(source)))!;
      expect(p.bytes, same(source));
      expect(p.mime, 'image/png');
      expect((p.widthPx, p.heightPx), (2000, 1000));
      expect(p.sha256, sha256.convert(source).toString());
      expect(p.previewMime, 'image/png');
      expect((p.preview.width, p.preview.height), (1600, 800));
      expect(p.converted || p.reduced, isFalse);
    });

    testWidgets('JPEG : copie allégée en JPEG', (tester) async {
      final p = (await tester.runAsync(() => prepareImage(_jpg(600, 400))))!;
      expect(p.mime, 'image/jpeg');
      expect(p.previewMime, 'image/jpeg');
      expect(detectFormat(p.previewBytes), SourceFormat.jpeg);
      expect((p.preview.width, p.preview.height), (600, 400));
    });

    testWidgets('plus de 8 000 px : réduit à 8 000 px avant l\'envoi', (tester) async {
      final p = (await tester.runAsync(() => prepareImage(_png(8100, 405))))!;
      expect(p.reduced, isTrue);
      expect((p.widthPx, p.heightPx), (8000, 400));
      expect(detectFormat(p.bytes), SourceFormat.png);
    });

    testWidgets('refus : trop petite, format non accepté, trop lourde', (tester) async {
      Future<String?> failure(Uint8List b) => tester.runAsync<String?>(() async {
        try {
          await prepareImage(b);
          return null;
        } on ImportFailure catch (e) {
          return e.message;
        }
      });
      expect(await failure(_jpg(299, 600)), contains('300 pixels au minimum'));
      expect(await failure(Uint8List.fromList('GIF89a......'.codeUnits)), contains('JPEG, PNG ou WebP'));
      final heavy = Uint8List(ImportRules.maxBytes + 1)..setAll(0, const [0xFF, 0xD8, 0xFF]);
      expect(await failure(heavy), contains('15 Mo au maximum'));
    });
  });

  group('Images dans l\'éditeur', () {
    test('ajout aux proportions de l\'original ; 10 images au plus par création ; zone sans image', () {
      final c = _controller()..addImage(assetId: _uuid(1), widthPx: 3000, heightPx: 1500);
      final s = c.frame.sizeMm(c.selected!.box);
      expect(s.width / s.height, closeTo(2, 1e-9));
      for (var i = 2; i <= 10; i++) {
        c.addImage(assetId: _uuid(i), widthPx: 1000, heightPx: 1000);
      }
      expect(c.imageCount, 10);
      expect(() => c.addImage(assetId: _uuid(11), widthPx: 500, heightPx: 500), throwsA(isA<engine.EditRefused>()));
      c.selectZone(_backId);
      expect(c.checkCanAddImage, throwsA(isA<engine.EditRefused>()));
    });

    test('recadrage : largeur gardée, hauteur aux proportions de la partie gardée', () {
      final c = _controller()..addImage(assetId: _uuid(1), widthPx: 3000, heightPx: 1500);
      final before = c.frame.sizeMm(c.selected!.box);
      c.setCrop(const engine.CropRect(x: 0.25, y: 0, w: 0.5, h: 1)); // 1500 × 1500 px gardés
      final after = c.frame.sizeMm(c.selected!.box);
      expect(after.width, closeTo(before.width, 1e-9));
      expect(after.height, closeTo(after.width, 1e-6));
      expect((c.selected! as engine.ImageElement).crop.x, 0.25);
      expect(engine.validateDocumentJson(c.editor.document.toJson()), isEmpty);
    });
  });

  group('Import depuis l\'atelier', () {
    late _MockZones zones;
    late _FakeImporter importer;

    setUp(() => zones = _MockZones());
    tearDown(MmToast.hide);

    Future<void> pump(WidgetTester tester) async {
      when(() => zones.activeZonesFor('p1', 'v1')).thenAnswer((_) async => const [_front]);
      final preview = (await tester.runAsync(() => createTestImage(width: 400, height: 200)))!;
      importer = _FakeImporter(preview);
      await tester.binding.setSurfaceSize(const Size(360, 780));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            zonesRepositoryProvider.overrideWithValue(zones),
            imageImporterProvider.overrideWithValue(importer),
            ...creationOverrides(tempStore(), FakeCreationsRepository()),
          ],
          child: MaterialApp(
            theme: MmTheme.light(),
            home: const DesignEditorPage(productId: 'p1', variantId: 'v1'),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    DesignEditorController controllerOf(WidgetTester tester) =>
        tester.widget<DesignCanvas>(find.byType(DesignCanvas)).controller;

    testWidgets('case des droits obligatoire, puis import ajouté et sélectionné', (tester) async {
      await pump(tester);
      await tester.tap(find.text('Image'));
      await tester.pumpAndSettle();
      expect(find.text('Importer une image'), findsOneWidget);
      expect(find.textContaining('encore 10 possibles'), findsOneWidget);
      await tester.tap(find.text('Galerie'));
      await tester.pumpAndSettle();
      expect(importer.uploads, 0, reason: 'Bouton inactif tant que la case n\'est pas cochée');

      await tester.tap(find.byKey(const Key('rights-checkbox')));
      await tester.pump();
      await tester.tap(find.text('Galerie'));
      await settleIo(
        tester,
        until: () => importer.uploads == 1 && find.byKey(const Key('import-busy')).evaluate().isEmpty,
      );
      await tester.pumpAndSettle();
      expect(importer.uploads, 1);
      expect(importer.rights, isTrue);
      final c = controllerOf(tester);
      final e = c.selected! as engine.ImageElement;
      expect(e.assetId, _uuid(1));
      expect(c.imageOf(_uuid(1)), isNotNull);
      expect(find.textContaining('photo HEIC convertie en JPEG'), findsOneWidget);
      expect(find.byTooltip('Recadrer'), findsOneWidget);
    });

    testWidgets('refus de préparation : message clair, rien n\'est ajouté ni envoyé', (tester) async {
      await pump(tester);
      importer.prepareError = const ImportFailure('Image trop petite (200 × 200 px) : 300 pixels au minimum.');
      await tester.tap(find.text('Image'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('rights-checkbox')));
      await tester.pump();
      await tester.tap(find.text('Galerie'));
      await tester.pumpAndSettle();
      expect(find.textContaining('300 pixels au minimum'), findsOneWidget);
      expect(importer.uploads, 0);
      expect(controllerOf(tester).zone.elements, isEmpty);
      expect(find.byKey(const Key('import-busy')), findsNothing);
    });

    testWidgets('recadrer en carré depuis l\'atelier', (tester) async {
      await pump(tester);
      final c = controllerOf(tester)
        ..addImage(assetId: _uuid(7), widthPx: 1200, heightPx: 600, preview: importer.preview);
      await tester.pump();
      await tester.tap(find.byTooltip('Recadrer'));
      await tester.pumpAndSettle();
      expect(find.text('Recadrer l\'image'), findsOneWidget);
      await tester.tap(find.text('Carré'));
      await tester.pump();
      expect(find.text('Partie gardée : 600 × 600 px'), findsOneWidget);
      await tester.tap(find.text('Appliquer'));
      await tester.pumpAndSettle();
      final crop = (c.selected! as engine.ImageElement).crop;
      expect(crop.w, closeTo(0.5, 1e-9));
      expect(crop.h, 1);
      final s = c.frame.sizeMm(c.selected!.box);
      expect(s.width, closeTo(s.height, 1e-6));
    });
  });
}

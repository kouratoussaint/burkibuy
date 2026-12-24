import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mm_design_engine/mm_design_engine.dart' as engine;
import 'package:burkibuy/features/personalization/presentation/editor/element_painting.dart';

/// Rendu de référence Flutter des créations de parité (ADR-009).
///
/// Dessine chaque zone avec le code de l'atelier (`paintElement`), sur fond blanc, à
/// 3 px/mm, avec les vraies polices. Les images obtenues sont les références que le rendu
/// TypeScript (`packages/design_renderer_ts`) doit reproduire.
/// Mise à jour : `flutter test test/parity --update-goldens`.
const pxPerMm = 3.0;
const _fixtures = '../../packages/creation_schema/fixtures/parite';

Future<void> _loadFonts() async {
  final catalog = jsonDecode(File('../../packages/creation_schema/fonts.json').readAsStringSync()) as Map;
  for (final f in (catalog['fonts'] as List).cast<Map<String, dynamic>>()) {
    final loader = FontLoader(f['family'] as String);
    final files = f['variable'] == true ? [f['file'] as String] : (f['files'] as Map).values.cast<String>().toList();
    for (final file in files) {
      loader.addFont(Future.value(ByteData.sublistView(File('assets/fonts/$file').readAsBytesSync())));
    }
    await loader.load();
  }
}

Future<ui.Image> _decode(String path) async {
  final codec = await ui.instantiateImageCodec(File(path).readAsBytesSync());
  return (await codec.getNextFrame()).image;
}

Future<ui.Image> renderZone(engine.ZoneDesign zone, Map<String, ui.Image> images) async {
  final frame = zone.frame;
  final w = (frame.widthMm * pxPerMm).round(), h = (frame.heightMm * pxPerMm).round();
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder)
    ..drawRect(ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), ui.Paint()..color = const ui.Color(0xFFFFFFFF))
    ..clipRect(ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()));
  for (final e in zone.elements) {
    if (e.visible) paintElement(canvas, e, frame, pxPerMm, imageOf: (id) => images[id]);
  }
  return recorder.endRecording().toImage(w, h);
}

void main() {
  final files = Directory(_fixtures).listSync().whereType<File>().where((f) => f.path.endsWith('.json')).toList()
    ..sort((a, b) => a.path.compareTo(b.path));

  setUpAll(() async => _loadFonts());

  test('créations de référence présentes', () => expect(files, isNotEmpty));

  for (final file in files) {
    final name = file.uri.pathSegments.last.replaceAll('.json', '');
    testWidgets('parité : $name', (tester) async {
      final doc = engine.CreationDocument.fromJson(jsonDecode(file.readAsStringSync()) as Map<String, dynamic>);
      final images = <String, ui.Image>{};
      final zone = doc.zones.first;
      final image = (await tester.runAsync(() async {
        for (final e in zone.elements.whereType<engine.ImageElement>()) {
          images[e.assetId] = await _decode('$_fixtures/images/${e.assetId}.png');
        }
        return renderZone(zone, images);
      }))!;
      await expectLater(image, matchesGoldenFile('../../$_fixtures/flutter/$name.png'));
    });
  }
}

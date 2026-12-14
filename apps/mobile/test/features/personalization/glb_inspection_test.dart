import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:monmood/features/personalization/domain/glb_inspection.dart';

/// GLB minimal : en-tête + bloc JSON.
Uint8List makeGlb(Map<String, dynamic> gltf) {
  var json = utf8.encode(jsonEncode(gltf));
  final padded = Uint8List((json.length + 3) ~/ 4 * 4)..fillRange(0, (json.length + 3) ~/ 4 * 4, 0x20);
  padded.setAll(0, json);
  json = padded;
  final out = Uint8List(20 + json.length);
  ByteData.sublistView(out)
    ..setUint32(0, 0x46546C67, Endian.little)
    ..setUint32(4, 2, Endian.little)
    ..setUint32(8, out.length, Endian.little)
    ..setUint32(12, json.length, Endian.little)
    ..setUint32(16, 0x4E4F534A, Endian.little);
  out.setAll(20, json);
  return out;
}

Map<String, dynamic> validGltf({int triangles = 1000, Map<String, dynamic>? layout, bool uv = true}) => {
  'asset': {
    'version': '2.0',
    if (layout != null) 'extras': {'monmood': layout},
  },
  'materials': [
    {'name': 'impression'},
  ],
  'accessors': [
    {'count': triangles * 3},
    {'count': 500},
    {'count': 500},
  ],
  'meshes': [
    {
      'primitives': [
        {
          'attributes': {'POSITION': 1, if (uv) 'TEXCOORD_0': 2},
          'indices': 0,
          'material': 0,
        },
      ],
    },
  ],
};

const layout = {
  'default_face': 'front',
  'texture': [2048, 1024],
  'faces': {
    'front': {
      'uv': [0, 0, 0.5, 1],
      'mm': [520, 700],
      'center': [0.5, 0.35],
    },
  },
};

void main() {
  test('les 5 modèles provisoires passent le contrôle (mêmes règles que pour l’atelier)', () {
    for (final f in Directory('assets/models_3d').listSync().whereType<File>().where((f) => f.path.endsWith('.glb'))) {
      final r = inspectGlb(f.readAsBytesSync());
      expect(r.errors, isEmpty, reason: f.path);
      expect(r.triangles, greaterThan(1000), reason: f.path);
    }
  });

  test('fichier conforme : triangles comptés, faces non décrites', () {
    final r = inspectGlb(makeGlb(validGltf(triangles: 1200)));
    expect(r.ok, isTrue);
    expect(r.triangles, 1200);
    expect(r.layout, isNull);
  });

  test('refus : pas un GLB, sans « impression », sans UV, trop détaillé', () {
    expect(inspectGlb(Uint8List.fromList(utf8.encode('bonjour, ceci est un texte'))).errors.single, contains('GLB'));
    expect(
      inspectGlb(
        makeGlb({
          ...validGltf(),
          'materials': [
            {'name': 'tissu'},
          ],
        }),
      ).errors.join(),
      contains('« impression »'),
    );
    expect(inspectGlb(makeGlb(validGltf(uv: false))).errors.join(), contains('coordonnées de texture'));
    expect(inspectGlb(makeGlb(validGltf(triangles: 120000))).errors.join(), contains('trop détaillé'));
    final heavy = inspectGlb(makeGlb(validGltf(triangles: 40000)));
    expect(heavy.ok, isTrue);
    expect(heavy.warnings.join(), contains('30 000'));
  });

  test('faces décrites par le fichier : reprises si valides, mêmes règles que la base', () {
    expect(inspectGlb(makeGlb(validGltf(layout: layout))).layout, layout);
    expect(layoutError({...layout, 'default_face': 'left'}), contains('face principale'));
    expect(
      layoutError({
        ...layout,
        'faces': {
          'front': {
            'uv': [0, 0, 1.2, 1],
            'mm': [500, 700],
            'center': [0.5, 0.5],
          },
        },
      }),
      contains('uv'),
    );
    expect(
      layoutError({
        ...layout,
        'texture': [10, 10],
      }),
      contains('texture'),
    );
  });
}

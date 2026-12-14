// Génère les créations de référence des tests de parité (ADR-009) :
//   dart run tool/parity_fixtures.dart
// Écrit packages/creation_schema/fixtures/parite/*.json (conformes au contrat v1).
import 'dart:convert';
import 'dart:io';

import 'package:mm_design_engine/mm_design_engine.dart';

const _p = '20000000-0000-4000-8000-000000000001';
const _v = '30000000-0000-4000-8000-000000000001';
const _z = '40000000-0000-4000-8000-000000000001';
const _asset = '50000000-0000-4000-8000-000000000001';

TextElement t(
  String id,
  String text,
  String font, {
  required Box box,
  int weight = 400,
  double size = 12,
  TextAlign align = TextAlign.center,
  String color = '#111827',
  double lineHeight = 1.2,
}) => TextElement(
  id: id,
  box: box,
  text: text,
  fontFamily: font,
  fontWeight: weight,
  fontSizeMm: size,
  align: align,
  color: color,
  lineHeight: lineHeight,
);

CreationDocument doc(List<DesignElement> elements, {double w = 140, double h = 100, double margin = 5}) =>
    CreationDocument(
      productId: _p,
      variantId: _v,
      zones: [
        ZoneDesign(zoneId: _z, zoneCode: 'poitrine', widthMm: w, heightMm: h, safeMarginMm: margin, elements: elements),
      ],
    );

void main() {
  final fixtures = <String, CreationDocument>{
    'texte-une-ligne': doc([
      t('t1', 'MON MOOD.', 'Poppins', weight: 700, size: 16, box: const Box(x: 0.5, y: 0.4, w: 0.8, h: 0.25)),
      t('t2', 'Ouagadougou', 'Poppins', size: 9, color: '#FF7A00', box: const Box(x: 0.5, y: 0.72, w: 0.6, h: 0.15)),
    ]),
    'texte-multiligne-rotation': doc([
      t(
        't1',
        'Wend\nKuuni',
        'Playfair Display',
        weight: 700,
        size: 18,
        align: TextAlign.left,
        lineHeight: 1.3,
        box: const Box(x: 0.45, y: 0.5, w: 0.5, h: 0.6, rotation: 15),
      ),
      t(
        't2',
        'Le Faso\nd\'abord',
        'Montserrat',
        weight: 800,
        size: 7,
        align: TextAlign.right,
        box: const Box(x: 0.8, y: 0.8, w: 0.3, h: 0.25),
      ),
    ]),
    'texte-reduit': doc([
      // Boîte trop petite pour 20 mm : le texte est réduit pour tenir (ADR-003).
      t('t1', 'Faso Dan Fani', 'Anton', size: 20, box: const Box(x: 0.5, y: 0.5, w: 0.5, h: 0.2)),
    ]),
    'formes': doc([
      const ShapeElement(
        id: 's1',
        box: Box(x: 0.3, y: 0.35, w: 0.35, h: 0.4),
        fill: '#EF4444',
        stroke: '#111827',
        strokeWidthMm: 1.5,
      ),
      const ShapeElement(
        id: 's2',
        box: Box(x: 0.7, y: 0.35, w: 0.3, h: 0.42),
        shape: ShapeKind.ellipse,
        stroke: '#10B981',
        strokeWidthMm: 2,
      ),
      const ShapeElement(
        id: 's3',
        box: Box(x: 0.5, y: 0.75, w: 0.25, h: 0.3, rotation: 30),
        shape: ShapeKind.triangle,
        fill: '#FACC15',
      ),
      t(
        't1',
        'BF',
        'Montserrat',
        weight: 700,
        size: 10,
        color: '#FFFFFF',
        box: const Box(x: 0.3, y: 0.35, w: 0.2, h: 0.2),
      ),
    ]),
    'image-recadree': doc([
      const ImageElement(
        id: 'i1',
        box: Box(x: 0.35, y: 0.5, w: 0.4, h: 0.5, rotation: 90),
        assetId: _asset,
        crop: CropRect(x: 0.1, y: 0.2, w: 0.6, h: 0.7),
      ),
      t('t1', 'Merci', 'Dancing Script', size: 14, box: const Box(x: 0.75, y: 0.5, w: 0.4, h: 0.3)),
    ]),
    'toutes-les-polices': doc(
      [
        for (final (i, (font, weight)) in const [
          ('Bebas Neue', 400),
          ('Oswald', 700),
          ('Archivo Black', 400),
          ('Pacifico', 400),
          ('Lobster', 400),
          ('Caveat', 700),
          ('Bangers', 400),
          ('Black Ops One', 400),
          ('Poppins', 600),
          ('Montserrat', 400),
          ('Dancing Script', 700),
          ('Playfair Display', 400),
          ('Poppins', 800),
        ].indexed)
          t(
            'f$i',
            'Bobo $font',
            font,
            weight: weight,
            size: 6,
            align: i.isEven ? TextAlign.left : TextAlign.right,
            box: Box(x: 0.5, y: 0.06 + i * 0.072, w: 0.9, h: 0.07),
          ),
      ],
      w: 120,
      h: 160,
    ),
  };
  final dir = Directory('../creation_schema/fixtures/parite')..createSync(recursive: true);
  const encoder = JsonEncoder.withIndent('  ');
  for (final MapEntry(:key, :value) in fixtures.entries) {
    final json = value.toJson();
    final errors = validateDocumentJson(json);
    if (errors.isNotEmpty) throw StateError('$key : $errors');
    File('${dir.path}/$key.json').writeAsStringSync('${encoder.convert(json)}\n');
  }
  stdout.writeln('${fixtures.length} créations de référence écrites.');
}

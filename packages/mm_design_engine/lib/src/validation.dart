import 'document.dart';

/// Erreur de structure, en français, avec le chemin JSON concerné.
class ValidationIssue {
  const ValidationIssue(this.path, this.message);
  final String path;
  final String message;

  @override
  String toString() => '$path : $message';
}

final _uuid = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$');
final _id = RegExp(r'^[A-Za-z0-9_-]{1,40}$');
final _color = RegExp(r'^#[0-9A-F]{6}$');

const _common = {'id', 'type', 'name', 'box', 'visible', 'locked', 'editable'};
const _allowed = {
  'text': {..._common, 'text', 'font_family', 'font_weight', 'font_size_mm', 'align', 'color', 'line_height'},
  'image': {..._common, 'asset_id', 'crop'},
  'shape': {..._common, 'shape', 'fill', 'stroke', 'stroke_width_mm'},
};

/// Valide un document JSON brut contre les règles du JSON Schema v1
/// (packages/creation_schema/creation-document.schema.json). Les deux implémentations
/// (Dart ici, Ajv côté TypeScript) sont testées sur les mêmes exemples.
List<ValidationIssue> validateDocumentJson(Object? raw) {
  final issues = <ValidationIssue>[];
  void fail(String path, String message) => issues.add(ValidationIssue(path, message));

  bool isNum(Object? v) => v is num && v.isFinite;
  void number(Map<String, dynamic> m, String key, String path, {double? min, double? max, bool exclusiveMin = false}) {
    final v = m[key];
    if (!isNum(v)) return fail('$path.$key', 'nombre attendu');
    final d = (v as num).toDouble();
    if (min != null && (exclusiveMin ? d <= min : d < min)) {
      fail('$path.$key', 'doit être ${exclusiveMin ? '>' : '≥'} $min');
    }
    if (max != null && d > max) fail('$path.$key', 'doit être ≤ $max');
  }

  void onlyKeys(Map<String, dynamic> m, Set<String> allowed, String path) {
    for (final k in m.keys) {
      if (!allowed.contains(k)) fail('$path.$k', 'propriété inconnue');
    }
  }

  void color(Map<String, dynamic> m, String key, String path, {bool nullable = false}) {
    final v = m[key];
    if (v == null && nullable && m.containsKey(key)) return;
    if (v is! String || !_color.hasMatch(v)) fail('$path.$key', 'couleur #RRGGBB attendue');
  }

  if (raw is! Map<String, dynamic>) return [const ValidationIssue(r'$', 'objet attendu')];
  onlyKeys(raw, {'schema_version', 'product_id', 'variant_id', 'template_version_id', 'zones'}, r'$');
  if (raw['schema_version'] != currentSchemaVersion) {
    fail(r'$.schema_version', 'version $currentSchemaVersion attendue');
  }
  for (final k in ['product_id', 'variant_id']) {
    if (raw[k] is! String || !_uuid.hasMatch(raw[k] as String)) fail('\$.$k', 'identifiant UUID attendu');
  }
  final tv = raw['template_version_id'];
  if (tv != null && (tv is! String || !_uuid.hasMatch(tv))) fail(r'$.template_version_id', 'UUID ou null attendu');

  final zones = raw['zones'];
  if (zones is! List) return [...issues, const ValidationIssue(r'$.zones', 'liste attendue')];
  if (zones.length > 12) fail(r'$.zones', '12 zones au maximum');
  for (var zi = 0; zi < zones.length; zi++) {
    final zp = '\$.zones[$zi]';
    final z = zones[zi];
    if (z is! Map<String, dynamic>) {
      fail(zp, 'objet attendu');
      continue;
    }
    onlyKeys(z, {'zone_id', 'zone_code', 'width_mm', 'height_mm', 'safe_margin_mm', 'elements'}, zp);
    if (z['zone_id'] is! String || !_uuid.hasMatch(z['zone_id'] as String)) fail('$zp.zone_id', 'UUID attendu');
    final code = z['zone_code'];
    if (code is! String || code.isEmpty || code.length > 40) fail('$zp.zone_code', 'code de 1 à 40 caractères');
    number(z, 'width_mm', zp, min: 0, exclusiveMin: true, max: 5000);
    number(z, 'height_mm', zp, min: 0, exclusiveMin: true, max: 5000);
    number(z, 'safe_margin_mm', zp, min: 0, max: 500);
    final elements = z['elements'];
    if (elements is! List) {
      fail('$zp.elements', 'liste attendue');
      continue;
    }
    if (elements.length > 200) fail('$zp.elements', '200 éléments au maximum');
    final ids = <String>{};
    for (var ei = 0; ei < elements.length; ei++) {
      final ep = '$zp.elements[$ei]';
      final e = elements[ei];
      if (e is! Map<String, dynamic>) {
        fail(ep, 'objet attendu');
        continue;
      }
      final type = e['type'];
      final allowed = _allowed[type];
      if (allowed == null) {
        fail('$ep.type', 'text, image ou shape attendu');
        continue;
      }
      onlyKeys(e, allowed, ep);
      final id = e['id'];
      if (id is! String || !_id.hasMatch(id)) {
        fail('$ep.id', 'identifiant de 1 à 40 caractères (lettres, chiffres, _ ou -)');
      } else if (!ids.add(id)) {
        fail('$ep.id', 'identifiant en double dans la zone');
      }
      final name = e['name'];
      if (name != null && (name is! String || name.length > 60)) fail('$ep.name', 'texte de 60 caractères au plus');
      for (final k in ['visible', 'locked', 'editable']) {
        if (e[k] is! bool) fail('$ep.$k', 'booléen attendu');
      }
      final box = e['box'];
      if (box is! Map<String, dynamic>) {
        fail('$ep.box', 'objet attendu');
      } else {
        onlyKeys(box, {'x', 'y', 'w', 'h', 'rotation'}, '$ep.box');
        number(box, 'x', '$ep.box', min: -2, max: 3);
        number(box, 'y', '$ep.box', min: -2, max: 3);
        number(box, 'w', '$ep.box', min: 0, exclusiveMin: true, max: 4);
        number(box, 'h', '$ep.box', min: 0, exclusiveMin: true, max: 4);
        number(box, 'rotation', '$ep.box', min: -360, max: 360);
      }
      switch (type) {
        case 'text':
          final t = e['text'];
          if (t is! String || t.isEmpty || t.length > 500) fail('$ep.text', 'texte de 1 à 500 caractères');
          final f = e['font_family'];
          if (f is! String || f.isEmpty || f.length > 60) fail('$ep.font_family', 'police attendue');
          if (!const [400, 500, 600, 700, 800].contains(e['font_weight'])) fail('$ep.font_weight', 'graisse 400 à 800');
          number(e, 'font_size_mm', ep, min: 0, exclusiveMin: true, max: 1000);
          if (!const ['left', 'center', 'right'].contains(e['align'])) fail('$ep.align', 'left, center ou right');
          color(e, 'color', ep);
          number(e, 'line_height', ep, min: 0.5, max: 3);
        case 'image':
          final a = e['asset_id'];
          if (a is! String || !_uuid.hasMatch(a)) fail('$ep.asset_id', 'UUID attendu');
          final crop = e['crop'];
          if (crop is! Map<String, dynamic>) {
            fail('$ep.crop', 'objet attendu');
          } else {
            onlyKeys(crop, {'x', 'y', 'w', 'h'}, '$ep.crop');
            number(crop, 'x', '$ep.crop', min: 0, max: 1);
            number(crop, 'y', '$ep.crop', min: 0, max: 1);
            number(crop, 'w', '$ep.crop', min: 0, exclusiveMin: true, max: 1);
            number(crop, 'h', '$ep.crop', min: 0, exclusiveMin: true, max: 1);
          }
        case 'shape':
          if (!const ['rectangle', 'ellipse', 'triangle'].contains(e['shape'])) fail('$ep.shape', 'forme inconnue');
          color(e, 'fill', ep, nullable: true);
          color(e, 'stroke', ep, nullable: true);
          number(e, 'stroke_width_mm', ep, min: 0, max: 100);
      }
    }
  }
  return issues;
}

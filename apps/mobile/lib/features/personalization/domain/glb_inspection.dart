import 'dart:convert';
import 'dart:typed_data';

/// Contrôle d'un fichier GLB avant dépôt (lot 5.5), mêmes règles que l'admin Web
/// (apps/admin_web/src/features/personalization/glb.ts) et la base (private.valid_model_layout).
/// Cahier des charges : docs/architecture/MODELES_3D.md.
const glbMaxBytes = 10 * 1024 * 1024;

/// Au-delà : simple avertissement (choix du 15/12/2026), jamais un refus.
const glbHeavyTriangles = 175000;
const printMaterial = 'impression';
const layoutFaces = ['front', 'back', 'left', 'right', 'other'];

class GlbReport {
  GlbReport();

  final List<String> errors = [];
  final List<String> warnings = [];
  int triangles = 0;
  List<String> materials = const [];

  /// Disposition des faces décrite par le fichier (extras « burkibuy »), sinon null.
  Map<String, dynamic>? layout;

  /// Crédit lu dans le fichier (titre, auteur, licence, source ; convention Sketchfab), sinon null.
  Map<String, String>? credit;

  bool get ok => errors.isEmpty;
}

String _fr(int n) {
  final s = n.toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(' ');
    b.write(s[i]);
  }
  return b.toString();
}

bool _num(Object? v, num min, num max) => v is num && v.isFinite && v >= min && v <= max;

/// Message d'erreur de la disposition des faces, ou null si elle est valide.
String? layoutError(Object? raw) {
  if (raw is! Map<String, dynamic>) return 'disposition des faces illisible';
  final faces = raw['faces'];
  if (faces is! Map<String, dynamic>) return 'aucune face décrite';
  final main = raw['default_face'];
  if (main is! String || !layoutFaces.contains(main) || !faces.containsKey(main)) {
    return 'face principale (default_face) absente ou inconnue';
  }
  final texture = raw['texture'];
  if (texture != null && !(texture is List && texture.length == 2 && texture.every((v) => _num(v, 64, 4096)))) {
    return 'taille de texture invalide (64 à 4096 pixels)';
  }
  for (final e in faces.entries) {
    if (!layoutFaces.contains(e.key)) return 'face inconnue « ${e.key} »';
    final f = e.value;
    if (f is! Map<String, dynamic>) return 'face « ${e.key} » illisible';
    final uv = f['uv'];
    if (uv is! List ||
        uv.length != 4 ||
        !uv.every((v) => _num(v, 0, 1)) ||
        (uv[0] as num) >= (uv[2] as num) ||
        (uv[1] as num) >= (uv[3] as num)) {
      return 'face « ${e.key} » : rectangle de texture (uv) invalide';
    }
    final mm = f['mm'];
    if (mm is! List || mm.length != 2 || !mm.every((v) => _num(v, 1, 5000))) {
      return 'face « ${e.key} » : dimensions (mm) invalides';
    }
    final c = f['center'];
    if (c is! List || c.length != 2 || !c.every((v) => _num(v, 0, 1))) return 'face « ${e.key} » : centre invalide';
  }
  return null;
}

GlbReport inspectGlb(Uint8List bytes) {
  final report = GlbReport();
  GlbReport fail(String m) => report..errors.add(m);
  if (bytes.length > glbMaxBytes) return fail('Fichier trop lourd : 10 Mo au maximum.');
  if (bytes.length < 20) return fail('Ce n’est pas un fichier GLB.');
  final data = ByteData.sublistView(bytes);
  if (data.getUint32(0, Endian.little) != 0x46546C67) return fail('Ce n’est pas un fichier GLB (glTF binaire).');
  if (data.getUint32(4, Endian.little) != 2) return fail('Version glTF non prise en charge (glTF 2.0 attendu).');
  final jsonLength = data.getUint32(12, Endian.little);
  if (data.getUint32(16, Endian.little) != 0x4E4F534A || 20 + jsonLength > bytes.length) {
    return fail('Fichier GLB endommagé.');
  }
  Map<String, dynamic> gltf;
  try {
    gltf = jsonDecode(utf8.decode(bytes.sublist(20, 20 + jsonLength))) as Map<String, dynamic>;
  } on Object {
    return fail('Fichier GLB endommagé (description illisible).');
  }

  report.materials = [
    for (final m in (gltf['materials'] as List<dynamic>? ?? const [])) ((m as Map)['name'] as String?) ?? '',
  ];
  // Plusieurs matériaux peuvent s'appeler « impression » (corps, manches…).
  final print = {
    for (var i = 0; i < report.materials.length; i++)
      if (report.materials[i] == printMaterial) i,
  };
  if (print.isEmpty) {
    report.errors.add('Aucun matériau nommé « $printMaterial » : la création ne pourrait pas être posée.');
  }
  final accessors = gltf['accessors'] as List<dynamic>? ?? const [];
  int? countOf(Object? index) =>
      index is int && index < accessors.length ? ((accessors[index] as Map)['count'] as num?)?.toInt() : null;
  var missingUv = false, uvOutside = false;
  for (final mesh in (gltf['meshes'] as List<dynamic>? ?? const []).cast<Map<String, dynamic>>()) {
    for (final p in (mesh['primitives'] as List<dynamic>? ?? const []).cast<Map<String, dynamic>>()) {
      if ((p['mode'] as num? ?? 4) != 4) continue;
      final attributes = p['attributes'] as Map<String, dynamic>? ?? const {};
      final count = p['indices'] != null ? countOf(p['indices']) : countOf(attributes['POSITION']);
      report.triangles += (count ?? 0) ~/ 3;
      if (!print.contains(p['material'])) continue;
      final uv = attributes['TEXCOORD_0'];
      if (uv is! int || uv >= accessors.length) {
        missingUv = true;
      } else {
        // Bornes déclarées du dépliage : hors de 0..1, la création se répéterait (motif en mosaïque).
        final a = accessors[uv] as Map<String, dynamic>;
        final bounds = [...?(a['min'] as List<dynamic>?), ...?(a['max'] as List<dynamic>?)];
        if (bounds.any((v) => v is num && (v < -0.01 || v > 1.01))) uvOutside = true;
      }
    }
  }
  if (missingUv) {
    report.errors.add('Une surface « $printMaterial » n’a pas de coordonnées de texture (UV) : dépliage manquant.');
  }
  if (uvOutside) {
    report.errors.add(
      'Coordonnées de texture (UV) de la surface « $printMaterial » hors de 0..1 : la création se répéterait au lieu '
      'd’être posée une fois (dépliage à remettre à l’échelle).',
    );
  }
  if (report.triangles == 0) {
    report.errors.add('Le fichier ne contient aucune surface.');
  } else if (report.triangles > glbHeavyTriangles) {
    report.warnings.add(
      '${_fr(report.triangles)} triangles : au-delà de 175 000, l’aperçu peut ralentir sur les téléphones modestes, '
      'voire passer en 2D.',
    );
  }
  if (bytes.length > 2 * 1024 * 1024) report.warnings.add('Plus de 2 Mo : chargement plus long sur réseau mobile.');

  final asset = gltf['asset'] as Map<String, dynamic>?;
  final assetExtras = asset?['extras'];
  if (assetExtras is Map<String, dynamic>) {
    final credit = {
      for (final k in const ['title', 'author', 'license', 'source'])
        if (assetExtras[k] is String && (assetExtras[k] as String).trim().isNotEmpty)
          k: (assetExtras[k] as String).trim().length > 300
              ? (assetExtras[k] as String).trim().substring(0, 300)
              : (assetExtras[k] as String).trim(),
    };
    if (credit.isNotEmpty) report.credit = credit;
  }
  final raw =
      (asset?['extras'] as Map<String, dynamic>?)?['burkibuy'] ??
      (gltf['extras'] as Map<String, dynamic>?)?['burkibuy'];
  if (raw != null) {
    final error = layoutError(raw);
    if (error != null) {
      report.errors.add('Disposition des faces du fichier : $error.');
    } else {
      report.layout = raw as Map<String, dynamic>;
    }
  }
  return report;
}

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../catalog/data/catalog_repository.dart';

enum SupportFace {
  front('Face avant'),
  back('Dos'),
  left('Côté / manche gauche'),
  right('Côté / manche droite'),
  other('Autre');

  const SupportFace(this.label);
  final String label;
}

enum ZoneStatus {
  draft('Brouillon'),
  active('Active'),
  archived('Archivée');

  const ZoneStatus(this.label);
  final String label;
}

const elementTypeLabels = {'text': 'Texte', 'image': 'Image', 'shape': 'Forme'};

class Technique {
  const Technique({required this.code, required this.name});
  final String code;
  final String name;
}

/// Zone de personnalisation (lot 4.2). Dimensions en mm saisies par l'atelier.
class PersonalizationZone {
  const PersonalizationZone({
    required this.productId,
    required this.code,
    required this.name,
    required this.face,
    required this.widthMm,
    required this.heightMm,
    this.id,
    this.variantId,
    this.safeMarginMm = 0,
    this.allowedElementTypes = const ['text', 'image', 'shape'],
    this.techniques = const [],
    this.notes,
    this.position = 0,
    this.version = 1,
    this.status = ZoneStatus.draft,
    this.previewBox,
  });

  factory PersonalizationZone.fromJson(Map<String, dynamic> j) => PersonalizationZone(
    id: j['id'] as String,
    productId: j['product_id'] as String,
    variantId: j['variant_id'] as String?,
    code: j['code'] as String,
    name: j['name'] as String,
    face: SupportFace.values.byName(j['face'] as String),
    widthMm: double.parse('${j['width_mm']}'),
    heightMm: double.parse('${j['height_mm']}'),
    safeMarginMm: double.parse('${j['safe_margin_mm']}'),
    allowedElementTypes: List<String>.from(j['allowed_element_types'] as List<dynamic>),
    techniques: [
      for (final t in (j['zone_techniques'] as List<dynamic>? ?? const []).cast<Map<String, dynamic>>())
        t['technique_code'] as String,
    ],
    notes: j['notes'] as String?,
    position: (j['position'] as num?)?.toInt() ?? 0,
    version: (j['version'] as num?)?.toInt() ?? 1,
    status: ZoneStatus.values.byName(j['status'] as String),
    previewBox: _box(j['preview_box']),
  );

  static ({double x, double y, double w, double h})? _box(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    double v(String k) => (raw[k] as num).toDouble();
    return (x: v('x'), y: v('y'), w: v('w'), h: v('h'));
  }

  final String? id;
  final String productId;
  final String? variantId;
  final String code;
  final String name;
  final SupportFace face;
  final double widthMm;
  final double heightMm;
  final double safeMarginMm;
  final List<String> allowedElementTypes;
  final List<String> techniques;
  final String? notes;
  final int position;
  final int version;
  final ZoneStatus status;

  /// Position de la zone sur la face (fractions 0..1 de la face du modèle 3D, lot 5.6), utilisée par les aperçus.
  final ({double x, double y, double w, double h})? previewBox;

  Map<String, dynamic> toRow() => {
    'product_id': productId,
    'variant_id': variantId,
    'code': code,
    'name': name.trim(),
    'face': face.name,
    'width_mm': widthMm,
    'height_mm': heightMm,
    'safe_margin_mm': safeMarginMm,
    'allowed_element_types': allowedElementTypes,
    'notes': (notes?.trim().isEmpty ?? true) ? null : notes!.trim(),
    'position': position,
    'status': status.name,
    'preview_box': previewBox == null
        ? null
        : {'x': previewBox!.x, 'y': previewBox!.y, 'w': previewBox!.w, 'h': previewBox!.h},
  };
}

/// « 280 » → « 28 cm » ; « 255 » → « 25,5 cm » (affichage de la maquette ADM-06).
String cm(double mm) {
  final v = mm / 10;
  final s = v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
  return '${s.replaceAll('.', ',')} cm';
}

/// Zones d'une variante : actives, propres à la variante ou communes au produit ; à code
/// égal, la zone de la variante l'emporte. Ordre : position puis nom (comme l'admin).
List<PersonalizationZone> resolveVariantZones(List<PersonalizationZone> all, String variantId) {
  final active = all.where((z) => z.status == ZoneStatus.active);
  final specific = {for (final z in active.where((z) => z.variantId == variantId)) z.code: z};
  return [
    for (final z in active)
      if (z.variantId == variantId || (z.variantId == null && !specific.containsKey(z.code))) z,
  ];
}

class ZonesRepository {
  ZonesRepository(this._client);

  final SupabaseClient _client;

  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on PostgrestException catch (e) {
      if (e.code == '22023' || e.code == 'P0002') throw CatalogFailure(e.message);
      throw mapCatalogError(e);
    } catch (e) {
      throw mapCatalogError(e);
    }
  }

  Future<List<Technique>> techniques() => _guard(() async {
    final rows = await _client
        .from('techniques')
        .select('code, name')
        .eq('active', true)
        .order('position', ascending: true);
    return [for (final r in rows) Technique(code: r['code'] as String, name: r['name'] as String)];
  });

  Future<List<PersonalizationZone>> zones(String productId) => _guard(() async {
    final rows = await _client
        .from('personalization_zones')
        .select(
          'id, product_id, variant_id, code, name, face, width_mm, height_mm, safe_margin_mm, '
          'allowed_element_types, notes, position, version, status, preview_box, zone_techniques(technique_code)',
        )
        .eq('product_id', productId)
        .order('position', ascending: true)
        .order('name', ascending: true);
    return rows.map(PersonalizationZone.fromJson).toList();
  });

  /// Zones actives proposées au client pour une variante : zones de la variante et zones
  /// communes au produit ; une zone de la variante remplace la zone commune de même code.
  Future<List<PersonalizationZone>> activeZonesFor(String productId, String variantId) async {
    final all = await zones(productId);
    return resolveVariantZones(all, variantId);
  }

  Future<void> save(PersonalizationZone zone) => _guard(() async {
    final row = zone.id == null
        ? await _client.from('personalization_zones').insert(zone.toRow()).select('id').single()
        : await _client.from('personalization_zones').update(zone.toRow()).eq('id', zone.id!).select('id').single();
    await _client.rpc<dynamic>('set_zone_techniques', params: {'p_zone_id': row['id'], 'p_codes': zone.techniques});
  });

  Future<void> setStatus(String id, ZoneStatus status) => _guard(() async {
    await _client.from('personalization_zones').update({'status': status.name}).eq('id', id);
  });

  Future<bool> deleteDraft(String id) => _guard(() async {
    final rows = await _client.from('personalization_zones').delete().eq('id', id).select('id');
    return rows.isNotEmpty;
  });
}

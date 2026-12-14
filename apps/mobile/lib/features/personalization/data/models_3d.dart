import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../catalog/data/catalog_repository.dart';
import 'zones_repository.dart';

/// Face d'un modèle 3D : rectangle de la texture qui la couvre, et sa taille physique.
/// Décrit dans assets/models_3d/models_3d.json (généré par scripts/models3d/generate_models.py).
class Model3dFace {
  const Model3dFace({required this.uv, required this.mm, required this.center, this.wrap = false});

  factory Model3dFace.fromJson(Map<String, dynamic> j) {
    final uv = (j['uv'] as List<dynamic>).map((v) => (v as num).toDouble()).toList();
    final mm = (j['mm'] as List<dynamic>).map((v) => (v as num).toDouble()).toList();
    final c = (j['center'] as List<dynamic>).map((v) => (v as num).toDouble()).toList();
    return Model3dFace(
      uv: Rect.fromLTRB(uv[0], uv[1], uv[2], uv[3]),
      mm: Size(mm[0], mm[1]),
      center: Offset(c[0], c[1]),
      wrap: j['wrap'] as bool? ?? false,
    );
  }

  /// Rectangle dans la texture, en fraction (origine en haut à gauche).
  final Rect uv;

  /// Taille physique du rectangle [uv] : place la zone à l'échelle.
  final Size mm;

  /// Centre par défaut d'une zone dans la face (fraction de la face).
  final Offset center;

  /// La face fait le tour de l'objet (mug, gourde) : ce qui dépasse un bord revient de l'autre.
  final bool wrap;
}

/// Modèle 3D embarqué dans l'application (lot 5.4 : modèles provisoires).
class Model3d {
  const Model3d({
    required this.key,
    required this.name,
    required this.file,
    required this.provisional,
    required this.textureSize,
    required this.defaultFace,
    required this.faces,
  });

  factory Model3d.fromJson(Map<String, dynamic> j) {
    final t = (j['texture'] as List<dynamic>).cast<num>();
    return Model3d(
      key: j['key'] as String,
      name: j['name'] as String,
      file: j['file'] as String,
      provisional: j['provisional'] as bool? ?? false,
      textureSize: Size(t[0].toDouble(), t[1].toDouble()),
      defaultFace: j['default_face'] as String,
      faces: {
        for (final e in (j['faces'] as Map<String, dynamic>).entries)
          e.key: Model3dFace.fromJson(e.value as Map<String, dynamic>),
      },
    );
  }

  final String key;
  final String name;
  final String file;
  final bool provisional;

  /// Taille de texture conseillée (pixels carrés : la création n'est pas déformée).
  final Size textureSize;
  final String defaultFace;
  final Map<String, Model3dFace> faces;

  String get assetPath => 'assets/models_3d/$file';

  /// Face du modèle pour une face de zone ; à défaut, la face principale du modèle.
  Model3dFace faceFor(SupportFace face) => faces[face.name] ?? faces[defaultFace]!;

  /// Libellé dans l'admin.
  String get label => provisional ? '$name (provisoire)' : name;
}

class Model3dCatalog {
  const Model3dCatalog(this.models);

  factory Model3dCatalog.fromJson(Map<String, dynamic> j) => Model3dCatalog([
    for (final m in (j['models'] as List<dynamic>).cast<Map<String, dynamic>>()) Model3d.fromJson(m),
  ]);

  static Future<Model3dCatalog> load(AssetBundle bundle) async => Model3dCatalog.fromJson(
    jsonDecode(await bundle.loadString('assets/models_3d/models_3d.json')) as Map<String, dynamic>,
  );

  final List<Model3d> models;

  Model3d? byKey(String? key) => key == null ? null : models.where((m) => m.key == key).firstOrNull;
}

/// Modèle 3D associé à chaque produit (table product_3d_models, permission zones.manage).
class Product3dRepository {
  Product3dRepository(this._client);

  final SupabaseClient _client;

  /// Clé du modèle du produit, ou null (aperçu 2D).
  Future<String?> modelKey(String productId) async {
    try {
      final row = await _client.from('product_3d_models').select('model_key').eq('product_id', productId).maybeSingle();
      return row?['model_key'] as String?;
    } catch (e) {
      throw mapCatalogError(e);
    }
  }

  /// Associe un modèle, ou revient à l'aperçu 2D ([key] null).
  Future<void> setModel(String productId, String? key) async {
    try {
      if (key == null) {
        await _client.from('product_3d_models').delete().eq('product_id', productId);
      } else {
        await _client.from('product_3d_models').upsert({'product_id': productId, 'model_key': key});
      }
    } catch (e) {
      throw mapCatalogError(e);
    }
  }
}

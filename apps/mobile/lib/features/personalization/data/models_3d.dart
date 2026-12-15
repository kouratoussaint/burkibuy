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
    this.url,
    this.fileName,
    this.credit,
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

  /// Fichier déposé par l'atelier (lot 5.5) ; null : modèle embarqué dans l'application.
  final String? url;
  final String? fileName;

  /// Crédit du fichier de l'atelier (licence type CC BY), affiché sous l'aperçu.
  final Map<String, String>? credit;

  /// Taille de texture conseillée (pixels carrés : la création n'est pas déformée).
  final Size textureSize;
  final String defaultFace;
  final Map<String, Model3dFace> faces;

  String get assetPath => 'assets/models_3d/$file';

  /// Source donnée à la vue 3D : fichier de l'atelier, sinon modèle embarqué.
  String get src => url ?? assetPath;

  /// Modèle de l'atelier : fichier [url] ; faces décrites par le fichier ([layout]) ou, à
  /// défaut, disposées comme celles de ce modèle provisoire.
  Model3d uploaded({
    required String url,
    required String fileName,
    Map<String, dynamic>? layout,
    Map<String, String>? credit,
  }) {
    final texture = (layout?['texture'] as List<dynamic>?)?.cast<num>();
    return Model3d(
      key: key,
      name: name,
      file: file,
      provisional: false,
      textureSize: texture == null ? textureSize : Size(texture[0].toDouble(), texture[1].toDouble()),
      defaultFace: layout?['default_face'] as String? ?? defaultFace,
      faces: layout == null
          ? faces
          : {
              for (final e in (layout['faces'] as Map<String, dynamic>).entries)
                e.key: Model3dFace.fromJson(e.value as Map<String, dynamic>),
            },
      url: url,
      fileName: fileName,
      credit: credit,
    );
  }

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

/// Ligne de product_3d_models : type de modèle et, le cas échéant, fichier de l'atelier.
class ProductModel3dRow {
  const ProductModel3dRow({
    required this.key,
    this.storagePath,
    this.fileName,
    this.fileSize,
    this.layout,
    this.credit,
  });

  factory ProductModel3dRow.fromJson(Map<String, dynamic> j) => ProductModel3dRow(
    key: j['model_key'] as String,
    storagePath: j['storage_path'] as String?,
    fileName: j['file_name'] as String?,
    fileSize: (j['file_size'] as num?)?.toInt(),
    layout: j['layout'] as Map<String, dynamic>?,
    credit: (j['credit'] as Map<String, dynamic>?)?.map((k, v) => MapEntry(k, '$v')),
  );

  final String key;
  final String? storagePath;
  final String? fileName;
  final int? fileSize;
  final Map<String, dynamic>? layout;
  final Map<String, String>? credit;

  bool get isUploaded => storagePath != null;
}

/// Modèle 3D associé à chaque produit (table product_3d_models, permission zones.manage).
/// Les fichiers de l'atelier sont dans le bucket public models-3d (dépôt depuis l'admin Web).
class Product3dRepository {
  Product3dRepository(this._client);

  final SupabaseClient _client;

  static const bucket = 'models-3d';

  /// Modèle du produit, ou null (aperçu 2D).
  Future<ProductModel3dRow?> model(String productId) async {
    try {
      final row = await _client
          .from('product_3d_models')
          .select('model_key, storage_path, file_name, file_size, layout, credit')
          .eq('product_id', productId)
          .maybeSingle();
      return row == null ? null : ProductModel3dRow.fromJson(row);
    } catch (e) {
      throw mapCatalogError(e);
    }
  }

  String publicUrl(String storagePath) => _client.storage.from(bucket).getPublicUrl(storagePath);

  /// Dépose le fichier de l'atelier (déjà contrôlé : inspectGlb) puis l'associe au produit.
  /// Si l'association échoue, le fichier déposé est retiré ; l'ancien fichier est supprimé ensuite.
  Future<void> upload({
    required String productId,
    required String key,
    required Uint8List bytes,
    required String fileName,
    required String fileId,
    Map<String, dynamic>? layout,
    Map<String, String>? credit,
    String? previousPath,
  }) async {
    final path = '$productId/$fileId.glb';
    try {
      await _client.storage
          .from(bucket)
          .uploadBinary(path, bytes, fileOptions: const FileOptions(contentType: 'model/gltf-binary'));
    } on StorageException catch (e) {
      throw CatalogFailure(storageMessage(e.message));
    }
    try {
      await _client.from('product_3d_models').upsert({
        'product_id': productId,
        'model_key': key,
        'storage_path': path,
        'file_name': fileName.length > 120 ? fileName.substring(0, 120) : fileName,
        'file_size': bytes.length,
        'layout': layout,
        'credit': credit,
      });
    } catch (e) {
      await _removeQuietly(path);
      throw mapCatalogError(e);
    }
    if (previousPath != null) await _removeQuietly(previousPath);
  }

  Future<void> _removeQuietly(String path) async {
    try {
      await _client.storage.from(bucket).remove([path]);
    } on Object {
      // Fichier orphelin sans conséquence.
    }
  }

  /// Associe un modèle provisoire, ou revient à l'aperçu 2D ([key] null). Le fichier de
  /// l'atelier précédent ([previousPath]) est ensuite supprimé.
  Future<void> setModel(String productId, String? key, {String? previousPath}) async {
    try {
      if (key == null) {
        await _client.from('product_3d_models').delete().eq('product_id', productId);
      } else {
        await _client.from('product_3d_models').upsert({
          'product_id': productId,
          'model_key': key,
          'storage_path': null,
          'file_name': null,
          'file_size': null,
          'layout': null,
          'credit': null,
        });
      }
    } catch (e) {
      throw mapCatalogError(e);
    }
    if (previousPath != null) await _removeQuietly(previousPath);
  }
}

/// Erreurs du stockage, traduites sans détail technique (mêmes messages que l'admin Web).
String storageMessage(String message) {
  final m = message.toLowerCase();
  if (m.contains('row-level security') || m.contains('unauthorized')) {
    return 'Vous n\'avez pas la permission d\'effectuer cette action.';
  }
  if (m.contains('size')) return 'Fichier trop lourd : 10 Mo au maximum.';
  if (m.contains('mime')) return 'Type de fichier refusé : un fichier .glb est attendu.';
  return 'Une erreur est survenue. Vérifiez votre connexion et réessayez.';
}

/// « T Shirt » — funlab117 — licence CC-BY-4.0 (URL retirées de l'auteur et de la licence : la source suffit).
String creditLine(Map<String, String> credit) {
  String? clean(String? v) => v?.replaceAll(RegExp(r'\s*\(https?://[^)]*\)'), '').trim();
  final author = clean(credit['author']), license = clean(credit['license']);
  return [
    if (credit['title'] != null) '« ${credit['title']} »',
    if (author != null && author.isNotEmpty) author,
    if (license != null && license.isNotEmpty) 'licence $license',
  ].join(' — ');
}

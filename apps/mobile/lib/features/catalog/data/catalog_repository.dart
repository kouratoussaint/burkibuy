import 'dart:math';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/catalog_helpers.dart';

const catalogBucket = 'catalog-public';

class CatalogFailure implements Exception {
  const CatalogFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Erreurs de la base traduites (mêmes messages que l'admin Web).
CatalogFailure mapCatalogError(Object e) {
  if (e is CatalogFailure) return e;
  if (e is PostgrestException) {
    return CatalogFailure(switch (e.code) {
      '42501' => 'Vous n\'avez pas la permission d\'effectuer cette action.',
      '23505' => 'Cette valeur existe déjà (adresse web, SKU ou combinaison taille et couleur).',
      '23514' => 'Une valeur saisie n\'est pas au bon format.',
      '23503' => 'Cet élément est lié à un autre et ne peut pas être modifié ainsi.',
      _ => 'Une erreur est survenue. Vérifiez votre connexion et réessayez.',
    });
  }
  if (e is StorageException) {
    return const CatalogFailure('Envoi du fichier impossible (10 Mo maximum ; JPEG, PNG, WebP ou GLB).');
  }
  return const CatalogFailure('Connexion impossible. Vérifiez votre réseau et réessayez.');
}

class CatalogCategory {
  const CatalogCategory({
    required this.id,
    required this.slug,
    required this.name,
    required this.status,
    this.parentId,
    this.description,
    this.position = 0,
  });

  factory CatalogCategory.fromJson(Map<String, dynamic> j) => CatalogCategory(
    id: j['id'] as String,
    parentId: j['parent_id'] as String?,
    slug: j['slug'] as String,
    name: j['name'] as String,
    description: j['description'] as String?,
    position: (j['position'] as num?)?.toInt() ?? 0,
    status: PublicationStatus.parse(j['status'] as String),
  );

  final String id;
  final String? parentId;
  final String slug;
  final String name;
  final String? description;
  final int position;
  final PublicationStatus status;
}

/// Ligne de la liste des produits (admin).
class ProductSummary {
  const ProductSummary({
    required this.id,
    required this.slug,
    required this.name,
    required this.status,
    this.categoryName,
    this.thumbPath,
    this.variantCount = 0,
  });

  factory ProductSummary.fromJson(Map<String, dynamic> j) {
    final media = (j['product_media'] as List<dynamic>? ?? const []).cast<Map<String, dynamic>>();
    final variants = (j['product_variants'] as List<dynamic>? ?? const []).cast<Map<String, dynamic>>();
    return ProductSummary(
      id: j['id'] as String,
      slug: j['slug'] as String,
      name: j['name'] as String,
      status: PublicationStatus.parse(j['status'] as String),
      categoryName: (j['categories'] as Map<String, dynamic>?)?['name'] as String?,
      thumbPath: media.isEmpty ? null : media.first['path'] as String,
      variantCount: variants.isEmpty ? 0 : (variants.first['count'] as num).toInt(),
    );
  }

  final String id;
  final String slug;
  final String name;
  final PublicationStatus status;
  final String? categoryName;
  final String? thumbPath;
  final int variantCount;
}

class ProductDetail {
  const ProductDetail({
    required this.id,
    required this.slug,
    required this.name,
    required this.status,
    this.categoryId,
    this.description,
    this.productKind,
    this.position = 0,
  });

  factory ProductDetail.fromJson(Map<String, dynamic> j) => ProductDetail(
    id: j['id'] as String,
    categoryId: j['category_id'] as String?,
    slug: j['slug'] as String,
    name: j['name'] as String,
    description: j['description'] as String?,
    productKind: j['product_kind'] as String?,
    position: (j['position'] as num?)?.toInt() ?? 0,
    status: PublicationStatus.parse(j['status'] as String),
  );

  final String id;
  final String? categoryId;
  final String slug;
  final String name;
  final String? description;
  final String? productKind;
  final int position;
  final PublicationStatus status;

  Map<String, dynamic> toRow() => {
    'category_id': categoryId,
    'slug': slug,
    'name': name.trim(),
    'description': (description?.trim().isEmpty ?? true) ? null : description!.trim(),
    'product_kind': (productKind?.trim().isEmpty ?? true) ? null : productKind!.trim(),
    'position': position,
  };
}

class ProductVariant {
  const ProductVariant({
    required this.productId,
    required this.sku,
    this.id,
    this.size,
    this.colorName,
    this.colorHex,
    this.material,
    this.available = true,
    this.position = 0,
  });

  factory ProductVariant.fromJson(Map<String, dynamic> j) => ProductVariant(
    id: j['id'] as String,
    productId: j['product_id'] as String,
    sku: j['sku'] as String,
    size: j['size'] as String?,
    colorName: j['color_name'] as String?,
    colorHex: j['color_hex'] as String?,
    material: j['material'] as String?,
    available: j['availability'] == 'available',
    position: (j['position'] as num?)?.toInt() ?? 0,
  );

  final String? id;
  final String productId;
  final String sku;
  final String? size;
  final String? colorName;
  final String? colorHex;
  final String? material;
  final bool available;
  final int position;

  String get label => [size, colorName].whereType<String>().where((s) => s.isNotEmpty).join(' · ');

  Map<String, dynamic> toRow() => {
    'product_id': productId,
    'sku': sku,
    'size': size,
    'color_name': colorName,
    'color_hex': colorHex,
    'material': material,
    'availability': available ? 'available' : 'unavailable',
    'position': position,
  };
}

class ProductMedia {
  const ProductMedia({
    required this.id,
    required this.productId,
    required this.kind,
    required this.path,
    required this.position,
    this.variantId,
    this.altText,
  });

  factory ProductMedia.fromJson(Map<String, dynamic> j) => ProductMedia(
    id: j['id'] as String,
    productId: j['product_id'] as String,
    variantId: j['variant_id'] as String?,
    kind: MediaKind.parse(j['kind'] as String),
    path: j['path'] as String,
    altText: j['alt_text'] as String?,
    position: (j['position'] as num?)?.toInt() ?? 0,
  );

  final String id;
  final String productId;
  final String? variantId;
  final MediaKind kind;
  final String path;
  final String? altText;
  final int position;
}

/// Accès au catalogue. Les droits sont vérifiés par la base (RLS, catalog.manage).
class CatalogRepository {
  CatalogRepository(this._client);

  final SupabaseClient _client;

  String publicUrl(String path) => _client.storage.from(catalogBucket).getPublicUrl(path);

  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } catch (e) {
      throw mapCatalogError(e);
    }
  }

  // --- Catégories -------------------------------------------------------------
  Future<List<CatalogCategory>> listCategories() => _guard(() async {
    final rows = await _client
        .from('categories')
        .select('id, parent_id, slug, name, description, position, status')
        .order('position')
        .order('name');
    return rows.map(CatalogCategory.fromJson).toList();
  });

  Future<void> saveCategory({
    String? id,
    required String name,
    required String slug,
    required PublicationStatus status,
    String? parentId,
    String? description,
    int position = 0,
  }) => _guard(() async {
    final row = {
      'name': name.trim(),
      'slug': slug,
      'status': status.name,
      'parent_id': parentId,
      'description': (description?.trim().isEmpty ?? true) ? null : description!.trim(),
      'position': position,
    };
    if (id == null) {
      await _client.from('categories').insert(row);
    } else {
      await _client.from('categories').update(row).eq('id', id);
    }
  });

  // --- Produits ---------------------------------------------------------------
  Future<List<ProductSummary>> listProducts({String search = '', PublicationStatus? status}) => _guard(() async {
    var query = _client
        .from('products')
        .select('id, slug, name, status, categories(name), product_media(path, position), product_variants(count)');
    if (status != null) query = query.eq('status', status.name);
    if (search.trim().isNotEmpty) {
      query = query.textSearch('search', search.trim(), type: TextSearchType.websearch, config: 'french');
    }
    final rows = await query
        .order('position')
        .order('name')
        .order('position', referencedTable: 'product_media')
        .limit(1, referencedTable: 'product_media')
        .limit(200);
    return rows.map(ProductSummary.fromJson).toList();
  });

  Future<ProductDetail> getProduct(String id) => _guard(() async {
    final row = await _client
        .from('products')
        .select('id, category_id, slug, name, description, product_kind, position, status')
        .eq('id', id)
        .single();
    return ProductDetail.fromJson(row);
  });

  Future<String> createProduct(ProductDetail p) => _guard(() async {
    final row = await _client.from('products').insert({...p.toRow(), 'status': 'draft'}).select('id').single();
    return row['id'] as String;
  });

  Future<void> updateProduct(String id, Map<String, dynamic> patch) => _guard(() async {
    await _client.from('products').update(patch).eq('id', id);
  });

  Future<void> setProductStatus(String id, PublicationStatus status) => updateProduct(id, {'status': status.name});

  /// Seuls les brouillons se suppriment ; faux si la base a refusé (produit publié).
  Future<bool> deleteDraftProduct(String id) => _guard(() async {
    final rows = await _client.from('products').delete().eq('id', id).select('id');
    return rows.isNotEmpty;
  });

  // --- Variantes --------------------------------------------------------------
  Future<List<ProductVariant>> listVariants(String productId) => _guard(() async {
    final rows = await _client
        .from('product_variants')
        .select('id, product_id, sku, size, color_name, color_hex, material, availability, position')
        .eq('product_id', productId)
        .isFilter('archived_at', null)
        .order('position');
    return rows.map(ProductVariant.fromJson).toList();
  });

  Future<void> saveVariant(ProductVariant v) => _guard(() async {
    if (v.id == null) {
      await _client.from('product_variants').insert(v.toRow());
    } else {
      await _client.from('product_variants').update(v.toRow()).eq('id', v.id!);
    }
  });

  Future<void> archiveVariant(String id) => _guard(() async {
    await _client
        .from('product_variants')
        .update({'archived_at': DateTime.now().toUtc().toIso8601String()})
        .eq('id', id);
  });

  // --- Médias -----------------------------------------------------------------
  Future<List<ProductMedia>> listMedia(String productId) => _guard(() async {
    final rows = await _client
        .from('product_media')
        .select('id, product_id, variant_id, kind, path, alt_text, position')
        .eq('product_id', productId)
        .order('position');
    return rows.map(ProductMedia.fromJson).toList();
  });

  Future<void> uploadMedia({
    required String productId,
    required Uint8List bytes,
    required String extension,
    required MediaKind kind,
    required int position,
    String? variantId,
    String? altText,
  }) => _guard(() async {
    final ext = extension.toLowerCase();
    final path = 'products/$productId/${_randomId()}.$ext';
    final contentType = switch (ext) {
      'png' => 'image/png',
      'webp' => 'image/webp',
      'glb' => 'model/gltf-binary',
      _ => 'image/jpeg',
    };
    await _client.storage
        .from(catalogBucket)
        .uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(contentType: contentType, cacheControl: '31536000'),
        );
    try {
      await _client.from('product_media').insert({
        'product_id': productId,
        'variant_id': variantId,
        'kind': kind.db,
        'path': path,
        'alt_text': altText,
        'position': position,
      });
    } catch (_) {
      await _client.storage.from(catalogBucket).remove([path]);
      rethrow;
    }
  });

  Future<void> swapMediaPositions(ProductMedia a, ProductMedia b) => _guard(() async {
    await _client.from('product_media').update({'position': b.position}).eq('id', a.id);
    await _client.from('product_media').update({'position': a.position}).eq('id', b.id);
  });

  Future<void> deleteMedia(ProductMedia m) => _guard(() async {
    await _client.from('product_media').delete().eq('id', m.id);
    await _client.storage.from(catalogBucket).remove([m.path]);
  });

  static String _randomId() {
    final r = Random.secure();
    return List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }
}

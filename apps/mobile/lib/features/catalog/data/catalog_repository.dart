import 'dart:math';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/catalog_helpers.dart';

const catalogBucket = 'catalog-public';

/// Boutique de BurkiBuy (identifiant fixe, migration 20261225090000).
const platformShopId = '00000000-0000-4000-8000-000000000001';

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
    // Compte suspendu (lot 8.4) : le message du serveur s'adresse directement au client.
    if (e.code == '42501' && e.message.startsWith('Votre compte est suspendu')) return CatalogFailure(e.message);
    // Règles métier de nos fonctions : message en français écrit pour la personne.
    if (e.code == '22023' || e.code == 'P0002') return CatalogFailure(e.message);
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

/// Marque d'un article. Sans [id] : proposée par le vendeur à l'enregistrement.
class Brand {
  const Brand({
    this.id,
    required this.name,
    this.slug = '',
    this.logoPath,
    this.position = 0,
    this.pending = false,
    this.visible = true,
    this.products = 0,
    this.shopName,
  });

  factory Brand.fromJson(Map<String, dynamic> j) => Brand(
    id: j['id'] as String,
    name: j['name'] as String,
    slug: j['slug'] as String? ?? '',
    logoPath: j['logo_path'] as String?,
    position: (j['position'] as num?)?.toInt() ?? 0,
    pending: j['pending'] == true,
    visible: (j['status'] ?? 'published') == 'published',
    products: (j['products'] as num?)?.toInt() ?? 0,
    shopName: j['shop'] as String?,
  );

  final String? id;
  final String name;
  final String slug;
  final String? logoPath;
  final int position;

  /// Proposée par un vendeur, pas encore vérifiée par BurkiBuy.
  final bool pending;
  final bool visible;
  final int products;
  final String? shopName;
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
    this.colorCount = 0,
    this.sizeCount = 0,
    this.priceFcfa,
    this.promoFcfa,
    this.stock,
    this.categoryId,
    this.shopId = '',
    this.shopName = 'BurkiBuy',
    this.canEdit = true,
    this.withdrawn = false,
  });

  /// Ligne de `admin_list_products`.
  factory ProductSummary.fromList(Map<String, dynamic> j) => ProductSummary(
    id: j['id'] as String,
    slug: j['slug'] as String,
    name: j['name'] as String,
    status: PublicationStatus.parse(j['status'] as String),
    categoryName: j['category'] as String?,
    thumbPath: j['thumb'] as String?,
    colorCount: (j['colors'] as num).toInt(),
    sizeCount: (j['sizes'] as num).toInt(),
    priceFcfa: (j['price_fcfa'] as num?)?.toInt(),
    promoFcfa: (j['promo_price_fcfa'] as num?)?.toInt(),
    stock: (j['available'] as num).toInt(),
    categoryId: j['category_id'] as String?,
    shopId: j['shop_id'] as String,
    shopName: j['shop_name'] as String,
    canEdit: j['can_edit'] == true,
    withdrawn: j['withdrawn'] == true,
  );

  final String id;
  final String slug;
  final String name;
  final PublicationStatus status;

  /// Boutique ; un article de vendeur ne se modifie que si le réglage l'ouvre à l'équipe.
  final String shopId;
  final String shopName;
  final bool canEdit;

  /// Retiré de la vente par BurkiBuy.
  final bool withdrawn;
  final String? categoryName;
  final String? thumbPath;
  final int colorCount;
  final int sizeCount;

  /// « 3 couleurs · 5 tailles ».
  String get optionsLabel {
    final c = colorCount == 0 ? 'couleur unique' : '$colorCount couleur${colorCount > 1 ? 's' : ''}';
    final z = sizeCount == 0 ? 'taille unique' : '$sizeCount taille${sizeCount > 1 ? 's' : ''}';
    return '$c · $z';
  }

  /// Prix de l'article, prix promo en cours (l'ancien prix s'affiche barré), stock disponible (console v3).
  final int? priceFcfa;
  final int? promoFcfa;
  final int? stock;
  final String? categoryId;
}

class ProductDetail {
  const ProductDetail({
    required this.id,
    required this.slug,
    required this.name,
    required this.status,
    this.categoryId,
    this.brand,
    this.description,
    this.productKind,
    this.position = 0,
    this.priceFcfa,
    this.promoPriceFcfa,
    this.promoStartsAt,
    this.promoEndsAt,
  });

  factory ProductDetail.fromJson(Map<String, dynamic> j) => ProductDetail(
    id: j['id'] as String,
    categoryId: j['category_id'] as String?,
    brand: j['brands'] is Map<String, dynamic> ? Brand.fromJson(j['brands'] as Map<String, dynamic>) : null,
    slug: j['slug'] as String,
    name: j['name'] as String,
    description: j['description'] as String?,
    productKind: j['product_kind'] as String?,
    position: (j['position'] as num?)?.toInt() ?? 0,
    status: PublicationStatus.parse(j['status'] as String),
    priceFcfa: (j['price_fcfa'] as num?)?.toInt(),
    promoPriceFcfa: (j['promo_price_fcfa'] as num?)?.toInt(),
    promoStartsAt: j['promo_starts_at'] == null ? null : DateTime.parse(j['promo_starts_at'] as String),
    promoEndsAt: j['promo_ends_at'] == null ? null : DateTime.parse(j['promo_ends_at'] as String),
  );

  final String id;
  final String? categoryId;
  final Brand? brand;
  final String slug;
  final String name;
  final String? description;
  final String? productKind;
  final int position;
  final PublicationStatus status;

  /// Prix de vente et promotion (lot 7.1, D20) ; null : article non vendable.
  final int? priceFcfa;
  final int? promoPriceFcfa;
  final DateTime? promoStartsAt;
  final DateTime? promoEndsAt;

  Map<String, dynamic> toRow() => {
    'category_id': categoryId,
    'brand_id': brand?.id,
    'slug': slug,
    'name': name.trim(),
    'description': (description?.trim().isEmpty ?? true) ? null : description!.trim(),
    'product_kind': (productKind?.trim().isEmpty ?? true) ? null : productKind!.trim(),
    'position': position,
    'price_fcfa': priceFcfa,
    'promo_price_fcfa': promoPriceFcfa,
    'promo_starts_at': promoStartsAt?.toUtc().toIso8601String(),
    'promo_ends_at': promoEndsAt?.toUtc().toIso8601String(),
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
    this.priceFcfa,
    this.promoPriceFcfa,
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
    priceFcfa: (j['price_fcfa'] as num?)?.toInt(),
    promoPriceFcfa: (j['promo_price_fcfa'] as num?)?.toInt(),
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

  /// Prix et promotion propres à la variante (sinon ceux de l'article).
  final int? priceFcfa;
  final int? promoPriceFcfa;

  /// Copie avec une autre disponibilité (le reste, prix compris, est conservé).
  ProductVariant withAvailability(bool on) => ProductVariant(
    id: id,
    productId: productId,
    sku: sku,
    size: size,
    colorName: colorName,
    colorHex: colorHex,
    material: material,
    available: on,
    position: position,
    priceFcfa: priceFcfa,
    promoPriceFcfa: promoPriceFcfa,
  );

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
    'price_fcfa': priceFcfa,
    'promo_price_fcfa': promoPriceFcfa,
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
        .order('position', ascending: true)
        .order('name', ascending: true);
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

  // --- Marques ----------------------------------------------------------------
  /// Marques en ligne, et celles que la boutique du vendeur a proposées.
  Future<List<Brand>> listBrands() => _guard(() async {
    final rows = await _client
        .from('brands')
        .select('id, name, slug, pending')
        .or('status.eq.published,pending.eq.true')
        .order('name', ascending: true)
        .limit(2000);
    return rows.map(Brand.fromJson).toList();
  });

  /// Marque proposée par le vendeur ; si elle existe déjà, le serveur rend celle de la liste.
  Future<Brand> proposeBrand(String name) => _guard(() async {
    final r = await _client.rpc<Map<String, dynamic>>('propose_brand', params: {'p_name': name});
    return Brand.fromJson(r);
  });

  /// Toutes les marques, à vérifier d'abord (équipe).
  Future<List<Brand>> adminBrands() => _guard(() async {
    final rows = await _client.rpc<List<dynamic>>('admin_brands');
    return rows.cast<Map<String, dynamic>>().map(Brand.fromJson).toList();
  });

  /// Dépose le logo d'une marque (même dossier que la console Web) ; renvoie son chemin.
  Future<String> uploadBrandLogo(Uint8List bytes) => _guard(() async {
    // Le format est lu dans le fichier : le sélecteur de photos peut le changer en réduisant l'image.
    final (ext, type) = switch (bytes) {
      [0x89, 0x50, 0x4E, 0x47, ...] => ('png', 'image/png'),
      [0xFF, 0xD8, 0xFF, ...] => ('jpg', 'image/jpeg'),
      [0x52, 0x49, 0x46, 0x46, _, _, _, _, 0x57, 0x45, 0x42, 0x50, ...] => ('webp', 'image/webp'),
      _ => throw const CatalogFailure('Choisissez une image JPEG, PNG ou WebP.'),
    };
    final path = 'marques/${_randomId()}.$ext';
    await _client.storage
        .from(catalogBucket)
        .uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(contentType: type, cacheControl: '31536000'),
        );
    return path;
  });

  /// [logo] : null, le logo ne change pas ; chemin vide de l'enregistrement, il est retiré.
  Future<void> saveBrand({String? id, required String name, bool visible = true, ({String? path})? logo}) =>
      _guard(() async {
        if (id != null) {
          await _client
              .from('brands')
              .update({
                'name': name.trim(),
                'status': visible ? 'published' : 'draft',
                if (logo != null) 'logo_path': logo.path,
              })
              .eq('id', id);
          return;
        }
        final slug = slugify(name);
        await _client.from('brands').insert({
          'name': name.trim(),
          'slug': slug.isEmpty ? 'marque-${_randomId().substring(0, 6)}' : slug,
          'status': 'published',
          'logo_path': ?logo?.path,
        });
      });

  /// [action] : accept, refuse (avec [reason]) ou merge (vers [into]).
  Future<void> decideBrand(String id, String action, {String? name, String? into, String? reason}) => _guard(
    () => _client.rpc<dynamic>(
      'admin_decide_brand',
      params: {'p_id': id, 'p_action': action, 'p_name': name, 'p_into': into, 'p_reason': reason},
    ),
  );

  // --- Produits ---------------------------------------------------------------
  /// Lot C6 : publier, passer en brouillon, archiver, restaurer, supprimer, changer de catégorie ou dupliquer plusieurs articles.
  /// Renvoie le nombre d'articles traités et les articles sans prix non publiés.
  Future<({int done, int archived, List<String> skipped})> bulkProducts(
    List<String> ids,
    String action, {
    String? categoryId,
  }) => _guard(() async {
    final r = await _client.rpc<Map<String, dynamic>>(
      'admin_bulk_products',
      params: {'p_ids': ids, 'p_action': action, 'p_category_id': categoryId},
    );
    return (
      done: (r['done'] as num).toInt(),
      archived: (r['archived'] as num? ?? 0).toInt(),
      skipped: [for (final s in (r['skipped'] as List? ?? const [])) s.toString()],
    );
  });

  /// Articles de toutes les boutiques (lot 2) ; `canEdit` dit si l'équipe peut y toucher.
  Future<List<ProductSummary>> listProducts({
    String search = '',
    PublicationStatus? status,
    String sort = 'recent',
    bool platform = false,
  }) => _guard(() async {
    final r = await _client.rpc<Map<String, dynamic>>(
      'admin_list_products',
      params: {
        'p_search': search.trim().isEmpty ? null : search.trim(),
        'p_status': status?.name ?? 'all',
        'p_sort': sort,
        if (platform) 'p_shop_ids': [platformShopId],
        'p_limit': 200,
      },
    );
    return [for (final i in (r['items'] as List).cast<Map<String, dynamic>>()) ProductSummary.fromList(i)];
  });

  /// Ce que fera une suppression en groupe : un article déjà vendu ou acheté est archivé, pas effacé.
  Future<({int deleted, int archived, int kept})> deletePreview(List<String> ids) => _guard(() async {
    final r = await _client.rpc<Map<String, dynamic>>('products_delete_preview', params: {'p_ids': ids});
    int n(String k) => (r[k] as num).toInt();
    return (deleted: n('deleted'), archived: n('archived'), kept: n('kept'));
  });

  Future<ProductDetail> getProduct(String id) => _guard(() async {
    final row = await _client
        .from('products')
        .select(
          'id, category_id, slug, name, description, product_kind, position, status, '
          'price_fcfa, promo_price_fcfa, promo_starts_at, promo_ends_at, brands(id, name, pending)',
        )
        .eq('id', id)
        .single();
    return ProductDetail.fromJson(row);
  });

  Future<String> createProduct(ProductDetail p) => _guard(() async {
    final row = await _client.from('products').insert({...p.toRow(), 'status': 'draft'}).select('id').single();
    return row['id'] as String;
  });

  /// Couleurs, tailles, prix par taille et stock d'un article (D73).
  Future<ProductOptions> productOptions(String productId) => _guard(() async {
    final r = await _client.rpc<Map<String, dynamic>>('product_options', params: {'p_product_id': productId});
    return ProductOptions.fromJson(r);
  });

  /// Enregistre couleurs, tailles et prix par taille ; le serveur tient les combinaisons couleur × taille.
  Future<ProductOptions> setProductOptions(
    String productId, {
    required List<ColorOption> colors,
    required List<String> sizes,
    required Map<String, int> sizePrices,
  }) => _guard(() async {
    final r = await _client.rpc<Map<String, dynamic>>(
      'set_product_options',
      params: {
        'p_product_id': productId,
        'p_colors': [for (final c in colors) c.toJson()],
        'p_sizes': sizes,
        'p_size_prices': sizePrices,
      },
    );
    return ProductOptions.fromJson(r);
  });

  /// Choix du client et prix par combinaison (B72) ; le serveur tient les combinaisons.
  Future<ProductOptions> setProductChoices(
    String productId, {
    required List<ProductChoice> choices,
    required List<ComboPrice> prices,
  }) => _guard(() async {
    final r = await _client.rpc<Map<String, dynamic>>(
      'set_product_choices',
      params: {
        'p_product_id': productId,
        'p_choices': [for (final c in choices) c.toJson()],
        'p_prices': [for (final c in prices) c.toJson()],
      },
    );
    return ProductOptions.fromJson(r);
  });

  /// Caractéristiques affichées sur la fiche (B72).
  Future<void> setProductFeatures(String productId, List<ProductFeature> features) => _guard(
    () => _client.rpc<dynamic>(
      'set_product_features',
      params: {
        'p_product_id': productId,
        'p_features': [for (final f in features) f.toJson()],
      },
    ),
  );

  /// Modèle d'un type de produit : choix et caractéristiques proposés (B72).
  Future<TypeTemplate> categoryTemplate(String categoryId) => _guard(() async {
    final r = await _client.rpc<Map<String, dynamic>>('category_template', params: {'p_category_id': categoryId});
    return TypeTemplate.fromJson(r);
  });

  /// Console : enregistre le modèle d'un type de produit.
  Future<TypeTemplate> saveCategoryTemplate(String categoryId, TypeTemplate t) => _guard(() async {
    final r = await _client.rpc<Map<String, dynamic>>(
      'admin_save_category_template',
      params: {'p_category_id': categoryId, 'p_template': t.toJson()},
    );
    return TypeTemplate.fromJson(r);
  });

  /// Console : le type reprend le modèle de sa catégorie.
  Future<TypeTemplate> resetCategoryTemplate(String categoryId) => _guard(() async {
    final r = await _client.rpc<Map<String, dynamic>>(
      'admin_reset_category_template',
      params: {'p_category_id': categoryId},
    );
    return TypeTemplate.fromJson(r);
  });

  /// Nouvel article (brouillon) avec choix, prix par combinaison, caractéristiques et stock de départ, en une
  /// transaction. [colors], [sizes] et [sizePrices] : saisie d'avant B72.
  Future<String> createProductFull(
    ProductDetail p, {
    List<ColorOption> colors = const [],
    List<String> sizes = const [],
    Map<String, int> sizePrices = const {},
    List<ProductChoice>? choices,
    List<ComboPrice> prices = const [],
    List<ProductFeature>? features,
    int stock = 0,
    int threshold = 0,
    String? shopId,
  }) => _guard(() async {
    final r = await _client.rpc<Map<String, dynamic>>(
      'create_product_full',
      params: {
        // Vendeur : sa boutique ; l'adresse web est alors choisie par le serveur.
        'p_product': {
          ...(shopId == null ? p.toRow() : ({...p.toRow(), 'shop_id': shopId}..remove('slug'))),
          if (choices != null) 'choices': [for (final c in choices) c.toJson()],
          if (choices != null) 'prices': [for (final c in prices) c.toJson()],
          if (features != null) 'features': [for (final f in features) f.toJson()],
        },
        'p_colors': [for (final c in colors) c.toJson()],
        'p_sizes': sizes,
        'p_size_prices': sizePrices,
        'p_stock': stock,
        'p_threshold': threshold,
      },
    );
    return r['id'] as String;
  });

  /// Photo rattachée à une couleur (null = toutes couleurs).
  Future<void> setMediaColor(String mediaId, String? color) =>
      _guard(() => _client.rpc<dynamic>('set_media_color', params: {'p_media_id': mediaId, 'p_color': color}));

  Future<void> updateProduct(String id, Map<String, dynamic> patch) => _guard(() async {
    // Une ligne écartée par les droits ne renvoie pas d'erreur : sans ligne en retour, rien n'est enregistré (B96).
    final rows = await _client.from('products').update(patch).eq('id', id).select('id');
    if (rows.isEmpty) {
      throw const CatalogFailure(
        'Cet article appartient à une boutique : seul son vendeur peut le modifier. Pour l’ouvrir à l’équipe, '
        'activez « L’équipe modifie leurs articles » dans Place de marché.',
      );
    }
  });

  /// Article d'un vendeur : passe par la fonction qui contrôle sa boutique (nom, description, catégorie, prix, état).
  Future<void> saveShopProduct(String id, ProductDetail p, {PublicationStatus? status}) => _guard(() async {
    final changes = p.toRow()
      ..removeWhere((k, _) => const {'slug', 'product_kind', 'position'}.contains(k))
      ..addAll({'status': ?status?.name});
    await _client.rpc<dynamic>('save_shop_product', params: {'p_product_id': id, 'p_changes': changes});
  });

  Future<void> deleteShopProduct(String id) =>
      _guard(() => _client.rpc<dynamic>('delete_shop_product', params: {'p_product_id': id}));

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
        .select(
          'id, product_id, sku, size, color_name, color_hex, material, availability, position, price_fcfa, promo_price_fcfa',
        )
        .eq('product_id', productId)
        .isFilter('archived_at', null)
        .order('position', ascending: true);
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
        .order('position', ascending: true);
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

  /// Suppression de plusieurs photos en une opération serveur, puis effacement de leurs fichiers.
  Future<int> deleteMediaMany(String productId, List<String> ids) => _guard(() async {
    final r = await _client.rpc<Map<String, dynamic>>(
      'admin_delete_media',
      params: {'p_product_id': productId, 'p_ids': ids},
    );
    final paths = [for (final p in (r['paths'] as List? ?? const [])) p as String];
    if (paths.isNotEmpty) await _client.storage.from(catalogBucket).remove(paths);
    return (r['deleted'] as num).toInt();
  });

  /// Nouvel ordre de toutes les photos (glisser-déposer) : la première sert de vignette.
  Future<void> reorderMedia(String productId, List<String> ids) =>
      _guard(() => _client.rpc<dynamic>('admin_reorder_media', params: {'p_product_id': productId, 'p_ids': ids}));

  Future<void> deleteMedia(ProductMedia m) => _guard(() async {
    await _client.from('product_media').delete().eq('id', m.id);
    await _client.storage.from(catalogBucket).remove([m.path]);
  });

  static String _randomId() {
    final r = Random.secure();
    return List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }
}

// --- Stock (lot 3.4) -----------------------------------------------------------
enum StockAlert {
  shortage('Articles à commander'),
  out('Rupture'),
  reorder('À réapprovisionner'),
  ok('OK');

  const StockAlert(this.label);
  final String label;
}

/// Stock d'un article (D73) : un stock global, quelles que soient la couleur et la taille commandées.
class StockRow {
  const StockRow({
    required this.productId,
    required this.productName,
    required this.onHand,
    required this.reserved,
    required this.available,
    required this.threshold,
    required this.alert,
    this.thumbPath,
    this.colors = 0,
    this.sizes = 0,
  });

  factory StockRow.fromJson(Map<String, dynamic> j) => StockRow(
    productId: j['product_id'] as String,
    productName: j['product_name'] as String,
    thumbPath: j['thumb_path'] as String?,
    colors: (j['colors'] as num? ?? 0).toInt(),
    sizes: (j['sizes'] as num? ?? 0).toInt(),
    onHand: (j['on_hand'] as num).toInt(),
    reserved: (j['reserved'] as num).toInt(),
    available: (j['available'] as num).toInt(),
    threshold: (j['reorder_threshold'] as num).toInt(),
    alert: StockAlert.values.byName(j['alert'] as String),
  );

  final String productId;
  final String productName;
  final String? thumbPath;
  final int colors;
  final int sizes;
  final int onHand;
  final int reserved;
  final int available;
  final int threshold;
  final StockAlert alert;

  /// « 3 couleurs · 5 tailles », « 2 couleurs · taille unique ».
  String get optionsLabel {
    final c = colors == 0 ? 'couleur unique' : '$colors couleur${colors > 1 ? 's' : ''}';
    final z = sizes == 0 ? 'taille unique' : '$sizes taille${sizes > 1 ? 's' : ''}';
    return '$c · $z';
  }
}

class StockMovement {
  const StockMovement({
    required this.kind,
    required this.quantity,
    required this.onHandAfter,
    required this.reservedAfter,
    required this.createdAt,
    this.note,
    this.actorName,
    this.orderNumber,
    this.variantLabel,
  });

  factory StockMovement.fromJson(Map<String, dynamic> j) => StockMovement(
    orderNumber: j['order_number'] as String?,
    variantLabel: j['variant_label'] as String?,
    kind: j['kind'] as String,
    quantity: (j['quantity'] as num).toInt(),
    onHandAfter: (j['on_hand_after'] as num).toInt(),
    reservedAfter: (j['reserved_after'] as num).toInt(),
    note: j['note'] as String?,
    actorName: j['actor_name'] as String?,
    createdAt: DateTime.parse(j['created_at'] as String),
  );

  final String kind;
  final int quantity;
  final int onHandAfter;
  final int reservedAfter;
  final String? note;
  final String? actorName;
  final String? orderNumber;
  final String? variantLabel;
  final DateTime createdAt;

  String get label => switch (kind) {
    'receipt' => 'Entrée',
    'adjustment' => 'Inventaire',
    'reservation' => 'Réservation',
    'release' => 'Libération',
    'consumption' => 'Sortie production',
    _ => kind,
  };
}

/// Stock des articles (un stock global par article, D73) : fonctions serveur (stock.read / stock.manage).
class StockRepository {
  StockRepository(this._client);

  final SupabaseClient _client;

  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on PostgrestException catch (e) {
      // Messages métier en français levés par les fonctions (22023, P0002).
      if (e.code == '22023' || e.code == 'P0002') throw CatalogFailure(e.message);
      throw mapCatalogError(e);
    } catch (e) {
      throw mapCatalogError(e);
    }
  }

  Future<List<StockRow>> overview({String search = '', bool alertOnly = false}) => _guard(() async {
    final rows = await _client.rpc<List<dynamic>>(
      'stock_overview',
      params: {'p_search': search.trim().isEmpty ? null : search.trim(), 'p_alert_only': alertOnly},
    );
    return rows.cast<Map<String, dynamic>>().map(StockRow.fromJson).toList();
  });

  Future<void> receive(String productId, int quantity, String? note) => _guard(
    () => _client.rpc<dynamic>(
      'stock_receive',
      params: {'p_product_id': productId, 'p_quantity': quantity, 'p_note': note},
    ),
  );

  Future<void> count(String productId, int counted, String? note) => _guard(
    () =>
        _client.rpc<dynamic>('stock_count', params: {'p_product_id': productId, 'p_counted': counted, 'p_note': note}),
  );

  /// Plusieurs articles en une transaction : entrée (+quantité) ou quantité fixée (inventaire).
  Future<int> applyMany(List<({String productId, bool add, int quantity})> items, {String? note}) => _guard(() async {
    final n = await _client.rpc<dynamic>(
      'stock_apply_many',
      params: {
        'p_items': [
          for (final i in items) {'product_id': i.productId, 'mode': i.add ? 'add' : 'set', 'quantity': i.quantity},
        ],
        'p_note': note,
      },
    );
    return (n as num).toInt();
  });

  Future<void> setThreshold(String productId, int threshold) => _guard(
    () => _client.rpc<dynamic>('stock_set_threshold', params: {'p_product_id': productId, 'p_threshold': threshold}),
  );

  Future<List<StockMovement>> history(String productId) => _guard(() async {
    final rows = await _client.rpc<List<dynamic>>('stock_history', params: {'p_product_id': productId, 'p_limit': 50});
    return rows.cast<Map<String, dynamic>>().map(StockMovement.fromJson).toList();
  });
}

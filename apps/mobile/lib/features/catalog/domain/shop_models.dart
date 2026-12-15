/// Catalogue tel que vu par le client (lot 3.3). Sérialisable pour la consultation
/// hors connexion : la dernière version chargée est conservée sur le téléphone.
library;

import 'catalog_helpers.dart';

class ShopCategory {
  const ShopCategory({required this.id, required this.slug, required this.name, this.parentId, this.position = 0});

  factory ShopCategory.fromJson(Map<String, dynamic> j) => ShopCategory(
    id: j['id'] as String,
    parentId: j['parent_id'] as String?,
    slug: j['slug'] as String,
    name: j['name'] as String,
    position: (j['position'] as num?)?.toInt() ?? 0,
  );

  final String id;
  final String? parentId;
  final String slug;
  final String name;
  final int position;

  Map<String, dynamic> toJson() => {'id': id, 'parent_id': parentId, 'slug': slug, 'name': name, 'position': position};
}

class ShopVariant {
  const ShopVariant({
    required this.id,
    required this.sku,
    this.size,
    this.colorName,
    this.colorHex,
    this.material,
    this.available = true,
    this.position = 0,
    this.priceFcfa,
    this.promoPriceFcfa,
  });

  factory ShopVariant.fromJson(Map<String, dynamic> j) => ShopVariant(
    id: j['id'] as String,
    sku: j['sku'] as String,
    size: j['size'] as String?,
    colorName: j['color_name'] as String?,
    colorHex: j['color_hex'] as String?,
    material: j['material'] as String?,
    available: (j['availability'] ?? 'available') == 'available',
    position: (j['position'] as num?)?.toInt() ?? 0,
    priceFcfa: (j['price_fcfa'] as num?)?.toInt(),
    promoPriceFcfa: (j['promo_price_fcfa'] as num?)?.toInt(),
  );

  final String id;
  final String sku;
  final String? size;
  final String? colorName;
  final String? colorHex;
  final String? material;
  final bool available;
  final int position;

  /// Prix propre à la variante (sinon celui de l'article) et promotion propre (lot 7.1).
  final int? priceFcfa;
  final int? promoPriceFcfa;

  Map<String, dynamic> toJson() => {
    'id': id,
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

/// Prix affiché d'une variante : normal, actuel (promotion comprise), promotion en cours.
/// Même règle que le serveur (private.variant_price) ; le serveur reste seul juge à la commande.
typedef ShopPrice = ({int regular, int current, bool onPromo});

extension ShopPriceX on ShopPrice {
  /// Réduction en pourcentage, arrondie (ex. 20 pour −20 %).
  int get discountPercent => onPromo && regular > 0 ? ((regular - current) * 100 / regular).round() : 0;
}

class ShopMedia {
  const ShopMedia({
    required this.id,
    required this.kind,
    required this.path,
    this.variantId,
    this.altText,
    this.position = 0,
  });

  factory ShopMedia.fromJson(Map<String, dynamic> j) => ShopMedia(
    id: j['id'] as String,
    variantId: j['variant_id'] as String?,
    kind: MediaKind.parse(j['kind'] as String),
    path: j['path'] as String,
    altText: j['alt_text'] as String?,
    position: (j['position'] as num?)?.toInt() ?? 0,
  );

  final String id;
  final String? variantId;
  final MediaKind kind;
  final String path;
  final String? altText;
  final int position;

  Map<String, dynamic> toJson() => {
    'id': id,
    'variant_id': variantId,
    'kind': kind.db,
    'path': path,
    'alt_text': altText,
    'position': position,
  };
}

/// Couleur proposée sur la fiche produit.
typedef ShopColor = ({String name, String? hex});

class ShopProduct {
  const ShopProduct({
    required this.id,
    required this.slug,
    required this.name,
    this.description,
    this.categoryId,
    this.position = 0,
    this.variants = const [],
    this.media = const [],
    this.priceFcfa,
    this.promoPriceFcfa,
    this.promoStartsAt,
    this.promoEndsAt,
    this.publishedAt,
  });

  factory ShopProduct.fromJson(Map<String, dynamic> j) {
    final variants =
        (j['product_variants'] as List<dynamic>? ?? const [])
            .cast<Map<String, dynamic>>()
            .where((v) => v['archived_at'] == null)
            .map(ShopVariant.fromJson)
            .toList()
          ..sort((a, b) => a.position.compareTo(b.position));
    final media =
        (j['product_media'] as List<dynamic>? ?? const []).cast<Map<String, dynamic>>().map(ShopMedia.fromJson).toList()
          ..sort((a, b) => a.position.compareTo(b.position));
    return ShopProduct(
      id: j['id'] as String,
      slug: j['slug'] as String,
      name: j['name'] as String,
      description: j['description'] as String?,
      categoryId: j['category_id'] as String?,
      position: (j['position'] as num?)?.toInt() ?? 0,
      variants: variants,
      media: media,
      priceFcfa: (j['price_fcfa'] as num?)?.toInt(),
      promoPriceFcfa: (j['promo_price_fcfa'] as num?)?.toInt(),
      promoStartsAt: j['promo_starts_at'] == null ? null : DateTime.parse(j['promo_starts_at'] as String),
      promoEndsAt: j['promo_ends_at'] == null ? null : DateTime.parse(j['promo_ends_at'] as String),
      publishedAt: j['published_at'] == null ? null : DateTime.parse(j['published_at'] as String),
    );
  }

  final String id;
  final String slug;
  final String name;
  final String? description;
  final String? categoryId;
  final int position;
  final List<ShopVariant> variants;
  final List<ShopMedia> media;

  /// Prix de l'article et promotion (lot 7.1) ; null : article non vendable.
  final int? priceFcfa;
  final int? promoPriceFcfa;
  final DateTime? promoStartsAt;
  final DateTime? promoEndsAt;

  /// Date de publication (section « Nouveautés »).
  final DateTime? publishedAt;

  /// Une variante disponible est en promotion à l'instant [at].
  bool onPromo(DateTime at) => variants.any((v) => v.available && (priceOf(v, at)?.onPromo ?? false));

  bool promoWindowOpen(DateTime at) =>
      (promoStartsAt == null || !promoStartsAt!.isAfter(at)) && (promoEndsAt == null || promoEndsAt!.isAfter(at));

  /// Prix d'une variante à l'instant [at] (null : pas de prix).
  ShopPrice? priceOf(ShopVariant v, DateTime at) {
    final regular = v.priceFcfa ?? priceFcfa;
    if (regular == null) return null;
    final promo = v.promoPriceFcfa ?? promoPriceFcfa;
    final onPromo = promo != null && promo < regular && promoWindowOpen(at);
    return (regular: regular, current: onPromo ? promo : regular, onPromo: onPromo);
  }

  /// Prix « à partir de » : la variante disponible la moins chère ; à défaut (article
  /// momentanément indisponible), la moins chère de toutes. Null : article sans prix.
  ShopPrice? fromPrice(DateTime at) {
    ShopPrice? cheapest(Iterable<ShopVariant> vs) {
      ShopPrice? best;
      for (final v in vs) {
        final p = priceOf(v, at);
        if (p != null && (best == null || p.current < best.current)) best = p;
      }
      return best;
    }

    return cheapest(variants.where((v) => v.available)) ?? cheapest(variants);
  }

  bool get isForSale => variants.any((v) => v.available && (v.priceFcfa ?? priceFcfa) != null);

  /// A un prix (même momentanément indisponible) : montré dans la boutique (D20).
  bool get hasPrice => variants.any((v) => (v.priceFcfa ?? priceFcfa) != null);

  /// Prix différents selon la variante (affiché « à partir de »).
  bool get hasVariablePrice =>
      {for (final v in variants.where((v) => v.available)) v.priceFcfa ?? priceFcfa}.length > 1;

  /// Photos affichables (le modèle 3D est réservé à l'aperçu, jalon 5).
  List<ShopMedia> get images => media.where((m) => m.kind != MediaKind.model3d).toList();

  String? get thumbPath => images.isEmpty ? null : images.first.path;

  bool get hasAvailableVariant => variants.any((v) => v.available);

  /// Couleurs distinctes, dans l'ordre des variantes.
  List<ShopColor> get colors {
    final seen = <String>{};
    final out = <ShopColor>[];
    for (final v in variants) {
      final name = v.colorName;
      if (name == null || name.isEmpty || !seen.add(name.toLowerCase())) continue;
      out.add((name: name, hex: v.colorHex));
    }
    return out;
  }

  /// Tailles distinctes, dans l'ordre des variantes.
  List<String> get sizes {
    final seen = <String>{};
    return [
      for (final v in variants)
        if (v.size != null && v.size!.isNotEmpty && seen.add(v.size!.toLowerCase())) v.size!,
    ];
  }

  /// Variante correspondant à une couleur et une taille (null = critère non utilisé).
  ShopVariant? variantFor({String? color, String? size}) {
    for (final v in variants) {
      final colorOk = color == null || (v.colorName ?? '').toLowerCase() == color.toLowerCase();
      final sizeOk = size == null || (v.size ?? '').toLowerCase() == size.toLowerCase();
      if (colorOk && sizeOk) return v;
    }
    return null;
  }

  /// Une taille est proposable pour la couleur choisie si une variante disponible existe.
  bool isSizeAvailable(String size, {String? color}) => variants.any(
    (v) =>
        v.available &&
        (v.size ?? '').toLowerCase() == size.toLowerCase() &&
        (color == null || (v.colorName ?? '').toLowerCase() == color.toLowerCase()),
  );

  /// Photos d'une variante en premier, puis les photos communes.
  List<ShopMedia> imagesFor(String? variantId) {
    if (variantId == null) return images;
    final own = images.where((m) => m.variantId == variantId).toList();
    final common = images.where((m) => m.variantId == null).toList();
    return own.isEmpty ? images : [...own, ...common];
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'slug': slug,
    'name': name,
    'description': description,
    'category_id': categoryId,
    'position': position,
    'product_variants': [for (final v in variants) v.toJson()],
    'product_media': [for (final m in media) m.toJson()],
    'price_fcfa': priceFcfa,
    'promo_price_fcfa': promoPriceFcfa,
    'promo_starts_at': promoStartsAt?.toIso8601String(),
    'promo_ends_at': promoEndsAt?.toIso8601String(),
    'published_at': publishedAt?.toIso8601String(),
  };
}

class ShopCatalog {
  const ShopCatalog({
    required this.categories,
    required this.products,
    required this.fetchedAt,
    this.fromCache = false,
  });

  factory ShopCatalog.fromJson(Map<String, dynamic> j, {bool fromCache = false}) => ShopCatalog(
    categories: (j['categories'] as List<dynamic>).cast<Map<String, dynamic>>().map(ShopCategory.fromJson).toList(),
    products: (j['products'] as List<dynamic>).cast<Map<String, dynamic>>().map(ShopProduct.fromJson).toList(),
    fetchedAt: DateTime.parse(j['fetched_at'] as String),
    fromCache: fromCache,
  );

  final List<ShopCategory> categories;
  final List<ShopProduct> products;
  final DateTime fetchedAt;

  /// Vrai si le catalogue affiché vient du téléphone (pas de réseau).
  final bool fromCache;

  ShopCatalog withSource({required bool fromCache}) =>
      ShopCatalog(categories: categories, products: products, fetchedAt: fetchedAt, fromCache: fromCache);

  ShopProduct? productById(String id) => products.where((p) => p.id == id).firstOrNull;

  ShopCategory? categoryById(String? id) => id == null ? null : categories.where((c) => c.id == id).firstOrNull;

  /// Catégories qui contiennent au moins un produit (raccourcis de l'accueil, pastilles de la boutique).
  List<ShopCategory> get usedCategories {
    final used = products.map((p) => p.categoryId).toSet();
    return categories.where((c) => used.contains(c.id)).toList();
  }

  Map<String, dynamic> toJson() => {
    'categories': [for (final c in categories) c.toJson()],
    'products': [for (final p in products) p.toJson()],
    'fetched_at': fetchedAt.toUtc().toIso8601String(),
  };
}

/// Filtres de la boutique (appliqués sur le téléphone : fonctionnent hors connexion).
/// Tri de la Boutique (lot 7.2).
enum ShopSort {
  relevance('Pertinence'),
  newest('Nouveautés'),
  priceAsc('Prix croissant'),
  priceDesc('Prix décroissant');

  const ShopSort(this.label);
  final String label;
}

class ShopFilter {
  const ShopFilter({
    this.query = '',
    this.categoryId,
    this.size,
    this.color,
    this.availableOnly = false,
    this.promoOnly = false,
    this.sort = ShopSort.relevance,
  });

  final String query;
  final String? categoryId;
  final String? size;
  final String? color;
  final bool availableOnly;

  /// Articles en promotion seulement.
  final bool promoOnly;
  final ShopSort sort;

  bool get hasExtraFilters => size != null || color != null || availableOnly || promoOnly;

  ShopFilter copyWith({
    String? query,
    String? Function()? categoryId,
    String? Function()? size,
    String? Function()? color,
    bool? availableOnly,
    bool? promoOnly,
    ShopSort? sort,
  }) => ShopFilter(
    query: query ?? this.query,
    categoryId: categoryId != null ? categoryId() : this.categoryId,
    size: size != null ? size() : this.size,
    color: color != null ? color() : this.color,
    availableOnly: availableOnly ?? this.availableOnly,
    promoOnly: promoOnly ?? this.promoOnly,
    sort: sort ?? this.sort,
  );

  /// [forSaleOnly] : boutique (D20) — les articles sans prix ne sont pas montrés.
  List<ShopProduct> apply(ShopCatalog catalog, {DateTime? now, bool forSaleOnly = false}) {
    final at = now ?? DateTime.now();
    final words = foldText(query).split(' ').where((w) => w.isNotEmpty).toList();
    final childOf = <String, String?>{for (final c in catalog.categories) c.id: c.parentId};
    bool inCategory(String? id) {
      var current = id;
      for (var depth = 0; current != null && depth < 5; depth++) {
        if (current == categoryId) return true;
        current = childOf[current];
      }
      return false;
    }

    final out = catalog.products.where((p) {
      if (forSaleOnly && !p.hasPrice) return false;
      if (promoOnly && !p.onPromo(at)) return false;
      if (categoryId != null && !inCategory(p.categoryId)) return false;
      if (availableOnly && !p.hasAvailableVariant) return false;
      if (size != null && !p.sizes.any((s) => s.toLowerCase() == size!.toLowerCase())) return false;
      if (color != null && !p.colors.any((c) => c.name.toLowerCase() == color!.toLowerCase())) return false;
      if (words.isEmpty) return true;
      final haystack = foldText('${p.name} ${p.description ?? ''} ${catalog.categoryById(p.categoryId)?.name ?? ''}');
      return words.every(haystack.contains);
    }).toList();
    // Articles sans prix toujours en fin de liste, quel que soit le sens du tri.
    int byPrice(ShopProduct a, ShopProduct b, {required bool asc}) {
      final pa = a.fromPrice(at)?.current, pb = b.fromPrice(at)?.current;
      if (pa == null || pb == null) return (pa == null ? 1 : 0) - (pb == null ? 1 : 0);
      return asc ? pa.compareTo(pb) : pb.compareTo(pa);
    }

    switch (sort) {
      case ShopSort.relevance:
        break;
      case ShopSort.newest:
        final epoch = DateTime.fromMillisecondsSinceEpoch(0);
        out.sort((a, b) => (b.publishedAt ?? epoch).compareTo(a.publishedAt ?? epoch));
      case ShopSort.priceAsc:
        out.sort((a, b) => byPrice(a, b, asc: true));
      case ShopSort.priceDesc:
        out.sort((a, b) => byPrice(a, b, asc: false));
    }
    return out;
  }
}

/// Texte en minuscules, sans accents ni ponctuation : « Écharpe-été » → « echarpe ete ».
String foldText(String input) => slugify(input).replaceAll('-', ' ');

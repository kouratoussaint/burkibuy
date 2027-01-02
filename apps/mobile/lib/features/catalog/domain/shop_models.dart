/// Catalogue tel que vu par le client (lot 3.3). Sérialisable pour la consultation
/// hors connexion : la dernière version chargée est conservée sur le téléphone.
library;

import '../../../core/rules/service_calendar.dart';
import '../../../design_system/components/mm_rich_text.dart';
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
    this.options = const [],
    this.label,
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
    options: parseVariantOptions(j['options']),
    label: j['label'] as String?,
  );

  final String id;
  final String sku;

  /// Combinaison des choix (B72) : « Stockage : 512 Go », « RAM : 12 Go »… et son libellé « 512 Go · 12 Go ».
  final List<VariantOption> options;
  final String? label;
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
    'options': variantOptionsJson(options),
    'label': label,
  };

  /// Valeur de la combinaison pour un choix ; articles d'avant B72 : taille et couleur.
  String? optionOf(String choice) {
    final k = choice.toLowerCase();
    for (final o in options) {
      if (o.name.toLowerCase() == k) return o.value;
    }
    if (options.isNotEmpty) return null;
    return switch (k) {
      'taille' => size,
      'couleur' => colorName,
      _ => null,
    };
  }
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

/// Boutique qui vend l'article, telle que le client la voit (colonnes publiques seulement).
class ShopSeller {
  const ShopSeller({
    required this.id,
    required this.name,
    required this.city,
    this.district,
    this.description,
    this.logoPath,
    this.pickup = false,
    this.cod = false,
    this.returnDays,
    this.verified = false,
    this.isPlatform = false,
    this.pausedUntil,
    this.pauseMessage,
    this.opening,
    this.closedDays,
    this.slug,
  });

  factory ShopSeller.fromJson(Map<String, dynamic> j) => ShopSeller(
    id: j['id'] as String,
    name: j['name'] as String,
    city: j['city'] as String,
    district: j['district'] as String?,
    description: j['description'] as String?,
    logoPath: j['logo_path'] as String?,
    pickup: j['pickup_enabled'] == true,
    cod: j['cod_enabled'] == true,
    returnDays: (j['return_days'] as num?)?.toInt(),
    verified: j['verified_at'] != null,
    isPlatform: j['is_platform'] == true,
    pausedUntil: DateTime.tryParse(j['paused_until'] as String? ?? '')?.toLocal(),
    pauseMessage: j['pause_message'] as String?,
    opening: j['opening'],
    closedDays: j['closed_days'],
    slug: j['slug'] as String?,
  );

  static const columns =
      'slug, paused_until, pause_message, opening, closed_days, id, name, city, district, description, logo_path, pickup_enabled, cod_enabled, return_days, verified_at, is_platform';

  final String id;
  final String name;
  final String city;
  final String? district;
  final String? description;
  final String? logoPath;
  final bool pickup;

  /// Espèces acceptées à la livraison.
  final bool cod;

  /// Délai de retour propre à la boutique ; null : délai commun.
  final int? returnDays;
  final bool verified;

  /// Boutique de BurkiBuy.
  final bool isPlatform;

  /// En pause : articles visibles, sans commande (lot 4).
  final DateTime? pausedUntil;
  final String? pauseMessage;

  /// Horaires et jours fermés, tels que la base les donne.
  final Object? opening;
  final Object? closedDays;

  /// Fin de l'adresse courte de la boutique.
  final String? slug;

  bool get paused => pausedUntil?.isAfter(DateTime.now()) ?? false;

  String get place => [district, city].whereType<String>().where((s) => s.isNotEmpty).join(', ');

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'city': city,
    'district': district,
    'description': description,
    'logo_path': logoPath,
    'pickup_enabled': pickup,
    'cod_enabled': cod,
    'return_days': returnDays,
    'verified_at': verified ? 'oui' : null,
    'is_platform': isPlatform,
    'paused_until': pausedUntil?.toUtc().toIso8601String(),
    'pause_message': pauseMessage,
    'opening': opening,
    'closed_days': closedDays,
    'slug': slug,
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
    this.brand,
    this.brandLogo,
    this.position = 0,
    this.variants = const [],
    this.media = const [],
    this.priceFcfa,
    this.promoPriceFcfa,
    this.promoStartsAt,
    this.promoEndsAt,
    this.publishedAt,
    this.seller,
    this.choices = const [],
    this.features = const [],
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
      brand: switch (j['brands']) {
        {'name': final String name, 'status': 'published'} => name,
        _ => null,
      },
      brandLogo: (j['brands'] as Map?)?['logo_path'] as String?,
      position: (j['position'] as num?)?.toInt() ?? 0,
      variants: variants,
      media: media,
      priceFcfa: (j['price_fcfa'] as num?)?.toInt(),
      promoPriceFcfa: (j['promo_price_fcfa'] as num?)?.toInt(),
      promoStartsAt: j['promo_starts_at'] == null ? null : DateTime.parse(j['promo_starts_at'] as String),
      promoEndsAt: j['promo_ends_at'] == null ? null : DateTime.parse(j['promo_ends_at'] as String),
      publishedAt: j['published_at'] == null ? null : DateTime.parse(j['published_at'] as String),
      seller: j['shops'] is Map<String, dynamic> ? ShopSeller.fromJson(j['shops'] as Map<String, dynamic>) : null,
      choices: [for (final c in (j['choices'] as List? ?? const [])) ProductChoice.fromJson(c as Map<String, dynamic>)],
      features: [
        for (final f in (j['features'] as List? ?? const []))
          if (f is Map<String, dynamic>) ProductFeature.fromJson(f),
      ],
    );
  }

  final String id;
  final String slug;
  final String name;
  final String? description;
  final String? categoryId;

  /// Marque acceptée par BurkiBuy.
  final String? brand;
  final String? brandLogo;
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

  /// Boutique qui vend l'article.
  final ShopSeller? seller;

  /// Choix du client et caractéristiques (B72).
  final List<ProductChoice> choices;
  final List<ProductFeature> features;

  /// Choix proposés : ceux de l'article ; à défaut, déduits des combinaisons (articles d'avant, catalogue en cache).
  List<ProductChoice> get choiceList {
    if (choices.isNotEmpty) return choices;
    final order = <String>[];
    final byName = <String, ({String name, bool color, List<ChoiceValue> values})>{};
    void add(String name, String value, String? hex, bool color) {
      final k = name.toLowerCase();
      final c = byName.putIfAbsent(k, () {
        order.add(k);
        return (name: name, color: color, values: <ChoiceValue>[]);
      });
      if (!c.values.any((v) => v.value.toLowerCase() == value.toLowerCase())) {
        c.values.add(ChoiceValue(value, hex: hex));
      }
    }

    for (final v in variants) {
      if (v.options.isNotEmpty) {
        for (final o in v.options) {
          add(o.name, o.value, o.hex, o.color);
        }
      } else {
        if (v.size != null && v.size!.isNotEmpty) add('Taille', v.size!, null, false);
        if (v.colorName != null && v.colorName!.isNotEmpty) add('Couleur', v.colorName!, v.colorHex, true);
      }
    }
    return [
      for (final k in order) ProductChoice(name: byName[k]!.name, color: byName[k]!.color, values: byName[k]!.values),
    ];
  }

  bool _matches(ShopVariant v, Map<String, String> selection, {String? except}) {
    for (final e in selection.entries) {
      if (e.key == except) continue;
      if ((v.optionOf(e.key) ?? '').toLowerCase() != e.value.toLowerCase()) return false;
    }
    return true;
  }

  /// Combinaison correspondant aux valeurs choisies (clé : nom du choix en minuscules).
  ShopVariant? variantForChoices(Map<String, String> selection) {
    for (final v in variants) {
      if (_matches(v, selection)) return v;
    }
    return null;
  }

  /// La valeur [value] du choix [choice] est proposable avec les autres valeurs déjà choisies.
  bool choiceAvailable(String choice, String value, Map<String, String> selection) {
    final k = choice.toLowerCase();
    return variants.any(
      (v) =>
          v.available &&
          (v.optionOf(k) ?? '').toLowerCase() == value.toLowerCase() &&
          _matches(v, selection, except: k),
    );
  }

  /// Prix le plus bas d'une valeur, avec les autres valeurs déjà choisies (null : aucun).
  ShopPrice? choicePrice(String choice, String value, Map<String, String> selection, DateTime at) {
    final k = choice.toLowerCase();
    ShopPrice? best;
    for (final v in variants) {
      if (!v.available || (v.optionOf(k) ?? '').toLowerCase() != value.toLowerCase()) continue;
      if (!_matches(v, selection, except: k)) continue;
      final p = priceOf(v, at);
      if (p != null && (best == null || p.current < best.current)) best = p;
    }
    return best;
  }

  /// Valeurs choisies d'une combinaison (pour reprendre une ligne du panier).
  Map<String, String> selectionOf(ShopVariant v) => {
    for (final c in choiceList)
      if (v.optionOf(c.name) != null) c.key: v.optionOf(c.name)!,
  };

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
        for (final s in [v.optionOf('taille') ?? v.optionOf('pointure')])
          if (s != null && s.isNotEmpty && seen.add(s.toLowerCase())) s,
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
  /// Photos de la combinaison choisie : celles de sa couleur (rattachées à n'importe quelle combinaison de cette
  /// couleur, D73), puis les photos communes ; toutes les photos si la couleur n'en a pas.
  List<ShopMedia> imagesFor(String? variantId) {
    if (variantId == null) return images;
    String? colorOf(String? id) {
      for (final v in variants) {
        if (v.id == id) return (v.colorName ?? '').toLowerCase();
      }
      return null;
    }

    final color = colorOf(variantId);
    final own = images
        .where(
          (m) => m.variantId != null && (m.variantId == variantId || (color != null && colorOf(m.variantId) == color)),
        )
        .toList();
    final common = images.where((m) => m.variantId == null).toList();
    return own.isEmpty ? images : [...own, ...common];
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'slug': slug,
    'name': name,
    'description': description,
    'category_id': categoryId,
    'brands': brand == null ? null : {'name': brand, 'logo_path': brandLogo, 'status': 'published'},
    'position': position,
    'product_variants': [for (final v in variants) v.toJson()],
    'product_media': [for (final m in media) m.toJson()],
    'price_fcfa': priceFcfa,
    'promo_price_fcfa': promoPriceFcfa,
    'promo_starts_at': promoStartsAt?.toIso8601String(),
    'promo_ends_at': promoEndsAt?.toIso8601String(),
    'published_at': publishedAt?.toIso8601String(),
    'shops': seller?.toJson(),
    'choices': [for (final c in choices) c.toJson()],
    'features': [for (final f in features) f.toJson()],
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
  /// Une catégorie dont seuls les types ont des articles en fait partie ; chacune est suivie de ses types.
  List<ShopCategory> get usedCategories {
    final used = <String>{};
    for (final p in products) {
      for (var c = categoryById(p.categoryId); c != null && used.add(c.id); c = categoryById(c.parentId)) {}
    }
    final list = categories.where((c) => used.contains(c.id));
    return [for (final r in treeOrder(list, id: (c) => c.id, parent: (c) => c.parentId)) r.item];
  }

  /// Catégories principales qui contiennent un article, directement ou dans un de leurs types.
  List<ShopCategory> get usedRoots => usedCategories.where((c) => categoryById(c.parentId) == null).toList();

  /// Types d'une catégorie qui contiennent un article.
  List<ShopCategory> usedTypes(String parentId) => usedCategories.where((c) => c.parentId == parentId).toList();

  /// Catégorie principale de [id] (elle-même si elle n'a pas de parent).
  ShopCategory? rootOf(String? id) {
    var c = categoryById(id);
    for (var i = 0; i < 6 && c != null; i++) {
      final parent = categoryById(c.parentId);
      if (parent == null) return c;
      c = parent;
    }
    return c;
  }

  /// Marques des articles en vente, de la plus fournie à la moins fournie. [rootId] : dans une catégorie.
  List<ShopBrand> brands([String? rootId]) {
    final out = <String, ShopBrand>{};
    for (final p in products) {
      final name = p.brand;
      if (name == null || !p.hasPrice || (rootId != null && rootOf(p.categoryId)?.id != rootId)) continue;
      out[name] = (name: name, logo: p.brandLogo ?? out[name]?.logo, count: (out[name]?.count ?? 0) + 1);
    }
    return out.values.toList()..sort((a, b) => b.count != a.count ? b.count - a.count : a.name.compareTo(b.name));
  }

  /// Photo d'un article de la catégorie ou du type [id].
  String? photoOf(String id) => products
      .where((p) => p.thumbPath != null && (p.categoryId == id || rootOf(p.categoryId)?.id == id))
      .firstOrNull
      ?.thumbPath;

  Map<String, dynamic> toJson() => {
    'categories': [for (final c in categories) c.toJson()],
    'products': [for (final p in products) p.toJson()],
    'fetched_at': fetchedAt.toUtc().toIso8601String(),
  };
}

typedef ShopBrand = ({String name, String? logo, int count});

/// Boutique sur l'accueil et la page Boutiques (`site_shops`).
class ShopCardInfo {
  const ShopCardInfo({
    required this.id,
    required this.name,
    required this.city,
    this.logoPath,
    this.verified = false,
    this.products = 0,
    this.rating,
    this.reviews = 0,
    this.thumbs = const [],
  });

  factory ShopCardInfo.fromJson(Map<String, dynamic> j) => ShopCardInfo(
    id: j['id'] as String,
    name: j['name'] as String,
    city: j['city'] as String? ?? '',
    logoPath: j['logo_path'] as String?,
    verified: j['verified'] == true,
    products: (j['products'] as num?)?.toInt() ?? 0,
    rating: (j['rating'] as num?)?.toDouble(),
    reviews: (j['reviews'] as num?)?.toInt() ?? 0,
    thumbs: [
      for (final t in (j['thumbs'] as List? ?? const []))
        if (t is String) t,
    ],
  );

  final String id;
  final String name;
  final String city;
  final String? logoPath;
  final bool verified;
  final int products;
  final double? rating;
  final int reviews;
  final List<String> thumbs;
}

/// Commande en cours montrée en haut de l'accueil.
typedef CurrentOrder = ({String id, String status, bool pickup, String shop, String? thumb, DateTime? estimatedAt});

/// Accueil du client connecté (`app_home`) : commande en cours et articles déjà achetés.
typedef HomeInfo = ({CurrentOrder? order, List<String> again});

HomeInfo homeInfoFromJson(Map<String, dynamic> j) {
  final o = j['order'] as Map<String, dynamic>?;
  return (
    order: o == null
        ? null
        : (
            id: o['id'] as String,
            status: o['status'] as String,
            pickup: o['fulfillment'] == 'pickup',
            shop: o['shop'] as String? ?? 'BurkiBuy',
            thumb: o['thumb'] as String?,
            estimatedAt: o['estimated_at'] == null ? null : DateTime.parse(o['estimated_at'] as String),
          ),
    again: [for (final id in (j['again'] as List? ?? const [])) id as String],
  );
}

bool sameCity(String? a, String? b) => a != null && b != null && a.trim().toLowerCase() == b.trim().toLowerCase();

/// Délai (heures) d'un vendeur de [shopCity] vers [city] : le délai court vaut dans la même ville.
int leadHoursFor(({Map<String, int> byCity, int fallback}) lead, String? city, String? shopCity) {
  if (!sameCity(city, shopCity)) return lead.fallback;
  return lead.byCity.entries.where((e) => sameCity(e.key, city)).firstOrNull?.value ?? lead.fallback;
}

/// « Aujourd’hui », « Demain » ou « En 3 jours ».
String arrivalDay(int hours, DateTime now) {
  final d = ServiceCalendar.current.arrival(now, hours);
  final days = DateTime(d.year, d.month, d.day).difference(DateTime(now.year, now.month, now.day)).inDays;
  return days <= 0 ? 'Aujourd’hui' : (days == 1 ? 'Demain' : 'En $days jours');
}

/// Filtres de la boutique (appliqués sur le téléphone : fonctionnent hors connexion).
/// Tri de la Boutique (lot 7.2).
enum ShopSort {
  relevance('Pertinence'),
  newest('Nouveautés'),
  priceAsc('Prix croissant'),
  priceDesc('Prix décroissant'),
  popular('Les plus vendus');

  const ShopSort(this.label);
  final String label;
}

/// Promotions : celle qui finit la première d'abord, puis celles sans date de fin, les plus récentes en tête.
int byPromoEnd(ShopProduct a, ShopProduct b) {
  final ea = a.promoEndsAt, eb = b.promoEndsAt;
  if (ea != null && eb != null && ea != eb) return ea.compareTo(eb);
  if ((ea == null) != (eb == null)) return ea == null ? 1 : -1;
  final epoch = DateTime.fromMillisecondsSinceEpoch(0);
  return (b.publishedAt ?? epoch).compareTo(a.publishedAt ?? epoch);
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
    this.minPrice,
    this.maxPrice,
    this.brand,
    this.city,
  });

  final String query;
  final String? categoryId;
  final String? size;
  final String? color;
  final bool availableOnly;

  /// Articles en promotion seulement.
  final bool promoOnly;
  final ShopSort sort;

  /// Fourchette de prix (FCFA, prix actuel le plus bas de l'article).
  final int? minPrice;
  final int? maxPrice;

  /// Marque choisie ; ville du client pour les articles livrés vite (vendeurs de cette ville).
  final String? brand;
  final String? city;

  bool get hasExtraFilters =>
      size != null || color != null || availableOnly || promoOnly || minPrice != null || maxPrice != null;

  /// « Tous les articles », sans recherche, filtre ni tri choisi.
  bool get isPlain =>
      query.trim().isEmpty &&
      categoryId == null &&
      brand == null &&
      city == null &&
      !hasExtraFilters &&
      sort == ShopSort.relevance;

  /// Nombre de filtres actifs (pastille du bouton Filtres).
  int get extraFilterCount => [
    size != null,
    color != null,
    availableOnly,
    promoOnly,
    minPrice != null || maxPrice != null,
  ].where((x) => x).length;

  ShopFilter copyWith({
    String? query,
    String? Function()? categoryId,
    String? Function()? size,
    String? Function()? color,
    bool? availableOnly,
    bool? promoOnly,
    ShopSort? sort,
    int? Function()? minPrice,
    int? Function()? maxPrice,
    String? Function()? brand,
    String? Function()? city,
  }) => ShopFilter(
    query: query ?? this.query,
    categoryId: categoryId != null ? categoryId() : this.categoryId,
    size: size != null ? size() : this.size,
    color: color != null ? color() : this.color,
    availableOnly: availableOnly ?? this.availableOnly,
    promoOnly: promoOnly ?? this.promoOnly,
    sort: sort ?? this.sort,
    minPrice: minPrice != null ? minPrice() : this.minPrice,
    maxPrice: maxPrice != null ? maxPrice() : this.maxPrice,
    brand: brand != null ? brand() : this.brand,
    city: city != null ? city() : this.city,
  );

  /// [forSaleOnly] : boutique (D20) — les articles sans prix ne sont pas montrés. [popularity] : ventes par
  /// article (tri « Les plus vendus »). La recherche tolère les accents, l'ordre des mots et les fautes de frappe ;
  /// en tri « Pertinence », les articles dont le nom correspond passent en premier.
  List<ShopProduct> apply(
    ShopCatalog catalog, {
    DateTime? now,
    bool forSaleOnly = false,
    Map<String, int>? popularity,
  }) {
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

    final scores = <String, double>{};
    final out = catalog.products.where((p) {
      if (forSaleOnly && !p.hasPrice) return false;
      if (promoOnly && !p.onPromo(at)) return false;
      if (categoryId != null && !inCategory(p.categoryId)) return false;
      if (availableOnly && !p.hasAvailableVariant) return false;
      if (brand != null && p.brand != brand) return false;
      if (city != null && !sameCity(p.seller?.city, city)) return false;
      if (size != null && !p.sizes.any((s) => s.toLowerCase() == size!.toLowerCase())) return false;
      if (color != null && !p.colors.any((c) => c.name.toLowerCase() == color!.toLowerCase())) return false;
      if (minPrice != null || maxPrice != null) {
        final price = p.fromPrice(at)?.current;
        if (price == null) return false;
        if (minPrice != null && price < minPrice!) return false;
        if (maxPrice != null && price > maxPrice!) return false;
      }
      if (words.isEmpty) return true;
      final score = searchScore(
        words,
        name: p.name,
        brand: p.brand ?? '',
        shop: p.seller?.name ?? '',
        category: catalog.categoryById(p.categoryId)?.name ?? '',
        description: richTextPlain(p.description ?? ''),
      );
      if (score <= 0) return false;
      scores[p.id] = score;
      return true;
    }).toList();
    // Articles sans prix toujours en fin de liste, quel que soit le sens du tri.
    int byPrice(ShopProduct a, ShopProduct b, {required bool asc}) {
      final pa = a.fromPrice(at)?.current, pb = b.fromPrice(at)?.current;
      if (pa == null || pb == null) return (pa == null ? 1 : 0) - (pb == null ? 1 : 0);
      return asc ? pa.compareTo(pb) : pb.compareTo(pa);
    }

    switch (sort) {
      case ShopSort.relevance:
        if (scores.isNotEmpty) {
          out.sort((a, b) => scores[b.id]!.compareTo(scores[a.id]!));
        } else if (promoOnly) {
          out.sort(byPromoEnd);
        }
      case ShopSort.newest:
        final epoch = DateTime.fromMillisecondsSinceEpoch(0);
        out.sort((a, b) => (b.publishedAt ?? epoch).compareTo(a.publishedAt ?? epoch));
      case ShopSort.priceAsc:
        out.sort((a, b) => byPrice(a, b, asc: true));
      case ShopSort.priceDesc:
        out.sort((a, b) => byPrice(a, b, asc: false));
      case ShopSort.popular:
        final pop = popularity ?? const <String, int>{};
        out.sort((a, b) => (pop[b.id] ?? 0).compareTo(pop[a.id] ?? 0));
    }
    return out;
  }
}

/// Distance d'édition (Damerau simplifiée : insertion, suppression, substitution, inversion de deux lettres).
int editDistance(String a, String b, {int max = 3}) {
  if ((a.length - b.length).abs() > max) return max + 1;
  var prev2 = <int>[];
  var prev = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final cur = List<int>.filled(b.length + 1, 0)..[0] = i;
    var rowMin = cur[0];
    for (var j = 1; j <= b.length; j++) {
      final cost = a[i - 1] == b[j - 1] ? 0 : 1;
      var v = [prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost].reduce((x, y) => x < y ? x : y);
      if (i > 1 && j > 1 && a[i - 1] == b[j - 2] && a[i - 2] == b[j - 1]) {
        v = v < prev2[j - 2] + 1 ? v : prev2[j - 2] + 1;
      }
      cur[j] = v;
      if (v < rowMin) rowMin = v;
    }
    if (rowMin > max) return max + 1;
    prev2 = prev;
    prev = cur;
  }
  return prev[b.length];
}

/// Correspondance d'un mot recherché avec un mot du texte : 3 exact, 2 début de mot, 1 faute de frappe
/// tolérée (1 erreur dès 4 lettres, 2 dès 8), 0 sinon.
double _wordMatch(String word, String token) {
  if (token == word) return 3;
  if (token.startsWith(word) || (word.length >= 3 && token.contains(word))) return 2;
  if (word.length < 4) return 0;
  final allowed = word.length >= 8 ? 2 : 1;
  final candidate = token.length > word.length + allowed ? token.substring(0, word.length) : token;
  return editDistance(word, candidate, max: allowed) <= allowed ? 1 : 0;
}

/// Pertinence d'un article pour les mots recherchés (déjà repliés) ; 0 si un mot ne correspond nulle part.
/// Le nom pèse plus que la marque, puis la boutique et la catégorie, qui pèsent plus que la description.
double searchScore(
  List<String> words, {
  required String name,
  String brand = '',
  String shop = '',
  String category = '',
  String description = '',
}) {
  final fields = [
    (tokens: foldText(name).split(' '), weight: 3.0),
    (tokens: foldText(brand).split(' '), weight: 2.5),
    (tokens: foldText(shop).split(' '), weight: 2.0),
    (tokens: foldText(category).split(' '), weight: 2.0),
    (tokens: foldText(description).split(' '), weight: 1.0),
  ];
  var total = 0.0;
  for (final w in words) {
    var best = 0.0;
    for (final f in fields) {
      for (final t in f.tokens) {
        if (t.isEmpty) continue;
        final m = _wordMatch(w, t) * f.weight;
        if (m > best) best = m;
      }
    }
    if (best == 0) return 0;
    total += best;
  }
  return total;
}

/// Texte en minuscules, sans accents ni ponctuation : « Écharpe-été » → « echarpe ete ».
String foldText(String input) => slugify(input).replaceAll('-', ' ');

/// Bannière de l'accueil (lot 10.3), réglée par l'équipe dans la console.
class HomeBanner {
  const HomeBanner({
    required this.id,
    required this.title,
    this.subtitle,
    this.imagePath,
    this.background = '#306E35',
    this.linkKind = 'none',
    this.linkValue,
    this.startsAt,
    this.endsAt,
    this.position = 0,
    this.active = true,
    this.design,
    this.view,
  });

  factory HomeBanner.fromJson(Map<String, dynamic> j) => HomeBanner(
    id: j['id'] as String,
    title: j['title'] as String,
    subtitle: j['subtitle'] as String?,
    imagePath: j['image_path'] as String?,
    background: j['background'] as String? ?? '#306E35',
    linkKind: j['link_kind'] as String? ?? 'none',
    linkValue: j['link_value'] as String?,
    startsAt: j['starts_at'] == null ? null : DateTime.parse(j['starts_at'] as String),
    endsAt: j['ends_at'] == null ? null : DateTime.parse(j['ends_at'] as String),
    position: (j['position'] as num?)?.toInt() ?? 0,
    active: j['active'] as bool? ?? true,
    design: j['design'] as Map<String, dynamic>?,
    view: j['design_view'] as Map<String, dynamic>?,
  );

  final String id;
  final String title;
  final String? subtitle;
  final String? imagePath;
  final String background;

  /// Modèle enregistré, et le même prêt à dessiner (articles, prix et photos du moment).
  final Map<String, dynamic>? design;
  final Map<String, dynamic>? view;

  /// none, category, product, promo, newest, shop, shops.
  final String linkKind;
  final String? linkValue;
  final DateTime? startsAt;
  final DateTime? endsAt;
  final int position;
  final bool active;

  bool isLive(DateTime now) =>
      active && (startsAt == null || !startsAt!.isAfter(now)) && (endsAt == null || endsAt!.isAfter(now));

  Map<String, dynamic> toRow() => {
    'title': title,
    'subtitle': subtitle,
    'image_path': imagePath,
    'background': background,
    'link_kind': linkKind,
    'link_value': linkValue,
    'starts_at': startsAt?.toUtc().toIso8601String(),
    'ends_at': endsAt?.toUtc().toIso8601String(),
    'position': position,
    'active': active,
    'design': design,
  };
}

/// Guide des tailles (lot 10.4) : général, par catégorie ou par article.
class SizeGuide {
  const SizeGuide({
    required this.id,
    required this.scope,
    required this.title,
    required this.columns,
    required this.rows,
    this.categoryId,
    this.productId,
    this.note,
  });

  factory SizeGuide.fromJson(Map<String, dynamic> j) => SizeGuide(
    id: j['id'] as String,
    scope: j['scope'] as String,
    title: j['title'] as String,
    columns: [for (final c in j['columns'] as List) '$c'],
    rows: [
      for (final r in j['rows'] as List) [for (final c in r as List) '$c'],
    ],
    categoryId: j['category_id'] as String?,
    productId: j['product_id'] as String?,
    note: j['note'] as String?,
  );

  final String id;
  final String scope;
  final String title;
  final List<String> columns;
  final List<List<String>> rows;
  final String? categoryId;
  final String? productId;
  final String? note;

  Map<String, dynamic> toRow() => {
    'scope': scope,
    'title': title,
    'columns': columns,
    'rows': rows,
    'category_id': categoryId,
    'product_id': productId,
    'note': note,
  };
}

/// Guide applicable à un article : le sien, sinon celui de sa catégorie (ou d'une catégorie parente), sinon
/// le guide général.
SizeGuide? sizeGuideFor(List<SizeGuide> guides, ShopProduct p, ShopCatalog catalog) {
  final own = guides.where((g) => g.scope == 'product' && g.productId == p.id).firstOrNull;
  if (own != null) return own;
  String? cat = p.categoryId;
  for (var depth = 0; cat != null && depth < 5; depth++) {
    final g = guides.where((g) => g.scope == 'category' && g.categoryId == cat).firstOrNull;
    if (g != null) return g;
    cat = catalog.categoryById(cat)?.parentId;
  }
  return guides.where((g) => g.scope == 'default').firstOrNull;
}

/// Articles semblables : même catégorie d'abord, puis prix le plus proche (8 au plus).
List<ShopProduct> similarProducts(ShopProduct p, List<ShopProduct> all, {DateTime? now}) {
  final at = now ?? DateTime.now();
  final price = p.fromPrice(at)?.current ?? 0;
  final others = all.where((x) => x.id != p.id).toList()
    ..sort((a, b) {
      final ca = a.categoryId == p.categoryId ? 0 : 1, cb = b.categoryId == p.categoryId ? 0 : 1;
      if (ca != cb) return ca - cb;
      final da = ((a.fromPrice(at)?.current ?? 0) - price).abs(), db = ((b.fromPrice(at)?.current ?? 0) - price).abs();
      return da.compareTo(db);
    });
  return others.take(8).toList();
}

/// Arrivée estimée : maintenant + délai de la ville (heures), arrondi au jour.
///
/// Le délai de la ville vaut quand la boutique y est aussi ([shopCity]) ; sinon, le délai général (B35).
DateTime estimatedArrival(String? city, Map<String, int> byCity, int fallback, {String? shopCity, DateTime? now}) {
  final at = now ?? DateTime.now();
  final to = (city ?? '').trim().toLowerCase();
  final key = shopCity != null && shopCity.trim().toLowerCase() != to
      ? null
      : byCity.keys.where((k) => k.toLowerCase() == to).firstOrNull;
  return ServiceCalendar.current.arrival(at, key == null ? fallback : byCity[key]!);
}

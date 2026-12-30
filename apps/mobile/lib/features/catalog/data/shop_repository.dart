import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/rules/service_calendar.dart';
import '../domain/shop_display.dart';
import '../domain/shop_models.dart';
import 'catalog_repository.dart';

/// Catalogue de la boutique : chargé en une requête, conservé sur le téléphone pour
/// la consultation hors connexion (dernier catalogue chargé), puis filtré localement.
/// La base ne renvoie que ce qui est publié (RLS) ; les filtres explicites ci-dessous
/// garantissent la même vue au personnel qui, lui, voit aussi les brouillons.
class ShopRepository {
  ShopRepository(this._client, this._prefs);

  final SupabaseClient _client;
  final Future<SharedPreferences> _prefs;

  static const cacheKey = 'shop.catalog.v4';

  /// Favoris conservés par compte (un autre compte sur le même téléphone ne les voit pas).
  String get _favoritesKey => 'shop.favorites.v1.${_client.auth.currentUser?.id ?? 'anonyme'}';

  String publicUrl(String path) => _client.storage.from(catalogBucket).getPublicUrl(path);

  // --- Recherche et accueil (lot 10.3) -------------------------------------------------------------------

  static const _recentSearchesKey = 'shop.search.recent.v1';
  static const _recentlyViewedKey = 'shop.viewed.recent.v1';

  /// Recherches récentes, gardées sur le téléphone seulement (8 au plus, la plus récente d'abord).
  Future<List<String>> recentSearches() async => (await _prefs).getStringList(_recentSearchesKey) ?? const [];

  Future<void> addRecentSearch(String term) async {
    final t = term.trim();
    if (t.length < 2) return;
    final prefs = await _prefs;
    final list = [t, ...(prefs.getStringList(_recentSearchesKey) ?? const <String>[]).where((x) => x != t)];
    await prefs.setStringList(_recentSearchesKey, list.take(8).toList());
  }

  Future<void> clearRecentSearches() async => (await _prefs).remove(_recentSearchesKey);

  /// Articles vus récemment (12 au plus), sur le téléphone seulement.
  Future<List<String>> recentlyViewed() async => (await _prefs).getStringList(_recentlyViewedKey) ?? const [];

  Future<void> addRecentlyViewed(String productId) async {
    final prefs = await _prefs;
    final list = [
      productId,
      ...(prefs.getStringList(_recentlyViewedKey) ?? const <String>[]).where((x) => x != productId),
    ];
    await prefs.setStringList(_recentlyViewedKey, list.take(12).toList());
  }

  /// Compte anonyme du terme (tendances) ; une erreur est sans conséquence.
  Future<void> logSearch(String term) async {
    try {
      await _client.rpc<dynamic>('log_search', params: {'p_term': term});
    } catch (_) {}
  }

  Future<List<String>> trendingSearches() async {
    final rows = await _client.rpc<List<dynamic>>('trending_searches', params: {'p_limit': 8});
    return [for (final r in rows) r is Map ? r.values.first as String : r as String];
  }

  // --- Fiche article (lot 10.4) ---------------------------------------------------------------------------

  Future<List<SizeGuide>> sizeGuides() async {
    final rows = await _client.from('size_guides').select();
    return [for (final r in rows) SizeGuide.fromJson(r)];
  }

  /// Variantes au stock faible (5 ou moins) : identifiant → quantité restante.
  Future<Map<String, int>> lowStock(String productId) async {
    final rows = await _client.rpc<List<dynamic>>('product_low_stock', params: {'p_product_id': productId});
    return {
      for (final r in rows.cast<Map<String, dynamic>>()) r['variant_id'] as String: (r['remaining'] as num).toInt(),
    };
  }

  /// Stock disponible d'un article publié (lot F1) ; null si l'article n'est pas publié.
  Future<int?> availableStock(String productId) async {
    final r = await _client.rpc<dynamic>('product_available', params: {'p_product_id': productId});
    return r is num ? r.toInt() : null;
  }

  /// Réglages d'affichage publics de la boutique (lot F1).
  Future<ShopDisplay> display() async {
    final rows = await _client.from('app_settings').select('key, value').inFilter('key', ShopDisplay.keys);
    return ShopDisplay.fromSettings({for (final r in rows) r['key'] as String: r['value']});
  }

  /// Commande en cours et articles déjà achetés du client connecté.
  Future<HomeInfo> home() async => homeInfoFromJson(await _client.rpc<Map<String, dynamic>>('app_home'));

  /// Boutiques qui ont un article en vente.
  Future<List<ShopCardInfo>> shops() async {
    try {
      final rows = await _client.rpc<List<dynamic>>('site_shops');
      return [for (final r in rows.cast<Map<String, dynamic>>()) ShopCardInfo.fromJson(r)];
    } catch (e) {
      throw mapCatalogError(e);
    }
  }

  /// Alertes de l'utilisateur : clés « produit:type[:variante] ».
  Future<Set<String>> myAlerts() async {
    final rows = await _client.from('product_alerts').select('product_id, variant_id, kind');
    return {for (final r in rows) alertKey(r['product_id'] as String, r['kind'] as String, r['variant_id'] as String?)};
  }

  static String alertKey(String productId, String kind, [String? variantId]) => [productId, kind, ?variantId].join(':');

  Future<void> addAlert(String productId, String kind, {String? variantId}) async {
    try {
      await _client.from('product_alerts').insert({'product_id': productId, 'kind': kind, 'variant_id': variantId});
    } on PostgrestException catch (e) {
      if (e.code != '23505') throw mapCatalogError(e); // déjà suivie : rien à faire
    } catch (e) {
      throw mapCatalogError(e);
    }
  }

  Future<void> removeAlert(String productId, String kind, {String? variantId}) async {
    try {
      var q = _client.from('product_alerts').delete().eq('product_id', productId).eq('kind', kind);
      q = variantId == null ? q.isFilter('variant_id', null) : q.eq('variant_id', variantId);
      await q;
    } catch (e) {
      throw mapCatalogError(e);
    }
  }

  /// Délais de livraison publics : par ville (heures) et délai par défaut.
  /// Frais de livraison d'une ville, lisibles sans compte ; null si la ville n'est pas livrée.
  Future<int?> deliveryFee(String city) async =>
      (await _client.rpc<num?>('delivery_fee_for', params: {'p_city': city}))?.toInt();

  Future<({Map<String, int> byCity, int fallback})> deliveryLeadHours() async {
    final rows = await _client.from('app_settings').select('key, value').inFilter('key', [
      'delivery.lead_hours',
      'delivery.default_lead_hours',
      'delivery.service_hours',
      'delivery.holidays',
    ]);
    final all = {for (final r in rows) r['key']: r['value']};
    ServiceCalendar.current = ServiceCalendar.fromJson(all['delivery.service_hours'], all['delivery.holidays']);
    var byCity = <String, int>{};
    var fallback = 24;
    for (final r in rows) {
      final v = r['value'];
      if (r['key'] == 'delivery.lead_hours' && v is Map) {
        byCity = {for (final e in v.entries) e.key as String: (e.value as num).toInt()};
      } else if (r['key'] == 'delivery.default_lead_hours' && v is num) {
        fallback = v.toInt();
      }
    }
    return (byCity: byCity, fallback: fallback);
  }

  /// Bannières de l'accueil en cours (la base filtre la période et l'activation pour les clients).
  Future<List<HomeBanner>> banners() async {
    final rows = await _client
        .from('home_banners')
        .select('*, design_view')
        .eq('active', true)
        .order('position', ascending: true);
    final now = DateTime.now();
    return [
      for (final r in rows)
        if (HomeBanner.fromJson(r) case final b when b.isLive(now) && (b.design == null || b.view != null)) b,
    ];
  }

  /// Dernier catalogue conservé sur le téléphone, s'il existe.
  Future<ShopCatalog?> cachedCatalog() async {
    final raw = (await _prefs).getString(cacheKey);
    if (raw == null) return null;
    try {
      return ShopCatalog.fromJson(jsonDecode(raw) as Map<String, dynamic>, fromCache: true);
    } catch (_) {
      return null; // Cache illisible (ancienne version) : ignoré.
    }
  }

  Future<ShopCatalog> fetchCatalog() async {
    try {
      final categories = await _client
          .from('categories')
          .select('id, parent_id, slug, name, position')
          .eq('status', 'published')
          .order('position', ascending: true)
          .order('name', ascending: true);
      final products = await _client
          .from('products')
          .select(
            'id, slug, name, description, category_id, position, choices, features, '
            'price_fcfa, promo_price_fcfa, promo_starts_at, promo_ends_at, published_at, '
            'product_variants(id, sku, size, color_name, color_hex, material, availability, position, archived_at, '
            'price_fcfa, promo_price_fcfa, options, label), '
            'product_media(id, variant_id, kind, path, alt_text, position), '
            'brands(name, logo_path, status), shops!products_shop_id_fkey(${ShopSeller.columns})',
          )
          .eq('status', 'published')
          .order('position', ascending: true)
          .order('name', ascending: true)
          .limit(500);
      final publishedCategories = {for (final c in categories) c['id'] as String};
      final catalog = ShopCatalog(
        categories: categories.map(ShopCategory.fromJson).toList(),
        products: products
            .where((p) => p['category_id'] == null || publishedCategories.contains(p['category_id']))
            .map(ShopProduct.fromJson)
            .toList(),
        fetchedAt: DateTime.now(),
      );
      await (await _prefs).setString(cacheKey, jsonEncode(catalog.toJson()));
      return catalog;
    } catch (e) {
      throw mapCatalogError(e);
    }
  }

  /// Meilleures ventes (lot 7.2) : identifiants d'articles, du plus vendu au moins vendu.
  /// Ventes par article (pièces des commandes non annulées), seulement à partir de 10 (Q2, jalon 10).
  Future<Map<String, int>> salesCounts() async {
    try {
      final rows = await _client.rpc<List<dynamic>>('product_sales_counts');
      return {for (final r in rows.cast<Map<String, dynamic>>()) r['product_id'] as String: (r['sold'] as num).toInt()};
    } catch (e) {
      throw mapCatalogError(e);
    }
  }

  Future<List<String>> bestSellers() async {
    try {
      final rows = await _client.rpc<List<dynamic>>('shop_best_sellers', params: {'p_days': 90, 'p_limit': 20});
      return [for (final r in rows.cast<Map<String, dynamic>>()) r['product_id'] as String];
    } catch (e) {
      throw mapCatalogError(e);
    }
  }

  // --- Favoris (table favorites, protégée par la RLS) ---------------------------
  Future<Set<String>> cachedFavorites() async => ((await _prefs).getStringList(_favoritesKey) ?? const []).toSet();

  Future<Set<String>> fetchFavorites() async {
    try {
      final rows = await _client.from('favorites').select('product_id');
      final ids = {for (final r in rows) r['product_id'] as String};
      await (await _prefs).setStringList(_favoritesKey, ids.toList());
      return ids;
    } catch (e) {
      throw mapCatalogError(e);
    }
  }

  Future<void> setFavorite(String productId, {required bool favorite}) async {
    try {
      if (favorite) {
        await _client.from('favorites').upsert({'product_id': productId}, ignoreDuplicates: true);
      } else {
        await _client.from('favorites').delete().eq('product_id', productId);
      }
    } catch (e) {
      throw mapCatalogError(e);
    }
  }

  Future<void> saveFavoritesCache(Set<String> ids) async => (await _prefs).setStringList(_favoritesKey, ids.toList());
}

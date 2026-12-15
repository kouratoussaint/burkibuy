import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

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

  static const cacheKey = 'shop.catalog.v3';

  /// Favoris conservés par compte (un autre compte sur le même téléphone ne les voit pas).
  String get _favoritesKey => 'shop.favorites.v1.${_client.auth.currentUser?.id ?? 'anonyme'}';

  String publicUrl(String path) => _client.storage.from(catalogBucket).getPublicUrl(path);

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
          .order('position')
          .order('name');
      final products = await _client
          .from('products')
          .select(
            'id, slug, name, description, category_id, position, '
            'price_fcfa, promo_price_fcfa, promo_starts_at, promo_ends_at, published_at, '
            'product_variants(id, sku, size, color_name, color_hex, material, availability, position, archived_at, '
            'price_fcfa, promo_price_fcfa), '
            'product_media(id, variant_id, kind, path, alt_text, position)',
          )
          .eq('status', 'published')
          .order('position')
          .order('name')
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

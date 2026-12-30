import 'package:supabase_flutter/supabase_flutter.dart';

import '../../catalog/data/catalog_repository.dart';

/// Données de démonstration (15/12/2026) : résumé et effacement choisi. Réservé à settings.manage (serveur).
typedef TestDataSummary = ({int products, int photos, int categories, int orders, int reviews});
typedef TestDataChoice = ({bool orders, bool reviews, bool products, bool categories});

/// `keptProducts` : articles de test vendus avec un vrai article, gardés et retirés de la vente (B93).
typedef TestDataPurge = ({
  int orders,
  int reviews,
  int products,
  int keptProducts,
  int categories,
  int keptCategories,
  int photosLeft,
});


class TestDataRepository {
  TestDataRepository(this._client);

  final SupabaseClient _client;

  Future<TestDataSummary> summary() async {
    try {
      final j = await _client.rpc<Map<String, dynamic>>('admin_test_data_summary');
      int n(String k) => (j[k] as num? ?? 0).toInt();
      return (
        products: n('products'),
        photos: n('photos'),
        categories: n('categories'),
        orders: n('orders'),
        reviews: n('reviews'),
      );
    } catch (e) {
      throw mapCatalogError(e);
    }
  }

  Future<TestDataPurge> purge(TestDataChoice c) async {
    final Map<String, dynamic> j;
    try {
      j = await _client.rpc<Map<String, dynamic>>(
        'admin_purge_test_data',
        params: {'p_orders': c.orders, 'p_reviews': c.reviews, 'p_products': c.products, 'p_categories': c.categories},
      );
    } on PostgrestException catch (e) {
      if (e.code == '22023') throw CatalogFailure(e.message);
      throw mapCatalogError(e);
    } catch (e) {
      throw mapCatalogError(e);
    }
    // Photos des articles effacés : retirées du stockage par lots.
    final paths = (j['media_paths'] as List? ?? const []).cast<String>();
    var left = 0;
    for (var i = 0; i < paths.length; i += 100) {
      final chunk = paths.sublist(i, i + 100 > paths.length ? paths.length : i + 100);
      try {
        await _client.storage.from('catalog-public').remove(chunk);
      } catch (_) {
        left += chunk.length;
      }
    }
    int n(String k) => (j[k] as num? ?? 0).toInt();
    return (
      orders: n('orders'),
      reviews: n('reviews'),
      products: n('products'),
      keptProducts: n('kept_products'),
      categories: n('categories'),
      keptCategories: n('kept_categories'),
      photosLeft: left,
    );
  }
}

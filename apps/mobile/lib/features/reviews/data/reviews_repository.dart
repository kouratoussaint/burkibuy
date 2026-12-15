import 'package:supabase_flutter/supabase_flutter.dart';

import '../../catalog/data/catalog_repository.dart';

/// Note moyenne et nombre d'avis visibles d'un article (lot 7.3).
typedef RatingSummary = ({double average, int count});

class ReviewItem {
  const ReviewItem({
    required this.id,
    required this.rating,
    required this.author,
    required this.createdAt,
    this.comment,
    this.variant,
  });

  factory ReviewItem.fromJson(Map<String, dynamic> j) => ReviewItem(
    id: j['id'] as String,
    rating: (j['rating'] as num).toInt(),
    comment: j['comment'] as String?,
    author: j['author'] as String? ?? 'Client MON MOOD.',
    variant: j['variant'] as String?,
    createdAt: DateTime.parse(j['created_at'] as String),
  );

  final String id;
  final int rating;
  final String? comment;

  /// Prénom et initiale du nom seulement.
  final String author;
  final String? variant;
  final DateTime createdAt;
}

class ProductReviews {
  const ProductReviews({required this.count, required this.items, this.average, this.distribution = const {}});

  factory ProductReviews.fromJson(Map<String, dynamic>? j) {
    if (j == null) return const ProductReviews(count: 0, items: []);
    return ProductReviews(
      average: (j['average'] as num?)?.toDouble(),
      count: (j['count'] as num? ?? 0).toInt(),
      distribution: {
        for (final e in (j['distribution'] as Map? ?? const {}).entries)
          int.parse(e.key as String): (e.value as num).toInt(),
      },
      items: [for (final i in (j['items'] as List? ?? const []).cast<Map<String, dynamic>>()) ReviewItem.fromJson(i)],
    );
  }

  final double? average;
  final int count;

  /// Nombre d'avis par note (1 à 5).
  final Map<int, int> distribution;
  final List<ReviewItem> items;
}

/// Avis en modération (catalog.manage).
class AdminReview {
  const AdminReview({
    required this.id,
    required this.rating,
    required this.status,
    required this.productName,
    required this.author,
    required this.orderNumber,
    required this.createdAt,
    this.comment,
    this.hiddenReason,
  });

  factory AdminReview.fromJson(Map<String, dynamic> j) => AdminReview(
    id: j['id'] as String,
    rating: (j['rating'] as num).toInt(),
    comment: j['comment'] as String?,
    status: j['status'] as String,
    hiddenReason: j['hidden_reason'] as String?,
    productName: j['product_name'] as String,
    author: j['author'] as String,
    orderNumber: j['order_number'] as String,
    createdAt: DateTime.parse(j['created_at'] as String),
  );

  final String id;
  final int rating;
  final String? comment;
  final String status;
  final String? hiddenReason;
  final String productName;
  final String author;
  final String orderNumber;
  final DateTime createdAt;

  bool get hidden => status == 'hidden';
}

class ReviewsRepository {
  ReviewsRepository(this._client);

  final SupabaseClient _client;

  Future<T> _guard<T>(Future<T> Function() op) async {
    try {
      return await op();
    } on PostgrestException catch (e) {
      if (const {'22023', 'P0002'}.contains(e.code)) throw CatalogFailure(e.message);
      throw mapCatalogError(e);
    } catch (e) {
      if (e is CatalogFailure) rethrow;
      throw mapCatalogError(e);
    }
  }

  Future<Map<String, RatingSummary>> summaries() => _guard(() async {
    final rows = await _client.rpc<List<dynamic>>('product_rating_summaries');
    return {
      for (final r in rows.cast<Map<String, dynamic>>())
        r['product_id'] as String: (average: (r['average'] as num).toDouble(), count: (r['reviews'] as num).toInt()),
    };
  });

  Future<ProductReviews> forProduct(String productId, {int limit = 20}) => _guard(
    () async => ProductReviews.fromJson(
      await _client.rpc<Map<String, dynamic>?>(
        'product_reviews_list',
        params: {'p_product_id': productId, 'p_limit': limit},
      ),
    ),
  );

  Future<void> submit(String orderItemId, {required int rating, String? comment}) => _guard(
    () async => _client.rpc<dynamic>(
      'submit_review',
      params: {'p_order_item_id': orderItemId, 'p_rating': rating, 'p_comment': comment},
    ),
  );

  Future<void> delete(String reviewId) =>
      _guard(() async => _client.rpc<dynamic>('delete_my_review', params: {'p_id': reviewId}));

  Future<List<AdminReview>> adminList({String? status}) => _guard(() async {
    final rows = await _client.rpc<List<dynamic>>('admin_list_reviews', params: {'p_status': status, 'p_limit': 100});
    return [for (final r in rows.cast<Map<String, dynamic>>()) AdminReview.fromJson(r)];
  });

  Future<void> setVisibility(String id, {required bool visible, String? reason}) => _guard(
    () async =>
        _client.rpc<dynamic>('set_review_visibility', params: {'p_id': id, 'p_visible': visible, 'p_reason': reason}),
  );
}

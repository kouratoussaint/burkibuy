import 'dart:math';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../catalog/data/catalog_repository.dart';

/// Réponse de l'équipe BurkiBuy (et non du vendeur).
bool replyFromBurkiBuy(String? by) => by == null || by == 'BurkiBuy';

/// « Réponse de BurkiBuy » ou « Réponse de la boutique Awa Mode ».
String replyTitle(String? by) => replyFromBurkiBuy(by) ? 'Réponse de BurkiBuy' : 'Réponse de la boutique $by';

/// Photos d'un avis (R2) : 8 au plus, bucket privé `review-photos`, lues par liens signés.
const reviewPhotosBucket = 'review-photos';
const maxReviewPhotos = 8;

class ReviewPhoto {
  const ReviewPhoto({required this.id, required this.path, this.hidden = false, this.hiddenReason});

  factory ReviewPhoto.fromJson(Map<String, dynamic> j) => ReviewPhoto(
    id: j['id'] as String,
    path: j['path'] as String,
    hidden: j['status'] == 'hidden',
    hiddenReason: j['hidden_reason'] as String?,
  );

  final String id;
  final String path;

  /// Masquée par la boutique (motif communiqué au client).
  final bool hidden;
  final String? hiddenReason;
}

List<ReviewPhoto> _photos(Object? v) => [
  for (final p in (v as List? ?? const []).cast<Map<String, dynamic>>()) ReviewPhoto.fromJson(p),
];

/// Photo de la bande « Photos des clients », avec l'avis qu'elle accompagne (affiché dans la visionneuse).
class StripPhoto {
  const StripPhoto({required this.photo, required this.review});

  factory StripPhoto.fromJson(Map<String, dynamic> j) => StripPhoto(
    photo: ReviewPhoto.fromJson(j),
    review: ReviewItem(
      id: j['review_id'] as String,
      rating: (j['rating'] as num).toInt(),
      comment: j['comment'] as String?,
      author: j['author'] as String? ?? 'Client BurkiBuy',
      variant: j['variant'] as String?,
      createdAt: DateTime.parse(j['created_at'] as String),
    ),
  );

  final ReviewPhoto photo;
  final ReviewItem review;
}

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
    this.reply,
    this.repliedAt,
    this.replyBy,
    this.photos = const [],
    this.avatar,
  });

  factory ReviewItem.fromJson(Map<String, dynamic> j) => ReviewItem(
    avatar: j['avatar'] as String?,
    photos: _photos(j['photos']),
    reply: j['reply'] as String?,
    repliedAt: DateTime.tryParse(j['replied_at'] as String? ?? ''),
    replyBy: j['reply_by'] as String?,
    id: j['id'] as String,
    rating: (j['rating'] as num).toInt(),
    comment: j['comment'] as String?,
    author: j['author'] as String? ?? 'Client BurkiBuy',
    variant: j['variant'] as String?,
    createdAt: DateTime.parse(j['created_at'] as String),
  );

  final String id;
  final int rating;
  final String? comment;

  /// Photo du client ; vide : ses initiales (pas de photo, ou avis anonyme).
  final String? avatar;

  /// Prénom et initiale du nom, ou nom masqué (« A*i Z***o ») pour un avis anonyme.
  final String author;
  final String? variant;
  final DateTime createdAt;

  /// Réponse publique de la boutique (P2-A, C11).
  final String? reply;
  final DateTime? repliedAt;

  /// Qui a répondu : le nom de la boutique, ou BurkiBuy.
  final String? replyBy;

  /// Photos en ligne de l'avis (R2).
  final List<ReviewPhoto> photos;
}

class ProductReviews {
  const ProductReviews({
    required this.count,
    required this.items,
    this.average,
    this.distribution = const {},
    this.withPhotos = 0,
    this.photosCount = 0,
    this.strip = const [],
  });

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
      withPhotos: (j['with_photos'] as num? ?? 0).toInt(),
      photosCount: (j['photos_count'] as num? ?? 0).toInt(),
      strip: [for (final p in (j['photos'] as List? ?? const []).cast<Map<String, dynamic>>()) StripPhoto.fromJson(p)],
    );
  }

  final double? average;
  final int count;

  /// Nombre d'avis par note (1 à 5).
  final Map<int, int> distribution;
  final List<ReviewItem> items;

  /// Avis avec au moins une photo en ligne, photos en ligne, et les plus récentes (bande, 24 au plus) (R2).
  final int withPhotos;
  final int photosCount;
  final List<StripPhoto> strip;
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
    this.thumb,
    this.customer = const {},
    this.order = const {},
    this.reply,
    this.repliedAt,
    this.replyBy,
    this.photos = const [],
    this.productId,
    this.anonymous = false,
    this.shopName = 'BurkiBuy',
  });

  factory AdminReview.fromJson(Map<String, dynamic> j) => AdminReview(
    shopName: (j['shop'] as Map?)?['name'] as String? ?? 'BurkiBuy',
    productId: j['product_id'] as String?,
    anonymous: j['anonymous'] as bool? ?? false,
    photos: _photos(j['photos']),
    reply: j['reply'] as String?,
    repliedAt: DateTime.tryParse(j['replied_at'] as String? ?? ''),
    replyBy: j['reply_by'] as String?,
    thumb: j['thumb'] as String?,
    customer: (j['customer'] as Map?)?.cast<String, dynamic>() ?? const {},
    order: (j['order'] as Map?)?.cast<String, dynamic>() ?? const {},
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

  /// Boutique de l'article (lot 2).
  final String shopName;
  final String author;
  final String orderNumber;
  final DateTime createdAt;
  final String? thumb;

  /// Résumé du client (zone dépliable) : id, name, since, city, whatsapp (si customers.read), stats, reviews_count.
  final Map<String, dynamic> customer;

  /// Résumé de la commande : id, number, status, created_at, total_fcfa, city, paid_fcfa, pay_method, articles, thumbs.
  final Map<String, dynamic> order;

  /// Réponse publique de la boutique (P2-A, C11).
  final String? reply;
  final DateTime? repliedAt;

  /// Qui a répondu : le nom de la boutique, ou BurkiBuy.
  final String? replyBy;

  /// Toutes les photos de l'avis, masquées comprises (R2).
  final List<ReviewPhoto> photos;

  final String? productId;

  /// Nom et photo cachés aux autres clients ; l'équipe voit toujours qui a écrit.
  final bool anonymous;

  bool get hidden => status == 'hidden';
}

/// Carte de statistiques des avis.
typedef ReviewStats = ({
  int total,
  double average,
  int visible,
  int hidden,
  int week,
  int low,
  Map<int, int> byRating,
  int withPhotos,
  int hiddenPhotos,
});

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

  /// Publie ou modifie l'avis ; renvoie son identifiant.
  Future<String> submit(String orderItemId, {required int rating, String? comment, bool anonymous = false}) => _guard(
    () async => await _client.rpc<dynamic>(
      'submit_review',
      params: {'p_order_item_id': orderItemId, 'p_rating': rating, 'p_comment': comment, 'p_anonymous': anonymous},
    ) as String,
  );

  /// Photos de son propre avis, masquées comprises (RLS : les siennes seulement).
  Future<List<ReviewPhoto>> myPhotos(String reviewId) => _guard(() async {
    final rows = await _client
        .from('review_photos')
        .select('id, path, status, hidden_reason')
        .eq('review_id', reviewId)
        .order('position', ascending: true);
    return [for (final r in rows) ReviewPhoto.fromJson(r)];
  });

  /// Dépose une photo dans le dossier du client ; renvoie son chemin (rattaché ensuite par [setPhotos]).
  Future<String> uploadPhoto(Uint8List bytes, {String extension = 'jpg'}) => _guard(() async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) throw const CatalogFailure('Connectez-vous pour ajouter des photos.');
    final png = extension.toLowerCase() == 'png';
    final id = List.generate(16, (_) => Random.secure().nextInt(16).toRadixString(16)).join();
    final path = '$uid/$id.${png ? 'png' : 'jpg'}';
    await _client.storage
        .from(reviewPhotosBucket)
        .uploadBinary(path, bytes, fileOptions: FileOptions(contentType: png ? 'image/png' : 'image/jpeg'));
    return path;
  });

  /// Liste complète des photos de l'avis, dans l'ordre (8 au plus) ; celles retirées sont effacées par le serveur.
  Future<List<ReviewPhoto>> setPhotos(String reviewId, List<String> paths) => _guard(() async {
    final rows = await _client.rpc<List<dynamic>>(
      'set_review_photos',
      params: {'p_review_id': reviewId, 'p_paths': paths},
    );
    return [for (final r in rows.cast<Map<String, dynamic>>()) ReviewPhoto.fromJson(r)];
  });

  /// Lien signé d'une photo (lisible sans compte si l'avis et la photo sont en ligne).
  Future<String> photoUrl(String path) =>
      _guard(() async => _client.storage.from(reviewPhotosBucket).createSignedUrl(path, 3600));

  /// Masque ou remet une photo (catalog.manage) ; motif obligatoire pour masquer, communiqué au client.
  Future<void> setPhotoVisibility(String photoId, {required bool visible, String? reason}) => _guard(
    () async => _client.rpc<dynamic>(
      'set_review_photo_visibility',
      params: {'p_photo_id': photoId, 'p_visible': visible, 'p_reason': reason},
    ),
  );

  /// Lien signé de la photo d'un client (lisible par tous si son avis en ligne n'est pas anonyme).
  Future<String> avatarUrl(String path) =>
      _guard(() async => _client.storage.from('avatars').createSignedUrl(path, 3600));

  Future<void> delete(String reviewId) =>
      _guard(() async => _client.rpc<dynamic>('delete_my_review', params: {'p_id': reviewId}));

  Future<List<AdminReview>> adminList({String? status, String? shopId}) => _guard(() async {
    final rows = await _client.rpc<List<dynamic>>(
      'admin_list_reviews',
      params: {'p_status': status, 'p_limit': 100, 'p_shop_id': ?shopId},
    );
    return [for (final r in rows.cast<Map<String, dynamic>>()) AdminReview.fromJson(r)];
  });

  Future<ReviewStats> adminStats() => _guard(() async {
    final j = await _client.rpc<Map<String, dynamic>>('admin_review_stats');
    int n(String k) => (j[k] as num? ?? 0).toInt();
    final by = (j['by_rating'] as Map?) ?? const {};
    return (
      total: n('total'),
      average: (j['average'] as num? ?? 0).toDouble(),
      visible: n('visible'),
      hidden: n('hidden'),
      week: n('week'),
      low: n('low'),
      byRating: {for (var k = 1; k <= 5; k++) k: (by['$k'] as num? ?? 0).toInt()},
      withPhotos: n('with_photos'),
      hiddenPhotos: n('hidden_photos'),
    );
  });

  /// Répond publiquement à un avis ; une réponse vide la supprime. Le client est prévenu à la première réponse.
  Future<void> reply(String reviewId, String text) => _guard(
    () async => _client.rpc<dynamic>(
      'admin_review_reply',
      params: {'p_review_id': reviewId, 'p_reply': text.trim().isEmpty ? null : text.trim()},
    ),
  );

  /// Réponse du vendeur à un avis de ses articles ; vide : sa réponse est supprimée.
  Future<void> sellerReply(String reviewId, String text) => _guard(
    () async => _client.rpc<dynamic>(
      'seller_review_reply',
      params: {'p_review_id': reviewId, 'p_reply': text.trim().isEmpty ? null : text.trim()},
    ),
  );

  Future<void> setVisibility(String id, {required bool visible, String? reason}) => _guard(
    () async =>
        _client.rpc<dynamic>('set_review_visibility', params: {'p_id': id, 'p_visible': visible, 'p_reason': reason}),
  );
}

import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/supabase/providers.dart';
import '../banners/banner_design.dart';
import 'seller_orders.dart';
import '../reviews/data/reviews_repository.dart' show ReviewItem;
import '../catalog/data/catalog_repository.dart';
import '../catalog/domain/shop_models.dart';

/// Place de marché (lot V1-C) : ma boutique, mes articles, badge, boutique vue par le client, signalement.
/// Les droits et les règles sont contrôlés par la base ; l'application ne fait qu'afficher.

enum SellerType {
  individual('Particulier'),
  company('Entreprise');

  const SellerType(this.label);
  final String label;

  static SellerType parse(Object? v) => v == 'company' ? company : individual;
}

/// Options réglées par BurkiBuy (Paramètres › Place de marché).
class MarketplaceInfo {
  const MarketplaceInfo({
    this.openEnabled = true,
    this.badgeEnabled = true,
    this.pickupEnabled = true,
    this.reportsEnabled = true,
    this.brandProposals = true,
    this.reviewReplies = true,
    this.commissionRate,
  });

  factory MarketplaceInfo.fromJson(Map<String, dynamic> j) => MarketplaceInfo(
    openEnabled: j['open_enabled'] != false,
    badgeEnabled: j['badge_enabled'] != false,
    pickupEnabled: j['pickup_enabled'] != false,
    reportsEnabled: j['reports_enabled'] != false,
    brandProposals: j['brand_proposals'] == true,
    reviewReplies: j['review_replies'] == true,
    commissionRate: j['commission_rate'] as num?,
  );

  final bool openEnabled;
  final bool badgeEnabled;
  final bool pickupEnabled;
  final bool reportsEnabled;

  /// Le vendeur peut proposer une marque absente de la liste.
  final bool brandProposals;

  /// Le vendeur peut répondre aux avis de ses articles.
  final bool reviewReplies;

  /// Taux général ; null tant que BurkiBuy ne l'a pas réglé.
  final num? commissionRate;
}

/// « 8 % », « 7,5 % ».
String rateLabel(num rate) =>
    '${rate == rate.roundToDouble() ? rate.toInt() : rate.toString().replaceAll(RegExp(r'0+$'), '').replaceAll('.', ',')} %';

class MyShop {
  const MyShop({
    required this.id,
    required this.name,
    required this.type,
    required this.city,
    required this.status,
    required this.createdAt,
    this.description,
    this.district,
    this.logoPath,
    this.bannerPath,
    this.bannerState = 'off',
    this.pickup = false,
    this.cod = false,
    this.returnDays,
    this.returnDaysCommon = 7,
    this.returnDaysMax = 90,
    this.verified = false,
    this.suspendedReason,
    this.whatsapp,
    this.commissionRate,
    this.badgeStatus,
    this.badgeReason,
    this.debtBlocked = false,
    this.categoryRates = const [],
  });

  factory MyShop.fromJson(Map<String, dynamic> j) {
    final badge = j['badge'] as Map<String, dynamic>?;
    return MyShop(
      id: j['id'] as String,
      name: j['name'] as String,
      type: SellerType.parse(j['seller_type']),
      city: j['city'] as String,
      status: j['status'] as String,
      createdAt: DateTime.parse(j['created_at'] as String).toLocal(),
      description: j['description'] as String?,
      district: j['district'] as String?,
      logoPath: j['logo_path'] as String?,
      bannerPath: j['banner_path'] as String?,
      bannerState: j['banner_state'] as String? ?? 'off',
      pickup: j['pickup_enabled'] == true,
      cod: j['cod_enabled'] == true,
      returnDays: (j['return_days'] as num?)?.toInt(),
      returnDaysCommon: (j['return_days_common'] as num?)?.toInt() ?? 7,
      returnDaysMax: (j['return_days_max'] as num?)?.toInt() ?? 90,
      verified: j['verified'] == true,
      suspendedReason: j['suspended_reason'] as String?,
      whatsapp: j['whatsapp'] as String?,
      commissionRate: j['commission_rate'] as num?,
      badgeStatus: badge?['status'] as String?,
      badgeReason: badge?['reason'] as String?,
      debtBlocked: j['debt_blocked'] == true,
      categoryRates: [
        for (final c in (j['category_rates'] as List? ?? const []).cast<Map<String, dynamic>>())
          (id: c['id'] as String, name: c['name'] as String, rate: c['rate'] as num),
      ],
    );
  }

  final String id;
  final String name;
  final SellerType type;
  final String city;

  /// open ou suspended (une boutique fermée n'est plus renvoyée).
  final String status;
  final DateTime createdAt;

  /// Paiement à la livraison : réglé par BurkiBuy, le vendeur le voit sans le changer.
  final bool cod;
  final String? description;
  final String? district;
  final String? logoPath;
  final String? bannerPath;

  /// on, verified_only (réservées aux boutiques vérifiées) ou off (coupées par BurkiBuy).
  final String bannerState;
  final bool pickup;

  /// Délai de retour propre ; null : délai commun.
  final int? returnDays;
  final int returnDaysCommon;
  final int returnDaysMax;
  final bool verified;
  final String? suspendedReason;
  final String? whatsapp;
  final num? commissionRate;

  /// Taux propres à des catégories (lot 5) ; vide si la boutique a son taux.
  final List<({String id, String name, num rate})> categoryRates;

  /// pending, approved, rejected ; null : jamais demandé.
  final String? badgeStatus;
  final String? badgeReason;

  /// Suspendue parce que la somme due à BurkiBuy a atteint la limite : elle rouvre dès le règlement vérifié.
  final bool debtBlocked;

  bool get suspended => status == 'suspended';
}

/// Article dans « Mes articles ».
class SellerProduct {
  const SellerProduct({
    required this.id,
    required this.name,
    required this.state,
    required this.available,
    this.priceFcfa,
    this.promoFcfa,
    this.thumbPath,
    this.withdrawnReason,
    this.lowStock = false,
    this.category,
    this.sold = 0,
  });

  factory SellerProduct.fromJson(Map<String, dynamic> j) {
    final now = DateTime.now();
    final from = DateTime.tryParse(j['promo_starts_at'] as String? ?? '');
    final to = DateTime.tryParse(j['promo_ends_at'] as String? ?? '');
    final live = (from == null || !now.isBefore(from)) && (to == null || now.isBefore(to));
    return SellerProduct(
      id: j['id'] as String,
      name: j['name'] as String,
      state: j['state'] as String,
      available: (j['available'] as num?)?.toInt() ?? 0,
      priceFcfa: (j['price_fcfa'] as num?)?.toInt(),
      promoFcfa: live ? (j['promo_price_fcfa'] as num?)?.toInt() : null,
      thumbPath: j['thumb_path'] as String?,
      withdrawnReason: j['withdrawn_reason'] as String?,
      lowStock: j['low_stock'] == true,
      category: j['category'] as String?,
      sold: (j['sold'] as num? ?? 0).toInt(),
    );
  }

  final String id;
  final String name;

  /// published, draft, archived ou withdrawn (retiré par BurkiBuy).
  final String state;
  final int available;
  final int? priceFcfa;
  final int? promoFcfa;
  final String? thumbPath;
  final String? withdrawnReason;
  final bool lowStock;
  final String? category;
  final int sold;
}

class SellerProducts {
  const SellerProducts({this.counts = const {}, this.items = const []});

  factory SellerProducts.fromJson(Map<String, dynamic> j) => SellerProducts(
    counts: {for (final e in (j['counts'] as Map<String, dynamic>).entries) e.key: (e.value as num).toInt()},
    items: [for (final i in (j['items'] as List).cast<Map<String, dynamic>>()) SellerProduct.fromJson(i)],
  );

  final Map<String, int> counts;
  final List<SellerProduct> items;

  int count(String filter) => counts[filter] ?? 0;
}

/// Pièce demandée pour le badge.
enum ShopDocument {
  idFront('id_front'),
  idBack('id_back'),
  rccm('rccm'),
  ifu('ifu');

  const ShopDocument(this.db);
  final String db;
}

enum ReportReason {
  forbidden('Produit interdit', 'Drogue, tabac, arme, médicament…'),
  counterfeit('Contrefaçon', 'Fausse marque'),
  fraud('Arnaque', 'Prix ou article trompeur'),
  offensive('Contenu choquant', 'Photo ou texte'),
  other('Autre', 'À préciser ci-dessous');

  const ReportReason(this.label, this.hint);
  final String label;
  final String hint;
}

/// Photo choisie sur le téléphone, prête à être envoyée.
class PickedPhoto {
  const PickedPhoto(this.bytes, this.extension);
  final Uint8List bytes;
  final String extension;

  String get contentType => switch (extension) {
    'png' => 'image/png',
    'webp' => 'image/webp',
    _ => 'image/jpeg',
  };
}

typedef PhotoPicker = Future<PickedPhoto?> Function(ImageSource source);

/// Appareil photo ou galerie (remplaçable dans les tests). Réduite à 1600 px : légère sur un réseau mobile.
final shopPhotoPickerProvider = Provider<PhotoPicker>(
  (ref) => (source) async {
    final f = await ImagePicker().pickImage(source: source, maxWidth: 1600, maxHeight: 1600, imageQuality: 85);
    if (f == null) return null;
    final ext = f.name.contains('.') ? f.name.split('.').last.toLowerCase() : 'jpg';
    return PickedPhoto(await f.readAsBytes(), const {'png', 'webp'}.contains(ext) ? ext : 'jpg');
  },
);

/// Refus de nos fonctions : le message français dit pourquoi (« votre propre boutique », etc.) ; le reste est traduit.
Future<T> shopGuard<T>(Future<T> Function() action) async {
  try {
    return await action();
  } on PostgrestException catch (e) {
    if (e.code == '42501' && !e.message.startsWith('permission denied')) throw CatalogFailure(e.message);
    throw mapCatalogError(e);
  } catch (e) {
    throw mapCatalogError(e);
  }
}

class ShopsRepository {
  ShopsRepository(this._client);

  final SupabaseClient _client;

  static const documentsBucket = 'shop-documents';

  Future<T> _guard<T>(Future<T> Function() action) => shopGuard(action);

  Future<MarketplaceInfo> info() =>
      _guard(() async => MarketplaceInfo.fromJson(await _client.rpc<Map<String, dynamic>>('marketplace_info')));

  Future<MyShop?> myShop() => _guard(() async {
    final r = await _client.rpc<Map<String, dynamic>?>('my_shop');
    return r == null ? null : MyShop.fromJson(r);
  });

  Future<String> open({
    required String name,
    required SellerType type,
    required String city,
    required String whatsapp,
    required bool acceptTerms,
    String? district,
    String? description,
    bool pickup = false,
  }) => _guard(
    () => _client.rpc<String>(
      'open_shop',
      params: {
        'p_name': name,
        'p_seller_type': type.name,
        'p_city': city,
        'p_whatsapp': whatsapp,
        'p_accept_terms': acceptTerms,
        'p_district': district,
        'p_description': description,
        'p_pickup_enabled': pickup,
      },
    ),
  );

  Future<void> update(String shopId, Map<String, Object?> changes) =>
      _guard(() => _client.rpc<dynamic>('update_shop', params: {'p_shop_id': shopId, 'p_changes': changes}));

  /// Envoie le logo, puis l'enregistre. L'ancien fichier est effacé par le serveur.
  Future<void> setLogo(String shopId, PickedPhoto photo) => _setImage(shopId, 'logo_path', photo);

  /// Bannière, déjà recadrée ; null la retire.
  Future<void> setBanner(String shopId, PickedPhoto? photo) =>
      photo == null ? update(shopId, {'banner_path': null}) : _setImage(shopId, 'banner_path', photo);

  Future<void> _setImage(String shopId, String field, PickedPhoto photo) => _guard(() async {
    final path = 'boutiques/$shopId/${randomFileId()}.${photo.extension}';
    await _client.storage
        .from(catalogBucket)
        .uploadBinary(path, photo.bytes, fileOptions: FileOptions(contentType: photo.contentType));
    await _client.rpc<dynamic>(
      'update_shop',
      params: {
        'p_shop_id': shopId,
        'p_changes': {field: path},
      },
    );
  });

  Future<void> close(String shopId, String confirmation) => _guard(
    () => _client.rpc<dynamic>('close_my_shop', params: {'p_shop_id': shopId, 'p_confirmation': confirmation}),
  );

  /// Pièces envoyées dans le dossier privé de la boutique, puis demande de contrôle. Si la demande est refusée,
  /// les fichiers envoyés sont retirés.
  Future<void> requestBadge(
    String shopId, {
    required SellerType type,
    required Map<ShopDocument, PickedPhoto> documents,
    String? legalName,
    String? rccm,
    String? ifu,
  }) => _guard(() async {
    final bucket = _client.storage.from(documentsBucket);
    final sent = <String>[];
    try {
      final docs = <Map<String, String>>[];
      for (final e in documents.entries) {
        final path = '$shopId/${randomFileId()}.${e.value.extension}';
        await bucket.uploadBinary(path, e.value.bytes, fileOptions: FileOptions(contentType: e.value.contentType));
        sent.add(path);
        docs.add({'kind': e.key.db, 'path': path});
      }
      await _client.rpc<dynamic>(
        'request_shop_badge',
        params: {
          'p_shop_id': shopId,
          'p_seller_type': type.name,
          'p_documents': docs,
          'p_legal_name': legalName,
          'p_rccm': rccm,
          'p_ifu': ifu,
        },
      );
    } catch (_) {
      if (sent.isNotEmpty) await bucket.remove(sent).then((_) {}, onError: (_) {});
      rethrow;
    }
  });

  Future<SellerProducts> myProducts({String filter = 'all', String search = '', String sort = 'recent'}) => _guard(
    () async => SellerProducts.fromJson(
      await _client.rpc<Map<String, dynamic>>(
        'my_shop_products',
        params: {
          'p_filter': filter,
          'p_search': search.trim().isEmpty ? null : search.trim(),
          'p_limit': 200,
          'p_sort': sort,
        },
      ),
    ),
  );

  Future<void> publish(String productId) => _guard(
    () => _client.rpc<dynamic>(
      'save_shop_product',
      params: {
        'p_product_id': productId,
        'p_changes': {'status': 'published'},
      },
    ),
  );

  Future<SellerOrders> orders() => _guard(
    () async =>
        SellerOrders.fromJson(await _client.rpc<Map<String, dynamic>>('my_shop_orders', params: {'p_limit': 200})),
  );

  Future<SellerOrder> order(String id) => _guard(
    () async =>
        SellerOrder.fromJson(await _client.rpc<Map<String, dynamic>>('my_shop_order', params: {'p_order_id': id})),
  );

  /// Étape suivante d'une commande. [payment] à la remise : « cash » (gardé par le vendeur) ou « mobile » (à BurkiBuy).
  Future<void> orderStep(String id, String action, {String? reason, String? payment}) => _guard(
    () => _client.rpc<dynamic>(
      'my_shop_order_step',
      params: {'p_order_id': id, 'p_action': action, 'p_reason': reason, 'p_payment': payment},
    ),
  );

  /// Boutique vue par le client ; null si elle est fermée ou suspendue.
  Future<ShopSeller?> seller(String shopId) => _guard(() async {
    final r = await _client.from('shops').select(ShopSeller.columns).eq('id', shopId).maybeSingle();
    return r == null ? null : ShopSeller.fromJson(r);
  });

  /// Bannière, note et avis d'une boutique ouverte ; null sinon.
  Future<ShopPageInfo?> page(String shopId) => _guard(() async {
    final r = await _client.rpc<Map<String, dynamic>?>('site_shop', params: {'p_id': shopId});
    return r == null ? null : ShopPageInfo.fromJson(r);
  });

  Future<void> report(String shopId, ReportReason reason, {String? details, String? productId}) => _guard(
    () => _client.rpc<dynamic>(
      'report_shop',
      params: {'p_shop_id': shopId, 'p_reason': reason.name, 'p_details': details, 'p_product_id': productId},
    ),
  );
}

/// Adresse d'une boutique sur le site, pour la partager.
String shopLink(String id) => 'https://burkibuy.com/app/boutique/$id';

/// Ce que la page d'une boutique ajoute aux colonnes publiques (`site_shop`).
class ShopPageInfo {
  const ShopPageInfo({
    this.design,
    this.alerted = false,
    this.banner,
    this.rating,
    this.reviews = 0,
    this.reviewItems = const [],
  });

  factory ShopPageInfo.fromJson(Map<String, dynamic> j) => ShopPageInfo(
    design: BannerDesign.fromJson(j['banner_view'] as Map<String, dynamic>?),
    alerted: j['alerted'] == true,
    banner: j['banner'] as String?,
    rating: (j['rating'] as num?)?.toDouble(),
    reviews: (j['reviews'] as num?)?.toInt() ?? 0,
    reviewItems: [
      for (final r in (j['avis'] as List? ?? const []).cast<Map<String, dynamic>>())
        (review: ReviewItem.fromJson(r), product: r['product'] as String? ?? ''),
    ],
  );

  /// Bannière faite d'un modèle ; elle passe avant l'image.
  final BannerDesign? design;

  /// Je serai prévenu à la réouverture.
  final bool alerted;
  final String? banner;
  final double? rating;
  final int reviews;
  final List<({ReviewItem review, String product})> reviewItems;
}

/// Nom de fichier imprévisible.
String randomFileId() {
  final r = Random.secure();
  return List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}

Duration? _noRetry(int count, Object error) => null;

final shopsRepositoryProvider = Provider<ShopsRepository>((ref) => ShopsRepository(ref.watch(supabaseClientProvider)));

final marketplaceInfoProvider = FutureProvider.autoDispose<MarketplaceInfo>(
  (ref) => ref.watch(shopsRepositoryProvider).info(),
  retry: _noRetry,
);

/// Ma boutique ; null si je n'en ai pas (toujours null pour un visiteur).
final myShopProvider = FutureProvider.autoDispose<MyShop?>(
  (ref) async => ref.watch(isGuestProvider) ? null : await ref.watch(shopsRepositoryProvider).myShop(),
  retry: _noRetry,
);

final myShopProductsProvider = FutureProvider.autoDispose
    .family<SellerProducts, ({String filter, String search, String sort})>(
      (ref, f) => ref.watch(shopsRepositoryProvider).myProducts(filter: f.filter, search: f.search, sort: f.sort),
      retry: _noRetry,
    );

final shopPageProvider = FutureProvider.autoDispose.family<ShopPageInfo?, String>(
  (ref, id) => ref.watch(shopsRepositoryProvider).page(id),
  retry: _noRetry,
);

final shopSellerProvider = FutureProvider.autoDispose.family<ShopSeller?, String>(
  (ref, id) => ref.watch(shopsRepositoryProvider).seller(id),
  retry: _noRetry,
);

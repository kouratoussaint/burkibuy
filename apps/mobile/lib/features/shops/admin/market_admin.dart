import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/supabase/providers.dart';
import '../../catalog/data/catalog_repository.dart' show ProductSummary;
import '../shops.dart';

/// Market place dans la console Android (maquettes V1-A validées le 25/12/2026) : vendeurs, signalements, badges,
/// réglages. Mêmes fonctions que la console Web ; chaque droit est contrôlé par la base.

const shopFilters = [
  ('all', 'Toutes'),
  ('open', 'Ouvertes'),
  ('badge_pending', 'Vérification demandée'),
  ('suspended', 'Suspendues'),
  ('closed', 'Fermées'),
];

class AdminShop {
  const AdminShop({
    required this.id,
    required this.name,
    required this.type,
    required this.city,
    required this.status,
    required this.createdAt,
    this.district,
    this.logoPath,
    this.bannerPath,
    this.isPlatform = false,
    this.pickup = false,
    this.cod = false,
    this.verified = false,
    this.badgePending = false,
    this.ownerName,
    this.whatsapp,
    this.ownRate,
    this.carrier,
    this.suspendedReason,
    this.debtBlocked = false,
    this.debtFcfa = 0,
    this.productsOnline = 0,
    this.openReports = 0,
  });

  factory AdminShop.fromJson(Map<String, dynamic> j) => AdminShop(
    id: j['id'] as String,
    name: j['name'] as String,
    type: SellerType.parse(j['seller_type']),
    city: j['city'] as String,
    status: j['status'] as String,
    createdAt: DateTime.parse(j['created_at'] as String).toLocal(),
    district: j['district'] as String?,
    logoPath: j['logo_path'] as String?,
    bannerPath: j['banner_path'] as String?,
    isPlatform: j['is_platform'] == true,
    pickup: j['pickup_enabled'] == true,
    cod: j['cod_enabled'] == true,
    verified: j['verified'] == true,
    badgePending: j['badge_pending'] == true,
    ownerName: j['owner_name'] as String?,
    whatsapp: j['whatsapp'] as String?,
    ownRate: j['own_rate'] as num?,
    carrier: j['carrier'] as String?,
    suspendedReason: j['suspended_reason'] as String?,
    debtBlocked: j['debt_blocked'] == true,
    debtFcfa: (j['debt_fcfa'] as num?)?.toInt() ?? 0,
    productsOnline: (j['products_online'] as num?)?.toInt() ?? 0,
    openReports: (j['open_reports'] as num?)?.toInt() ?? 0,
  );

  final String id;
  final String name;
  final SellerType type;
  final String city;

  /// open, suspended ou closed.
  final String status;
  final DateTime createdAt;
  final String? district;
  final String? logoPath;
  final String? bannerPath;
  final bool isPlatform;
  final bool pickup;
  final bool verified;
  final bool badgePending;
  final String? ownerName;
  final String? whatsapp;
  final num? ownRate;

  /// Paiement à la livraison accepté (réglé par BurkiBuy, 29/12/2026).
  final bool cod;

  /// Qui livre cette boutique : « seller », « platform », ou vide pour suivre la règle générale.
  final String? carrier;
  final String? suspendedReason;

  /// Bloquée par la somme due à BurkiBuy, et cette somme.
  final bool debtBlocked;
  final int debtFcfa;
  final int productsOnline;
  final int openReports;

  String get place => [?district, city].join(', ');
}

class AdminShops {
  const AdminShops({this.counts = const {}, this.items = const [], this.generalRate});

  factory AdminShops.fromJson(Map<String, dynamic> j) => AdminShops(
    counts: {for (final e in (j['counts'] as Map<String, dynamic>).entries) e.key: (e.value as num).toInt()},
    items: [for (final i in (j['items'] as List).cast<Map<String, dynamic>>()) AdminShop.fromJson(i)],
    generalRate: j['general_rate'] as num?,
  );

  final Map<String, int> counts;
  final List<AdminShop> items;
  final num? generalRate;
}

/// Articles d'une boutique : ceux de l'état demandé, et le nombre par état (« all », « published », « out »…).
typedef AdminShopGoods = ({List<ProductSummary> items, Map<String, int> counts});

class ShopReport {
  const ShopReport({
    required this.id,
    required this.reason,
    required this.status,
    required this.createdAt,
    required this.shopId,
    required this.shopName,
    this.details,
    this.handledAt,
    this.shopVerified = false,
    this.shopIsPlatform = false,
    this.productId,
    this.productName,
    this.productPrice,
    this.productOnline = false,
    this.productThumb,
  });

  factory ShopReport.fromJson(Map<String, dynamic> j) => ShopReport(
    id: j['id'] as String,
    reason: ReportReason.values.asNameMap()[j['reason']] ?? ReportReason.other,
    status: j['status'] as String,
    createdAt: DateTime.parse(j['created_at'] as String).toLocal(),
    shopId: j['shop_id'] as String,
    shopName: j['shop_name'] as String,
    details: j['details'] as String?,
    handledAt: DateTime.tryParse(j['handled_at'] as String? ?? '')?.toLocal(),
    shopVerified: j['shop_verified'] == true,
    shopIsPlatform: j['shop_is_platform'] == true,
    productId: j['product_id'] as String?,
    productName: j['product_name'] as String?,
    productPrice: (j['product_price'] as num?)?.toInt(),
    productOnline: j['product_status'] == 'published',
    productThumb: j['product_thumb'] as String?,
  );

  final String id;
  final ReportReason reason;

  /// open, dismissed, product_removed ou shop_suspended.
  final String status;
  final DateTime createdAt;
  final String shopId;
  final String shopName;
  final String? details;
  final DateTime? handledAt;
  final bool shopVerified;
  final bool shopIsPlatform;
  final String? productId;
  final String? productName;
  final int? productPrice;
  final bool productOnline;
  final String? productThumb;

  bool get isOpen => status == 'open';
  String get title => productName ?? 'Boutique $shopName';
  String get outcome => switch (status) {
    'product_removed' => 'Article retiré',
    'shop_suspended' => 'Boutique suspendue',
    'dismissed' => 'Classé sans suite',
    _ => 'À traiter',
  };
}

/// Un même article (ou une même boutique) signalé plusieurs fois : une seule ligne à traiter.
List<List<ShopReport>> groupReports(List<ShopReport> open) {
  final groups = <String, List<ShopReport>>{};
  for (final r in open) {
    groups.putIfAbsent(r.productId ?? 'shop:${r.shopId}', () => []).add(r);
  }
  return groups.values.toList();
}

enum ReportAction {
  removeProduct('remove_product', 'Retirer l’article', 'Le vendeur ne peut pas le remettre en ligne'),
  suspendShop('suspend_shop', 'Suspendre la boutique', 'Tous ses articles sont hors ligne'),
  dismiss('dismiss', 'Classer sans suite', null);

  const ReportAction(this.db, this.label, this.hint);
  final String db;
  final String label;
  final String? hint;
}

class BadgeRequest {
  const BadgeRequest({
    required this.id,
    required this.shopId,
    required this.shopName,
    required this.city,
    required this.type,
    required this.createdAt,
    this.ownerName,
    this.whatsapp,
    this.legalName,
    this.rccm,
    this.ifu,
    this.documents = const [],
    this.documentMinutes = 10,
  });

  factory BadgeRequest.fromJson(Map<String, dynamic> j) => BadgeRequest(
    id: j['id'] as String,
    shopId: j['shop_id'] as String,
    shopName: j['shop_name'] as String,
    city: j['city'] as String,
    type: SellerType.parse(j['seller_type']),
    createdAt: DateTime.parse(j['created_at'] as String).toLocal(),
    ownerName: j['owner_name'] as String?,
    whatsapp: j['whatsapp'] as String?,
    legalName: j['legal_name'] as String?,
    rccm: j['rccm'] as String?,
    ifu: j['ifu'] as String?,
    documents: [
      for (final d in (j['documents'] as List? ?? const []).cast<Map<String, dynamic>>())
        (id: d['id'] as String, kind: ShopDocument.values.firstWhere((k) => k.db == d['kind'])),
    ],
    documentMinutes: (j['document_minutes'] as num?)?.toInt() ?? 10,
  );

  final String id;
  final String shopId;
  final String shopName;
  final String city;
  final SellerType type;
  final DateTime createdAt;
  final String? ownerName;
  final String? whatsapp;
  final String? legalName;
  final String? rccm;
  final String? ifu;
  final List<({String id, ShopDocument kind})> documents;

  /// Durée de lecture d'une pièce après son ouverture (réglable).
  final int documentMinutes;
}

/// Réglages de la market place : clé, valeur. Les nombres gardent leurs bornes, les mêmes que sur le Web.
class MarketSettings {
  const MarketSettings(this.values, {this.rate});

  static const switches = {
    'marketplace.open_enabled': true,
    'marketplace.badge_enabled': true,
    'marketplace.pickup_enabled': true,
    'marketplace.reports_enabled': true,
    'marketplace.staff_edits_products': false,
    'marketplace.brand_proposals': true,
    'marketplace.review_replies': true,
    'marketplace.questions': true,
    'addresses.position': true,
    'addresses.voice': true,
    'team.invitation_email': true,
    'marketplace.brand_auto': false,
    'marketplace.banners_enabled': true,
    'marketplace.banners_verified_only': false,
    'marketplace.seller_promos': true,
    'marketplace.seller_codes': true,
    'marketplace.pause_enabled': true,
    'marketplace.thanks_enabled': true,
    'site.empty_types': true,
    'returns.client_pays': true,
  };

  /// (libellé, valeur de départ, minimum, maximum)
  static const numbers = {
    'marketplace.return_days_max': ('Délai de retour le plus long', 90, 1, 365),
    'marketplace.pause_max_days': ('Pause la plus longue', 60, 1, 365),
    'marketplace.max_products': ('Articles par boutique', 0, 0, 100000),
    'marketplace.max_photos': ('Photos par article', 10, 1, 50),
    'marketplace.brand_pending_max': ('Marques en attente par boutique', 10, 1, 200),
    'returns.seller_hours': ('Réponse du vendeur à un retour', 48, 1, 336),
    'returns.remind_hours': ('Rappel avant la fin du délai', 12, 0, 335),
    'returns.contest_days': ('Contester un refus', 3, 0, 60),
    'marketplace.reports_daily_max': ('Signalements par jour', 10, 1, 100),
    'marketplace.document_minutes': ('Lecture d’une pièce', 10, 1, 60),
    'team.invitation_days': ('Durée d’une invitation', 7, 1, 90),
  };
  static const blockedWords = 'marketplace.blocked_words';

  /// Message envoyé à une personne invitée ; vide : le texte de départ.
  static const invitationMessage = 'team.invitation_message';

  final Map<String, dynamic> values;

  /// Commission générale ; null tant qu'elle n'est pas réglée.
  final num? rate;

  bool isOn(String key) => values[key] is bool ? values[key] as bool : switches[key]!;
  int number(String key) => (values[key] as num?)?.toInt() ?? numbers[key]!.$2;
  String get invitation => values[invitationMessage] as String? ?? '';
  List<String> get words => [
    for (final w in (values[blockedWords] as List? ?? const []))
      if (w is String) w,
  ];
}

/// « 7,5 » → 7.5 ; null si ce n'est pas un taux entre 0 et 100 avec deux décimales au plus.
num? parseRate(String input) {
  final t = input.replaceAll(RegExp(r'[\s%]'), '').replaceAll(',', '.');
  if (!RegExp(r'^\d{1,3}(\.\d{1,2})?$').hasMatch(t)) return null;
  final v = num.parse(t);
  return v <= 100 ? v : null;
}

class MarketAdminRepository {
  MarketAdminRepository(this._client);

  final SupabaseClient _client;

  Future<T> _guard<T>(Future<T> Function() action) => shopGuard(action);

  Future<void> _run(String name, Map<String, dynamic> params) =>
      _guard(() => _client.rpc<dynamic>(name, params: params));

  Future<void> removeBanner(String shopId, String reason) =>
      _run('admin_remove_shop_banner', {'p_shop_id': shopId, 'p_reason': reason});

  static const pageSize = 50;

  Future<AdminShops> shops({String filter = 'all', String search = '', int page = 0}) => _guard(
    () async => AdminShops.fromJson(
      await _client.rpc<Map<String, dynamic>>(
        'admin_shops',
        params: {
          'p_search': search.isEmpty ? null : search,
          'p_filter': filter,
          'p_limit': pageSize,
          'p_offset': page * pageSize,
        },
      ),
    ),
  );

  /// Une boutique (même fermée) et le taux général ; null si elle n'existe plus.
  Future<({AdminShop shop, num? generalRate})?> shop(String id) async {
    for (final filter in const ['all', 'closed']) {
      final r = await shops(filter: filter, search: id);
      final s = r.items.where((s) => s.id == id).firstOrNull;
      if (s != null) return (shop: s, generalRate: r.generalRate);
    }
    return null;
  }

  /// Articles en ligne d'une boutique (200 au plus).
  Future<AdminShopGoods> products(String shopId, {String status = 'all'}) => _guard(() async {
    final r = await _client.rpc<Map<String, dynamic>>(
      'admin_list_products',
      params: {
        'p_shop_ids': [shopId],
        'p_status': status,
        'p_limit': 200,
      },
    );
    return (
      items: [for (final i in (r['items'] as List).cast<Map<String, dynamic>>()) ProductSummary.fromList(i)],
      counts: {for (final e in (r['counts'] as Map).entries) e.key as String: (e.value as num).toInt()},
    );
  });

  /// Rappelle au vendeur ses commandes à confirmer (une fois par heure au plus).
  Future<void> remindShop(String shopId) => _run('admin_remind_shop', {'p_shop_id': shopId});

  Future<void> setSuspended(String shopId, {required bool suspended, String? reason}) =>
      _run('admin_set_shop_suspended', {'p_shop_id': shopId, 'p_suspended': suspended, 'p_reason': reason});

  /// [shopId] vide : taux général. [rate] vide pour une boutique : retour au taux général.
  Future<void> setCommission(num? rate, {String? shopId}) =>
      _run('admin_set_commission', {'p_rate': rate, 'p_shop_id': shopId});

  Future<void> setCod(String shopId, bool enabled) =>
      _run('admin_set_shop_cod', {'p_shop_id': shopId, 'p_enabled': enabled});

  Future<void> setCarrier(String shopId, String? carrier) =>
      _run('admin_set_shop_carrier', {'p_shop_id': shopId, 'p_carrier': carrier});

  Future<void> withdrawProduct(String productId, String reason) =>
      _run('admin_set_product_withdrawn', {'p_product_id': productId, 'p_reason': reason});

  Future<List<ShopReport>> reports({required bool openOnly}) => _guard(() async {
    final rows = await _client.rpc<List<dynamic>>('admin_shop_reports', params: {'p_open_only': openOnly});
    return [for (final r in rows.cast<Map<String, dynamic>>()) ShopReport.fromJson(r)];
  });

  /// Retirer ou suspendre règle tous les signalements du groupe en une fois ; classer se fait un par un.
  Future<void> handleReports(List<ShopReport> group, ReportAction action, String? reason) async {
    for (final r in action == ReportAction.dismiss ? group : [group.first]) {
      await _run('admin_handle_report', {'p_report_id': r.id, 'p_action': action.db, 'p_reason': reason});
    }
  }

  Future<List<BadgeRequest>> badges() => _guard(() async {
    final rows = await _client.rpc<List<dynamic>>('admin_badge_requests');
    return [for (final r in rows.cast<Map<String, dynamic>>()) BadgeRequest.fromJson(r)];
  });

  Future<void> decideBadge(String id, {required bool approve, String? reason}) =>
      _run('admin_decide_badge', {'p_request_id': id, 'p_approve': approve, 'p_reason': reason});

  /// Inscrit l'ouverture au journal, puis donne un lien temporaire vers la pièce.
  Future<String> openDocument(String documentId) => _guard(() async {
    final path = await _client.rpc<String>('admin_open_shop_document', params: {'p_document_id': documentId});
    return _client.storage.from(ShopsRepository.documentsBucket).createSignedUrl(path, 300);
  });

  Future<MarketSettings> settings() => _guard(() async {
    final v = await _client.rpc<Map<String, dynamic>>('admin_get_settings');
    return MarketSettings(v, rate: v['marketplace.commission_rate'] as num?);
  });

  Future<void> saveSettings(Map<String, dynamic> values) => _run('admin_update_settings', {'p_values': values});
}

Duration? _noRetry(int count, Object error) => null;

final marketAdminRepositoryProvider = Provider<MarketAdminRepository>(
  (ref) => MarketAdminRepository(ref.watch(supabaseClientProvider)),
);

final adminShopProvider = FutureProvider.autoDispose.family<({AdminShop shop, num? generalRate})?, String>(
  (ref, id) => ref.watch(marketAdminRepositoryProvider).shop(id),
  retry: _noRetry,
);

final adminShopProductsProvider = FutureProvider.autoDispose.family<AdminShopGoods, (String, String)>(
  (ref, k) => ref.watch(marketAdminRepositoryProvider).products(k.$1, status: k.$2),
);

/// À traiter (vrai) ou tous (faux).
final shopReportsProvider = FutureProvider.autoDispose.family<List<ShopReport>, bool>(
  (ref, openOnly) => ref.watch(marketAdminRepositoryProvider).reports(openOnly: openOnly),
  retry: _noRetry,
);

final badgeRequestsProvider = FutureProvider.autoDispose<List<BadgeRequest>>(
  (ref) => ref.watch(marketAdminRepositoryProvider).badges(),
  retry: _noRetry,
);

final marketSettingsProvider = FutureProvider.autoDispose<MarketSettings>(
  (ref) => ref.watch(marketAdminRepositoryProvider).settings(),
  retry: _noRetry,
);

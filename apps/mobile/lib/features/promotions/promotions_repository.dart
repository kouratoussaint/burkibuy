import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/supabase/providers.dart';
import '../catalog/data/catalog_repository.dart';

/// Lot C3 : promotions groupées (prix promotionnel écrit sur les articles) et codes promo.
class Promotion {
  const Promotion({
    required this.id,
    required this.name,
    required this.kind,
    required this.value,
    required this.state,
    this.category,
    this.products = const [],
    this.startsAt,
    this.endsAt,
  });

  factory Promotion.fromJson(Map<String, dynamic> j) => Promotion(
    id: j['id'] as String,
    name: j['name'] as String,
    kind: j['kind'] as String,
    value: (j['value'] as num).toInt(),
    state: j['state'] as String,
    category: j['category'] as String?,
    products: [for (final p in (j['products'] as List? ?? const [])) p.toString()],
    startsAt: j['starts_at'] == null ? null : DateTime.parse(j['starts_at'] as String).toLocal(),
    endsAt: j['ends_at'] == null ? null : DateTime.parse(j['ends_at'] as String).toLocal(),
  );

  final String id;
  final String name;
  final String kind;
  final int value;

  /// active, scheduled, ended.
  final String state;
  final String? category;
  final List<String> products;
  final DateTime? startsAt;
  final DateTime? endsAt;
}

class PromoCode {
  const PromoCode({
    required this.id,
    required this.code,
    required this.kind,
    required this.value,
    this.minOrderFcfa = 0,
    this.maxUses,
    this.oncePerCustomer = true,
    this.startsAt,
    this.endsAt,
    this.active = true,
    this.uses = 0,
    this.discountTotalFcfa = 0,
  });

  factory PromoCode.fromJson(Map<String, dynamic> j) => PromoCode(
    id: j['id'] as String,
    code: j['code'] as String,
    kind: j['kind'] as String,
    value: (j['value'] as num).toInt(),
    minOrderFcfa: (j['min_order_fcfa'] as num?)?.toInt() ?? 0,
    maxUses: (j['max_uses'] as num?)?.toInt(),
    oncePerCustomer: j['once_per_customer'] as bool? ?? true,
    startsAt: j['starts_at'] == null ? null : DateTime.parse(j['starts_at'] as String).toLocal(),
    endsAt: j['ends_at'] == null ? null : DateTime.parse(j['ends_at'] as String).toLocal(),
    active: j['active'] as bool? ?? true,
    uses: (j['uses'] as num?)?.toInt() ?? 0,
    discountTotalFcfa: (j['discount_total_fcfa'] as num?)?.toInt() ?? 0,
  );

  final String? id;
  final String code;
  final String kind;
  final int value;
  final int minOrderFcfa;
  final int? maxUses;
  final bool oncePerCustomer;
  final DateTime? startsAt;
  final DateTime? endsAt;
  final bool active;
  final int uses;
  final int discountTotalFcfa;
}

/// « −20 % » ou « −1 000 F ».
String discountText(String kind, int value) {
  if (kind == 'percent') return '−$value %';
  final s = value.toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write('\u202F');
    b.write(s[i]);
  }
  return '−$b F';
}

class PromotionsRepository {
  PromotionsRepository(this._client);

  final SupabaseClient _client;

  Future<T> _guard<T>(Future<T> Function() op) async {
    try {
      return await op();
    } on PostgrestException catch (e) {
      if (const {'22023', 'P0002'}.contains(e.code)) throw CatalogFailure(e.message);
      throw mapCatalogError(e);
    }
  }

  Future<List<Promotion>> promotions() => _guard(() async {
    final r = await _client.rpc<List<dynamic>>('admin_list_promotions');
    return [for (final p in r.cast<Map<String, dynamic>>()) Promotion.fromJson(p)];
  });

  Future<({int products, int skipped})> createPromotion({
    required String name,
    required String kind,
    required int value,
    List<String>? productIds,
    String? categoryId,
    DateTime? startsAt,
    DateTime? endsAt,
    String? seasonId,
  }) => _guard(() async {
    final r = await _client.rpc<Map<String, dynamic>>(
      'admin_create_promotion',
      params: {
        'p_name': name.trim(),
        'p_kind': kind,
        'p_value': value,
        'p_product_ids': productIds,
        'p_category_id': categoryId,
        'p_starts_at': startsAt?.toUtc().toIso8601String(),
        'p_ends_at': endsAt?.toUtc().toIso8601String(),
      },
    );
    if (seasonId != null) {
      await _client.rpc<dynamic>('join_season', params: {'p_promotion': r['id'], 'p_season': seasonId});
    }
    return (products: (r['products'] as num).toInt(), skipped: (r['skipped'] as num).toInt());
  });

  Future<void> endPromotion(String id) =>
      _guard(() => _client.rpc<dynamic>('admin_end_promotion', params: {'p_id': id}));

  Future<List<PromoCode>> codes() => _guard(() async {
    final r = await _client.rpc<List<dynamic>>('admin_list_promo_codes');
    return [for (final c in r.cast<Map<String, dynamic>>()) PromoCode.fromJson(c)];
  });

  Future<void> saveCode(PromoCode c) => _guard(
    () => _client.rpc<dynamic>(
      'admin_save_promo_code',
      params: {
        'p_code': {
          'id': c.id,
          'code': c.code.trim().toUpperCase(),
          'kind': c.kind,
          'value': c.value,
          'min_order_fcfa': c.minOrderFcfa,
          'max_uses': c.maxUses,
          'once_per_customer': c.oncePerCustomer,
          'starts_at': c.startsAt?.toUtc().toIso8601String(),
          'ends_at': c.endsAt?.toUtc().toIso8601String(),
          'active': c.active,
        },
      },
    ),
  );
}

final promotionsRepositoryProvider = Provider<PromotionsRepository>(
  (ref) => PromotionsRepository(ref.watch(supabaseClientProvider)),
);
final promotionsProvider = FutureProvider.autoDispose<List<Promotion>>(
  (ref) => ref.watch(promotionsRepositoryProvider).promotions(),
);
final promoCodesProvider = FutureProvider.autoDispose<List<PromoCode>>(
  (ref) => ref.watch(promotionsRepositoryProvider).codes(),
);

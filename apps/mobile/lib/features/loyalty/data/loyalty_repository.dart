import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/supabase/providers.dart';
import '../../catalog/data/catalog_repository.dart';

/// Réglages de la fidélité (lot FI, D89/D90), tels qu'enregistrés dans « loyalty.config ».
class LoyaltyConfig {
  const LoyaltyConfig({
    this.enabled = true,
    this.amountOn = true,
    this.amountPoints = 1,
    this.amountPer = 1000,
    this.amountMin = 0,
    this.ordersOn = true,
    this.orderPoints = 5,
    this.bonusPoints = 0,
    this.bonusEvery = 5,
    this.mode = 'value',
    this.pointValue = 10,
    this.maxPct = 100,
    this.minPoints = 50,
    this.tiers = const [
      (points: 100, pct: 10, cap: null),
      (points: 250, pct: 25, cap: null),
      (points: 500, pct: 50, cap: null),
      (points: 1000, pct: 100, cap: null),
    ],
    this.expiryMonths = 12,
    this.noticeDays = 30,
    this.withPromo = false,
    this.reviewOn = true,
    this.reviewPoints = 2,
  });

  factory LoyaltyConfig.fromJson(Map<String, dynamic>? j) {
    const d = LoyaltyConfig();
    if (j == null) return d;
    int n(String k, int dv) => (j[k] as num?)?.toInt() ?? dv;
    bool b(String k, bool dv) => j[k] as bool? ?? dv;
    return LoyaltyConfig(
      enabled: b('enabled', d.enabled),
      amountOn: b('amount_on', d.amountOn),
      amountPoints: n('amount_points', d.amountPoints),
      amountPer: n('amount_per', d.amountPer),
      amountMin: n('amount_min', d.amountMin),
      ordersOn: b('orders_on', d.ordersOn),
      orderPoints: n('order_points', d.orderPoints),
      bonusPoints: n('bonus_points', d.bonusPoints),
      bonusEvery: n('bonus_every', d.bonusEvery),
      mode: j['mode'] == 'tiers' ? 'tiers' : 'value',
      pointValue: n('point_value', d.pointValue),
      maxPct: n('max_pct', d.maxPct),
      minPoints: n('min_points', d.minPoints),
      tiers: j['tiers'] is List
          ? [
              for (final t in (j['tiers'] as List).cast<Map<String, dynamic>>())
                (
                  points: (t['points'] as num?)?.toInt() ?? 0,
                  pct: (t['pct'] as num?)?.toInt() ?? 0,
                  cap: (t['cap'] as num?)?.toInt(),
                ),
            ]
          : d.tiers,
      expiryMonths: n('expiry_months', d.expiryMonths),
      noticeDays: n('notice_days', d.noticeDays),
      withPromo: b('with_promo', d.withPromo),
      reviewOn: b('review_on', d.reviewOn),
      reviewPoints: n('review_points', d.reviewPoints),
    );
  }

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'amount_on': amountOn,
    'amount_points': amountPoints,
    'amount_per': amountPer,
    'amount_min': amountMin,
    'orders_on': ordersOn,
    'order_points': orderPoints,
    'bonus_points': bonusPoints,
    'bonus_every': bonusEvery,
    'mode': mode,
    'point_value': pointValue,
    'max_pct': maxPct,
    'min_points': minPoints,
    'tiers': [
      for (final t in tiers) {'points': t.points, 'pct': t.pct, 'cap': t.cap},
    ],
    'expiry_months': expiryMonths,
    'notice_days': noticeDays,
    'with_promo': withPromo,
    'review_on': reviewOn,
    'review_points': reviewPoints,
  };

  final bool enabled;
  final bool amountOn;
  final int amountPoints;
  final int amountPer;
  final int amountMin;
  final bool ordersOn;
  final int orderPoints;
  final int bonusPoints;
  final int bonusEvery;
  final String mode;
  final int pointValue;
  final int maxPct;
  final int minPoints;
  final List<({int points, int pct, int? cap})> tiers;
  final int expiryMonths;
  final int noticeDays;
  final bool withPromo;

  /// Premier avis publié sur une commande (correction du 19/12/2026) : points une fois par commande.
  final bool reviewOn;
  final int reviewPoints;

  bool get valueMode => mode != 'tiers';

  /// Points d'une commande terminée (même calcul que le serveur, private.loyalty_points_for).
  ({int amount, int order, int bonus, int total}) pointsFor(int base, int nth) {
    final amount = amountOn && base >= amountMin ? (base ~/ (amountPer < 1 ? 1 : amountPer)) * amountPoints : 0;
    final order = ordersOn ? orderPoints : 0;
    final bonus = ordersOn && bonusPoints > 0 && nth > 0 && nth % (bonusEvery < 1 ? 1 : bonusEvery) == 0
        ? bonusPoints
        : 0;
    return (amount: amount, order: order, bonus: bonus, total: amount + order + bonus);
  }

  /// Valeur fixe : points utilisables au plus sur une unité à ce prix.
  int maxPointsFor(int unitFcfa) => (unitFcfa * maxPct / 100 / (pointValue < 1 ? 1 : pointValue)).floor();
}

typedef LoyaltyEntry = ({
  int id,
  String kind,
  int points,
  String label,
  String? orderNumber,
  DateTime createdAt,
  int balance,
});

/// Points d'un client (« Mes points » ou fiche client de la console).
class LoyaltySummary {
  const LoyaltySummary({
    required this.enabled,
    required this.config,
    required this.balance,
    required this.completedOrders,
    required this.canSpend,
    required this.pending,
    required this.history,
    this.nextExpiry,
    this.canAdjust = false,
  });

  factory LoyaltySummary.fromJson(Map<String, dynamic> j) {
    final next = j['next_expiry'] as Map<String, dynamic>?;
    return LoyaltySummary(
      enabled: j['enabled'] as bool? ?? false,
      config: LoyaltyConfig.fromJson((j['config'] as Map?)?.cast<String, dynamic>()),
      balance: (j['balance'] as num?)?.toInt() ?? 0,
      completedOrders: (j['completed_orders'] as num?)?.toInt() ?? 0,
      canSpend: j['can_spend'] as bool? ?? false,
      canAdjust: j['can_adjust'] as bool? ?? false,
      nextExpiry: next == null
          ? null
          : (date: DateTime.parse(next['date'] as String), points: (next['points'] as num).toInt()),
      pending: [
        for (final p in (j['pending'] as List? ?? const []).cast<Map<String, dynamic>>())
          (
            orderId: p['order_id'] as String,
            number: p['number'] as String,
            points: (p['points'] as num?)?.toInt() ?? 0,
          ),
      ],
      history: [
        for (final h in (j['history'] as List? ?? const []).cast<Map<String, dynamic>>())
          (
            id: (h['id'] as num).toInt(),
            kind: h['kind'] as String,
            points: (h['points'] as num).toInt(),
            label: h['label'] as String,
            orderNumber: h['order_number'] as String?,
            createdAt: DateTime.parse(h['created_at'] as String),
            balance: (h['balance'] as num).toInt(),
          ),
      ],
    );
  }

  final bool enabled;
  final LoyaltyConfig config;
  final int balance;
  final int completedOrders;
  final bool canSpend;
  final bool canAdjust;
  final ({DateTime date, int points})? nextExpiry;
  final List<({String orderId, String number, int points})> pending;
  final List<LoyaltyEntry> history;

  int get pendingPoints => pending.fold(0, (s, p) => s + p.points);
}

/// Récompense choisie à la validation : un article (couleur · taille) et des points, ou un palier.
typedef LoyaltyReward = ({String variantId, int points, int? tier, int discountFcfa});

class LoyaltyRepository {
  LoyaltyRepository(this._client);

  final SupabaseClient _client;

  Future<T> _guard<T>(Future<T> Function() op) async {
    try {
      return await op();
    } on PostgrestException catch (e) {
      if (const {'22023', 'P0002'}.contains(e.code)) throw CatalogFailure(e.message);
      throw mapCatalogError(e);
    }
  }

  Future<LoyaltySummary> mine() =>
      _guard(() async => LoyaltySummary.fromJson(await _client.rpc<Map<String, dynamic>>('my_loyalty')));

  Future<LoyaltySummary> customer(String userId) => _guard(
    () async => LoyaltySummary.fromJson(
      await _client.rpc<Map<String, dynamic>>('admin_loyalty_customer', params: {'p_user_id': userId}),
    ),
  );

  Future<int> adjust(String userId, int points, String reason) => _guard(() async {
    final r = await _client.rpc<Map<String, dynamic>>(
      'admin_loyalty_adjust',
      params: {'p_user_id': userId, 'p_points': points, 'p_reason': reason},
    );
    return (r['balance'] as num).toInt();
  });

  /// Réglages tels que les voit l'application (lecture publique) : bloc points de la commande saisie (FI-2).
  Future<LoyaltyConfig> publicConfig() => _guard(() async {
    final row = await _client.from('app_settings').select('value').eq('key', 'loyalty.config').maybeSingle();
    return LoyaltyConfig.fromJson((row?['value'] as Map?)?.cast<String, dynamic>() ?? const {'enabled': false});
  });

  /// Réglages (console, permission « Paramètres ») : lus et enregistrés avec les autres paramètres.
  Future<LoyaltyConfig> settings() => _guard(() async {
    final all = await _client.rpc<Map<String, dynamic>>('admin_get_settings');
    return LoyaltyConfig.fromJson((all['loyalty.config'] as Map?)?.cast<String, dynamic>());
  });

  Future<void> saveSettings(LoyaltyConfig c) => _guard(
    () => _client.rpc<dynamic>(
      'admin_update_settings',
      params: {
        'p_values': {'loyalty.config': c.toJson()},
      },
    ),
  );

  Future<Map<String, dynamic>> overview() =>
      _guard(() async => await _client.rpc<Map<String, dynamic>>('admin_loyalty_overview'));
}

final loyaltyRepositoryProvider = Provider<LoyaltyRepository>(
  (ref) => LoyaltyRepository(ref.watch(supabaseClientProvider)),
);
final myLoyaltyProvider = FutureProvider.autoDispose<LoyaltySummary>(
  (ref) => ref.watch(loyaltyRepositoryProvider).mine(),
);
final customerLoyaltyProvider = FutureProvider.autoDispose.family<LoyaltySummary, String>(
  (ref, id) => ref.watch(loyaltyRepositoryProvider).customer(id),
);
final loyaltySettingsProvider = FutureProvider.autoDispose<LoyaltyConfig>(
  (ref) => ref.watch(loyaltyRepositoryProvider).settings(),
);
final loyaltyOverviewProvider = FutureProvider.autoDispose<Map<String, dynamic>>(
  (ref) => ref.watch(loyaltyRepositoryProvider).overview(),
);
final loyaltyPublicConfigProvider = FutureProvider.autoDispose<LoyaltyConfig>(
  (ref) => ref.watch(loyaltyRepositoryProvider).publicConfig(),
);

import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../catalog/data/catalog_repository.dart';
import '../../exports/export_document.dart';
import 'stats.dart' show statsDate;

/// Chiffres d'une période (admin_loyalty_stats › current / previous).
class LoyaltyPeriod {
  const LoyaltyPeriod({
    this.earned = 0,
    this.used = 0,
    this.expired = 0,
    this.removed = 0,
    this.fromAmount = 0,
    this.fromOrders = 0,
    this.fromBonus = 0,
    this.fromAdjust = 0,
    this.fromReviews = 0,
    this.discountFcfa = 0,
    this.ordersWithPoints = 0,
    this.orders = 0,
  });

  factory LoyaltyPeriod.fromJson(Map<String, dynamic> j) {
    int n(String k) => (j[k] as num?)?.toInt() ?? 0;
    return LoyaltyPeriod(
      earned: n('earned'),
      used: n('used'),
      expired: n('expired'),
      removed: n('removed'),
      fromAmount: n('from_amount'),
      fromOrders: n('from_orders'),
      fromBonus: n('from_bonus'),
      fromAdjust: n('from_adjust'),
      fromReviews: n('from_reviews'),
      discountFcfa: n('discount_fcfa'),
      ordersWithPoints: n('orders_with_points'),
      orders: n('orders'),
    );
  }

  final int earned;
  final int used;
  final int expired;
  final int removed;
  final int fromAmount;
  final int fromOrders;
  final int fromBonus;
  final int fromAdjust;

  /// Points des premiers avis d'une commande (correction du 19/12/2026).
  final int fromReviews;
  final int discountFcfa;
  final int ordersWithPoints;
  final int orders;

  /// Part des commandes payées en partie avec des points (en %).
  int get sharePct => orders == 0 ? 0 : (ordersWithPoints * 100 / orders).round();
}

/// Statistiques › Fidélité (lot FI-2, maquette FI2-M-Stats).
class LoyaltyStats {
  const LoyaltyStats({
    required this.from,
    required this.to,
    required this.enabled,
    required this.pointValue,
    required this.current,
    required this.previous,
    required this.held,
    required this.customersWithPoints,
    required this.customersCanSpend,
    required this.expiringSoon,
    required this.noticeDays,
    required this.customers,
    this.basketWithPoints,
    this.basketWithoutPoints,
    this.earners = 0,
    this.returned = 0,
    this.daysBetweenOrders,
  });

  factory LoyaltyStats.fromJson(Map<String, dynamic> j) {
    int n(String k) => (j[k] as num?)?.toInt() ?? 0;
    final r = (j['returning'] as Map?) ?? const {};
    return LoyaltyStats(
      from: DateTime.parse(j['from'] as String),
      to: DateTime.parse(j['to'] as String),
      enabled: j['enabled'] as bool? ?? false,
      pointValue: n('point_value'),
      current: LoyaltyPeriod.fromJson((j['current'] as Map).cast<String, dynamic>()),
      previous: LoyaltyPeriod.fromJson((j['previous'] as Map).cast<String, dynamic>()),
      held: n('held'),
      customersWithPoints: n('customers_with_points'),
      customersCanSpend: n('customers_can_spend'),
      expiringSoon: n('expiring_soon'),
      noticeDays: n('notice_days'),
      customers: [
        for (final c in (j['customers'] as List? ?? const []).cast<Map<String, dynamic>>())
          (
            name: c['name'] is String && (c['name'] as String).trim().isNotEmpty
                ? c['name'] as String
                : 'Client sans nom',
            used: (c['used'] as num).toInt(),
            discountFcfa: (c['discount_fcfa'] as num).toInt(),
            balance: (c['balance'] as num).toInt(),
          ),
      ],
      basketWithPoints: (j['basket_with_points'] as num?)?.toInt(),
      basketWithoutPoints: (j['basket_without_points'] as num?)?.toInt(),
      earners: (r['earners'] as num?)?.toInt() ?? 0,
      returned: (r['returned'] as num?)?.toInt() ?? 0,
      daysBetweenOrders: (j['days_between_orders'] as num?)?.toDouble(),
    );
  }

  final DateTime from;
  final DateTime to;
  final bool enabled;
  final int pointValue;
  final LoyaltyPeriod current;
  final LoyaltyPeriod previous;
  final int held;
  final int customersWithPoints;
  final int customersCanSpend;
  final int expiringSoon;
  final int noticeDays;
  final List<({String name, int used, int discountFcfa, int balance})> customers;
  final int? basketWithPoints;
  final int? basketWithoutPoints;
  final int earners;
  final int returned;
  final double? daysBetweenOrders;
}

Future<LoyaltyStats> loadLoyaltyStats(SupabaseClient client, DateTime from, DateTime to) async {
  try {
    return LoyaltyStats.fromJson(
      await client.rpc<Map<String, dynamic>>(
        'admin_loyalty_stats',
        params: {'p_from': statsDate(from), 'p_to': statsDate(to)},
      ),
    );
  } on PostgrestException catch (e) {
    if (e.code == '22023') throw CatalogFailure(e.message);
    throw mapCatalogError(e);
  }
}

/// Classeur Excel : chiffres de la période et clients.
Uint8List buildLoyaltyWorkbook(LoyaltyStats s, String filename) {
  final c = s.current;
  final p = s.previous;
  final rows = <List<Object?>>[
    ['Points gagnés', c.earned, p.earned],
    ['Points utilisés', c.used, p.used],
    ['Réductions accordées (FCFA)', c.discountFcfa, p.discountFcfa],
    ['Commandes avec des points', c.ordersWithPoints, p.ordersWithPoints],
    ['Commandes', c.orders, p.orders],
    ['Points expirés', c.expired, p.expired],
    ['Points retirés (retours)', c.removed, p.removed],
    ['Solde en circulation', s.held, null],
    ['Clients avec des points', s.customersWithPoints, null],
    ['Points qui expirent sous ${s.noticeDays} jours', s.expiringSoon, null],
  ];
  return buildWorkbook([
    ExportSpec<List<Object?>>(
      title: 'Fidélité',
      filename: filename,
      columns: [
        ExportColumn('Indicateur', (r) => r[0], width: 34),
        ExportColumn('Période', (r) => r[1]),
        ExportColumn('Période précédente', (r) => r[2], width: 18),
      ],
      rows: rows,
    ),
    ExportSpec<({String name, int used, int discountFcfa, int balance})>(
      title: 'Clients',
      filename: filename,
      columns: [
        ExportColumn('Client', (r) => r.name, width: 28),
        ExportColumn('Points utilisés', (r) => r.used),
        ExportColumn('Réduction', (r) => r.discountFcfa, money: true),
        ExportColumn('Solde', (r) => r.balance),
      ],
      rows: s.customers,
    ),
  ]);
}

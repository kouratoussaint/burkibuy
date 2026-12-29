import 'package:supabase_flutter/supabase_flutter.dart';

import '../../catalog/data/catalog_repository.dart';
import 'stats.dart';

/// Statistiques › Place de marché (lot C4, maquette C4-A-PlaceDeMarche validée le 29/12/2026), mêmes règles que la
/// console Web : admin_marketplace_stats. Lecture avec « Tableaux de bord » ; argent, commission et montants du
/// classement avec « Statistiques financières ».
class MarketStats {
  const MarketStats({
    required this.canFinance,
    required this.sales,
    required this.orders,
    required this.sellerSales,
    required this.platformSales,
    required this.platformShare,
    required this.activeShops,
    required this.newShops,
    required this.suspendedShops,
    required this.top,
    required this.watch,
    required this.quality,
    required this.payFirst,
    required this.onDelivery,
    this.commission,
    this.ratePct,
    this.money,
  });

  factory MarketStats.fromJson(Map<String, dynamic> j) {
    int n(Map<String, dynamic> m, String k) => (m[k] as num? ?? 0).toInt();
    final s = j['sales'] as Map<String, dynamic>;
    final m = j['money'] as Map<String, dynamic>?;
    final sh = j['shops'] as Map<String, dynamic>;
    final q = j['quality'] as Map<String, dynamic>;
    final p = j['payment'] as Map<String, dynamic>;
    return MarketStats(
      canFinance: j['can_finance'] as bool? ?? false,
      sales: n(s, 'total_fcfa'),
      orders: n(s, 'orders'),
      sellerSales: n(s, 'seller_sales_fcfa'),
      platformSales: n(s, 'platform_sales_fcfa'),
      platformShare: (s['platform_share_pct'] as num?)?.toInt(),
      commission: (s['commission_fcfa'] as num?)?.toInt(),
      ratePct: (s['rate_pct'] as num?)?.toDouble(),
      money: m == null
          ? null
          : (
              cashedPlatform: n(m, 'cashed_platform_fcfa'),
              cashedSellers: n(m, 'cashed_sellers_fcfa'),
              forSellers: n(m, 'for_sellers_fcfa'),
              debt: n(m, 'debt_fcfa'),
              debtors: n(m, 'debtors'),
            ),
      activeShops: n(sh, 'active'),
      newShops: n(sh, 'new'),
      suspendedShops: n(sh, 'suspended'),
      top: [
        for (final x in (sh['top'] as List? ?? const []).cast<Map<String, dynamic>>())
          (
            id: x['id'] as String,
            name: x['name'] as String,
            city: x['city'] as String?,
            orders: n(x, 'orders'),
            sales: (x['sales_fcfa'] as num?)?.toInt(),
          ),
      ],
      watch: [
        for (final x in (sh['watch'] as List? ?? const []).cast<Map<String, dynamic>>())
          WatchShop(
            id: x['id'] as String,
            name: x['name'] as String,
            released: n(x, 'released'),
            cancelled: n(x, 'cancelled'),
            late: n(x, 'late'),
            reports: n(x, 'reports'),
          ),
      ],
      quality: (
        confirmMinutes: (q['confirm_minutes'] as num?)?.toInt(),
        confirmedOrders: n(q, 'confirmed_orders'),
        released: n(q, 'released'),
        cancelledBySellers: n(q, 'cancelled_by_sellers'),
        handed: n(q, 'handed'),
        receiptsConfirmed: n(q, 'receipts_confirmed'),
        proofs: n(q, 'proofs'),
        proofsWithinHour: n(q, 'proofs_within_hour'),
        payouts: n(q, 'payouts'),
        payoutsOnTime: n(q, 'payouts_on_time'),
        payoutHours: n(q, 'payout_hours'),
      ),
      payFirst: n(p, 'pay_first'),
      onDelivery: n(p, 'on_delivery'),
    );
  }

  final bool canFinance;
  final int sales;
  final int orders;
  final int sellerSales;
  final int platformSales;
  final int? platformShare;
  final int? commission;
  final double? ratePct;
  final ({int cashedPlatform, int cashedSellers, int forSellers, int debt, int debtors})? money;
  final int activeShops;
  final int newShops;
  final int suspendedShops;
  final List<({String id, String name, String? city, int orders, int? sales})> top;
  final List<WatchShop> watch;
  final ({
    int? confirmMinutes,
    int confirmedOrders,
    int released,
    int cancelledBySellers,
    int handed,
    int receiptsConfirmed,
    int proofs,
    int proofsWithinHour,
    int payouts,
    int payoutsOnTime,
    int payoutHours,
  })
  quality;
  final int payFirst;
  final int onDelivery;
}

enum WatchReason { cancelled, late, reports }

/// Boutique à surveiller : annulations par le vendeur (faute de réponse comprise), retards, signalements ouverts.
class WatchShop {
  const WatchShop({
    required this.id,
    required this.name,
    required this.released,
    required this.cancelled,
    required this.late,
    required this.reports,
  });

  final String id;
  final String name;
  final int released;
  final int cancelled;
  final int late;
  final int reports;

  /// Raison principale, les annulations d'abord.
  WatchReason get reason => cancelled > 0
      ? WatchReason.cancelled
      : late > 0
      ? WatchReason.late
      : WatchReason.reports;

  String get line => [
    if (cancelled > 0) '$cancelled annulée${cancelled > 1 ? 's' : ''} sur $released',
    if (late > 0) '$late retard${late > 1 ? 's' : ''}',
    if (reports > 0) '$reports signalement${reports > 1 ? 's' : ''} ouvert${reports > 1 ? 's' : ''}',
  ].join(' · ');
}

/// Part entière en %, null sans base.
int? sharePct(int part, int whole) => whole > 0 ? (part * 100 / whole).round() : null;

/// « 1 h 40 », « 25 min », « 2 j 3 h ».
String durationLabel(int minutes) {
  if (minutes < 60) return '$minutes min';
  final h = minutes ~/ 60;
  if (h >= 48) return '${h ~/ 24} j ${h % 24} h';
  final r = minutes % 60;
  return r == 0 ? '$h h' : '$h h ${r.toString().padLeft(2, '0')}';
}

/// « 5,0 % » : une décimale toujours écrite.
String rate1(double v) => '${v.toStringAsFixed(1).replaceAll('.', ',')} %';

Future<MarketStats> loadMarketStats(SupabaseClient client, DateTime from, DateTime to) async {
  try {
    return MarketStats.fromJson(
      await client.rpc<Map<String, dynamic>>(
        'admin_marketplace_stats',
        params: {'p_from': statsDate(from), 'p_to': statsDate(to)},
      ),
    );
  } on PostgrestException catch (e) {
    if (const {'22023', '42501'}.contains(e.code)) throw CatalogFailure(e.message);
    throw mapCatalogError(e);
  }
}

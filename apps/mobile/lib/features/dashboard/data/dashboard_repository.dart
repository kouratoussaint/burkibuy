import 'package:supabase_flutter/supabase_flutter.dart';

import '../../catalog/data/catalog_repository.dart';

int _int(Object? v) => (v as num? ?? 0).toInt();

typedef DashboardDay = ({DateTime day, int orders, int? orderedFcfa, int? cashedFcfa});
typedef TopProduct = ({String productId, String name, int quantity, int? amountFcfa});
typedef StockAlert = ({String productName, String sku, String? size, String? colorName, int available, int threshold});

/// Indicateurs du tableau de bord (lot 8.5). Les montants sont nuls sans stats.finance, le stock sans stock.read.
class Dashboard {
  const Dashboard({
    required this.from,
    required this.to,
    required this.canFinance,
    required this.canStock,
    required this.placed,
    required this.cancelled,
    required this.handedOver,
    required this.toHandle,
    required this.days,
    required this.topProducts,
    required this.newCustomers,
    required this.buyers,
    this.orderedFcfa,
    this.cashedFcfa,
    this.averageBasketFcfa,
    this.outstandingFcfa,
    this.handedOverUnpaidFcfa,
    this.stockAlertCount,
    this.stockAlerts = const [],
  });

  factory Dashboard.fromJson(Map<String, dynamic> j) {
    final o = j['orders'] as Map<String, dynamic>;
    final f = j['finance'] as Map<String, dynamic>?;
    final s = j['stock_alerts'] as Map<String, dynamic>?;
    final c = j['customers'] as Map<String, dynamic>;
    return Dashboard(
      from: DateTime.parse(j['from'] as String),
      to: DateTime.parse(j['to'] as String),
      canFinance: j['can_finance'] as bool? ?? false,
      canStock: j['can_stock'] as bool? ?? false,
      placed: _int(o['placed']),
      cancelled: _int(o['cancelled']),
      handedOver: _int(o['handed_over']),
      toHandle: {for (final e in (j['to_handle'] as Map).entries) e.key as String: _int(e.value)},
      orderedFcfa: f == null ? null : _int(f['ordered_fcfa']),
      cashedFcfa: f == null ? null : _int(f['cashed_fcfa']),
      averageBasketFcfa: f == null ? null : _int(f['average_basket_fcfa']),
      outstandingFcfa: f == null ? null : _int(f['outstanding_fcfa']),
      handedOverUnpaidFcfa: f == null ? null : _int(f['handed_over_unpaid_fcfa']),
      days: [
        for (final d in (j['days'] as List).cast<Map<String, dynamic>>())
          (
            day: DateTime.parse(d['day'] as String),
            orders: _int(d['orders']),
            orderedFcfa: d['ordered_fcfa'] == null ? null : _int(d['ordered_fcfa']),
            cashedFcfa: d['cashed_fcfa'] == null ? null : _int(d['cashed_fcfa']),
          ),
      ],
      topProducts: [
        for (final t in (j['top_products'] as List).cast<Map<String, dynamic>>())
          (
            productId: t['product_id'] as String,
            name: t['name'] as String,
            quantity: _int(t['quantity']),
            amountFcfa: t['amount_fcfa'] == null ? null : _int(t['amount_fcfa']),
          ),
      ],
      newCustomers: _int(c['new']),
      buyers: _int(c['buyers']),
      stockAlertCount: s == null ? null : _int(s['count']),
      stockAlerts: [
        for (final a in (s?['items'] as List? ?? const []).cast<Map<String, dynamic>>())
          (
            productName: a['product_name'] as String,
            sku: a['sku'] as String,
            size: a['size'] as String?,
            colorName: a['color_name'] as String?,
            available: _int(a['available']),
            threshold: _int(a['threshold']),
          ),
      ],
    );
  }

  final DateTime from;
  final DateTime to;
  final bool canFinance;
  final bool canStock;
  final int placed;
  final int cancelled;
  final int handedOver;
  final Map<String, int> toHandle;
  final int? orderedFcfa;
  final int? cashedFcfa;
  final int? averageBasketFcfa;
  final int? outstandingFcfa;
  final int? handedOverUnpaidFcfa;
  final List<DashboardDay> days;
  final List<TopProduct> topProducts;
  final int newCustomers;
  final int buyers;
  final int? stockAlertCount;
  final List<StockAlert> stockAlerts;
}

/// Tableau de bord (lot 8.5) : RPC admin_dashboard.
class DashboardRepository {
  DashboardRepository(this._client);

  final SupabaseClient _client;

  static String _date(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<Dashboard> load(DateTime from, DateTime to) async {
    try {
      return Dashboard.fromJson(
        await _client.rpc<Map<String, dynamic>>('admin_dashboard', params: {'p_from': _date(from), 'p_to': _date(to)}),
      );
    } on PostgrestException catch (e) {
      if (e.code == '22023') throw CatalogFailure(e.message);
      throw mapCatalogError(e);
    } catch (e) {
      if (e is CatalogFailure) rethrow;
      throw mapCatalogError(e);
    }
  }
}

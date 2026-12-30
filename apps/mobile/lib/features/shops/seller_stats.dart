import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/supabase/providers.dart';
import 'shops.dart';

/// Statistiques de ma boutique (B87) : articles seulement, sans la livraison. Tout est calculé par la base.

enum StatsPeriod {
  week('7 jours'),
  days30('30 jours'),
  month('Ce mois'),
  year('Cette année');

  const StatsPeriod(this.label);
  final String label;

  ({DateTime from, DateTime to}) range([DateTime? now]) {
    final n = now ?? DateTime.now().toUtc();
    final to = DateTime(n.year, n.month, n.day);
    return (
      from: switch (this) {
        week => DateTime(n.year, n.month, n.day - 6),
        days30 => DateTime(n.year, n.month, n.day - 29),
        month => DateTime(n.year, n.month),
        year => DateTime(n.year),
      },
      to: to,
    );
  }
}

int _int(Object? v) => (v as num?)?.toInt() ?? 0;

class SellerStats {
  const SellerStats({
    this.step = 'week',
    this.salesFcfa = 0,
    this.prevSalesFcfa = 0,
    this.earningsFcfa = 0,
    this.series = const [],
    this.orders = 0,
    this.done = 0,
    this.open = 0,
    this.cancelled = 0,
    this.cancelledByShop = 0,
    this.pieces = 0,
    this.basketFcfa = 0,
    this.customers = 0,
    this.returningCustomers = 0,
    this.top = const [],
    this.confirmMinutes,
    this.returns = 0,
    this.handed = 0,
    this.receipts = 0,
    this.cities = const [],
    this.rating,
    this.reviews = 0,
    this.outOfStock = 0,
    this.lowStock = 0,
    this.unsold = const [],
  });

  factory SellerStats.fromJson(Map<String, dynamic> j) => SellerStats(
    step: j['step'] as String? ?? 'week',
    salesFcfa: _int(j['sales_fcfa']),
    prevSalesFcfa: _int(j['prev_sales_fcfa']),
    earningsFcfa: _int(j['earnings_fcfa']),
    series: [
      for (final s in (j['series'] as List? ?? const []).cast<Map<String, dynamic>>())
        (
          from: DateTime.parse(s['from'] as String),
          to: DateTime.parse(s['to'] as String),
          salesFcfa: _int(s['sales_fcfa']),
        ),
    ],
    orders: _int(j['orders']),
    done: _int(j['done']),
    open: _int(j['open']),
    cancelled: _int(j['cancelled']),
    cancelledByShop: _int(j['cancelled_by_shop']),
    pieces: _int(j['pieces']),
    basketFcfa: _int(j['basket_fcfa']),
    customers: _int(j['customers']),
    returningCustomers: _int(j['returning_customers']),
    top: [
      for (final t in (j['top'] as List? ?? const []).cast<Map<String, dynamic>>())
        (
          id: t['id'] as String?,
          name: t['name'] as String? ?? 'Article',
          thumb: t['thumb'] as String?,
          pieces: _int(t['pieces']),
          salesFcfa: _int(t['sales_fcfa']),
        ),
    ],
    confirmMinutes: (j['confirm_minutes'] as num?)?.toInt(),
    returns: _int(j['returns']),
    handed: _int(j['handed']),
    receipts: _int(j['receipts']),
    cities: [
      for (final c in (j['cities'] as List? ?? const []).cast<Map<String, dynamic>>())
        (city: c['city'] as String, orders: _int(c['orders'])),
    ],
    rating: (j['rating'] as num?)?.toDouble(),
    reviews: _int(j['reviews']),
    outOfStock: _int(j['out_of_stock']),
    lowStock: _int(j['low_stock']),
    unsold: [for (final n in j['unsold'] as List? ?? const []) n as String],
  );

  /// day, week ou month : ce que montre chaque barre.
  final String step;
  final int salesFcfa;
  final int prevSalesFcfa;
  final int earningsFcfa;
  final List<({DateTime from, DateTime to, int salesFcfa})> series;

  /// Commandes de la période, hors annulées.
  final int orders;
  final int done;
  final int open;
  final int cancelled;
  final int cancelledByShop;
  final int pieces;
  final int basketFcfa;
  final int customers;
  final int returningCustomers;
  final List<({String? id, String name, String? thumb, int pieces, int salesFcfa})> top;
  final int? confirmMinutes;
  final int returns;
  final int handed;
  final int receipts;
  final List<({String city, int orders})> cities;
  final double? rating;
  final int reviews;
  final int outOfStock;
  final int lowStock;
  final List<String> unsold;

  /// Évolution par rapport à la période d'avant ; vide s'il n'y avait aucune vente.
  int? get trend => prevSalesFcfa == 0 ? null : ((salesFcfa - prevSalesFcfa) * 100 / prevSalesFcfa).round();

  static int share(int n, int of) => of == 0 ? 0 : (n * 100 / of).round();
}

const _months = [
  'janv.', 'févr.', 'mars', 'avr.', 'mai', 'juin', 'juil.', 'août', 'sept.', 'oct.', 'nov.', 'déc.', //
];

String statsBarLabel(String step, DateTime from, DateTime to) => switch (step) {
  'month' => _months[from.month - 1],
  'day' => '${from.day}/${from.month}',
  _ => from == to ? '${from.day}' : '${from.day}–${to.day}',
};

/// « 41,5k », « 1,2M » : montant court au-dessus d'une barre.
String shortAmount(int v) {
  String cut(double x) => x.toStringAsFixed(1).replaceAll('.', ',').replaceAll(',0', '');
  return v >= 1000000
      ? '${cut(v / 1000000)}M'
      : v >= 1000
      ? '${cut(v / 1000)}k'
      : '$v';
}

String statsDuration(int minutes) => minutes < 60
    ? '$minutes min'
    : minutes < 2880
    ? '${minutes ~/ 60} h${minutes % 60 == 0 ? '' : ' ${'${minutes % 60}'.padLeft(2, '0')}'}'
    : '${(minutes / 1440).round()} jours';

/// Période choisie, gardée entre « Ma boutique » et « Mes statistiques ».
class SellerStatsPeriod extends Notifier<StatsPeriod> {
  @override
  StatsPeriod build() => StatsPeriod.days30;

  void set(StatsPeriod p) => state = p;
}

final sellerStatsPeriodProvider = NotifierProvider.autoDispose<SellerStatsPeriod, StatsPeriod>(SellerStatsPeriod.new);

typedef SellerStatsLoader = Future<SellerStats> Function(DateTime from, DateTime to);

final sellerStatsLoaderProvider = Provider<SellerStatsLoader>((ref) {
  String day(DateTime d) => '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';
  final client = ref.watch(supabaseClientProvider);
  return (from, to) => shopGuard(
    () async => SellerStats.fromJson(
      await client.rpc<Map<String, dynamic>>('my_shop_stats', params: {'p_from': day(from), 'p_to': day(to)}),
    ),
  );
});

final sellerStatsProvider = FutureProvider.autoDispose.family<SellerStats, StatsPeriod>((ref, p) {
  final r = p.range();
  return ref.watch(sellerStatsLoaderProvider)(r.from, r.to);
}, retry: (_, _) => null);

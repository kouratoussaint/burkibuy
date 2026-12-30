import 'package:supabase_flutter/supabase_flutter.dart';

import '../../catalog/data/catalog_repository.dart';
import 'profit.dart';

/// Statistiques v6 (maquettes ST-M validées le 16/12/2026, D71) : RPC admin_stats, mêmes calculs et mêmes règles de
/// rapport que la console Web (apps/admin_web/src/features/stats/statsApi.ts). Montants nuls sans stats.finance,
/// noms des clients nuls sans customers.read, alertes de stock nulles sans stock.read.

int _int(Object? v) => (v as num? ?? 0).toInt();
int? _intN(Object? v) => v == null ? null : (v as num).toInt();
double? _dblN(Object? v) => v == null ? null : (v as num).toDouble();
List<Map<String, dynamic>> _list(Object? v) => (v as List? ?? const []).cast<Map<String, dynamic>>();

enum StatsGroup {
  day('Jour', 'par jour'),
  week('Semaine', 'par semaine'),
  month('Mois', 'par mois');

  const StatsGroup(this.label, this.title);
  final String label;
  final String title;
}

class StatsSummary {
  const StatsSummary({
    required this.orders,
    required this.cancelled,
    required this.orderedFcfa,
    required this.cashedFcfa,
    required this.itemsSold,
    required this.activeCustomers,
    required this.newCustomers,
    required this.returningCustomers,
    required this.guestCustomers,
    required this.proofsReviewed,
    required this.proofsFast,
    required this.returns,
    required this.reviews,
    required this.reviewers,
    this.confirmMinutes,
    this.handoverDays,
    this.rating,
  });

  factory StatsSummary.fromJson(Map<String, dynamic> j) => StatsSummary(
    orders: _int(j['orders']),
    cancelled: _int(j['cancelled']),
    orderedFcfa: _int(j['ordered_fcfa']),
    cashedFcfa: _int(j['cashed_fcfa']),
    itemsSold: _int(j['items_sold']),
    activeCustomers: _int(j['active_customers']),
    newCustomers: _int(j['new_customers']),
    returningCustomers: _int(j['returning_customers']),
    guestCustomers: _int(j['guest_customers']),
    confirmMinutes: _intN(j['confirm_minutes']),
    handoverDays: _dblN(j['handover_days']),
    proofsReviewed: _int(j['proofs_reviewed']),
    proofsFast: _int(j['proofs_fast']),
    returns: _int(j['returns']),
    reviews: _int(j['reviews']),
    reviewers: _int(j['reviewers']),
    rating: _dblN(j['rating']),
  );

  final int orders;
  final int cancelled;
  final int orderedFcfa;
  final int cashedFcfa;
  final int itemsSold;
  final int activeCustomers;
  final int newCustomers;
  final int returningCustomers;
  final int guestCustomers;
  final int? confirmMinutes;
  final double? handoverDays;
  final int proofsReviewed;
  final int proofsFast;
  final int returns;
  final int reviews;
  final int reviewers;
  final double? rating;

  int get basket => orders - cancelled > 0 ? (orderedFcfa / (orders - cancelled)).round() : 0;
  int get cancelRate => pct(cancelled, orders);
  int get returningRate => pct(returningCustomers, activeCustomers);
  int get valuePerCustomer => activeCustomers > 0 ? (orderedFcfa / activeCustomers).round() : 0;
}

typedef StatsPoint = ({DateTime at, int orders, int? orderedFcfa, int? cashedFcfa});
typedef StatsProduct = ({String? id, String name, int quantity, int? amountFcfa, int previousQuantity});
typedef StatsCategory = ({String name, int quantity, int? amountFcfa});
typedef StatsCustomer = ({String id, String name, int orders, int? amountFcfa});
typedef StatsRelaunch = ({String id, String name, int orders, int days, String? whatsapp});
typedef StatsDue = ({String orderId, String number, String name, String status, int balanceFcfa});

class Stats {
  const Stats({
    required this.from,
    required this.to,
    required this.prevFrom,
    required this.prevTo,
    required this.group,
    required this.canFinance,
    required this.canPeople,
    required this.current,
    required this.previous,
    required this.series,
    required this.byCategory,
    required this.topProducts,
    required this.delivery,
    required this.pickup,
    required this.districts,
    required this.heatmap,
    required this.newByWeek,
    this.stockAlerts,
    this.stockOut,
    this.byMethod,
    this.outstandingFcfa,
    this.handedOverUnpaidFcfa,
    this.cancelReason,
    this.daysBetweenOrders,
    this.ordersPerCustomer,
    this.basketNewFcfa,
    this.basketReturningFcfa,
    this.topCustomers,
    this.toRelaunch,
    this.dues,
    this.genders,
  });

  factory Stats.fromJson(Map<String, dynamic> j) {
    final h = j['habits'] as Map<String, dynamic>? ?? const {};
    final st = j['stock_alerts'] as Map<String, dynamic>?;
    final f = j['fulfillment'] as Map<String, dynamic>;
    return Stats(
      from: DateTime.parse(j['from'] as String),
      to: DateTime.parse(j['to'] as String),
      prevFrom: DateTime.parse(j['prev_from'] as String),
      prevTo: DateTime.parse(j['prev_to'] as String),
      group: StatsGroup.values.byName(j['group'] as String),
      canFinance: j['can_finance'] as bool? ?? false,
      canPeople: j['can_people'] as bool? ?? false,
      stockAlerts: st == null ? null : _int(st['count']),
      stockOut: st == null ? null : _int(st['out']),
      current: StatsSummary.fromJson(j['current'] as Map<String, dynamic>),
      previous: StatsSummary.fromJson(j['previous'] as Map<String, dynamic>),
      series: [
        for (final p in _list(j['series']))
          (
            at: DateTime.parse(p['at'] as String),
            orders: _int(p['orders']),
            orderedFcfa: _intN(p['ordered_fcfa']),
            cashedFcfa: _intN(p['cashed_fcfa']),
          ),
      ],
      byMethod: (j['by_method'] as Map?)?.map((k, v) => MapEntry(k as String, _int(v))),
      outstandingFcfa: _intN(j['outstanding_fcfa']),
      handedOverUnpaidFcfa: _intN(j['handed_over_unpaid_fcfa']),
      byCategory: [
        for (final c in _list(j['by_category']))
          (name: c['name'] as String, quantity: _int(c['quantity']), amountFcfa: _intN(c['amount_fcfa'])),
      ],
      topProducts: [
        for (final t in _list(j['top_products']))
          (
            id: t['product_id'] as String?,
            name: t['name'] as String,
            quantity: _int(t['quantity']),
            amountFcfa: _intN(t['amount_fcfa']),
            previousQuantity: _int(t['previous_quantity']),
          ),
      ],
      genders: j['genders'] == null ? null : GenderStats.fromJson(j['genders'] as Map<String, dynamic>),
      delivery: _int(f['delivery']),
      pickup: _int(f['pickup']),
      districts: [for (final d in _list(j['districts'])) (name: d['name'] as String, orders: _int(d['orders']))],
      heatmap: [
        for (final c in _list(j['heatmap'])) (dow: _int(c['dow']), slot: _int(c['slot']), orders: _int(c['orders'])),
      ],
      cancelReason: j['cancel_reason'] as String?,
      newByWeek: [
        for (final w in _list(j['new_by_week']))
          (week: DateTime.parse(w['week'] as String), customers: _int(w['customers'])),
      ],
      daysBetweenOrders: _dblN(h['days_between_orders']),
      ordersPerCustomer: _dblN(h['orders_per_customer']),
      basketNewFcfa: _intN(h['basket_new_fcfa']),
      basketReturningFcfa: _intN(h['basket_returning_fcfa']),
      topCustomers: j['top_customers'] == null
          ? null
          : [
              for (final c in _list(j['top_customers']))
                (
                  id: c['id'] as String,
                  name: _person(c['name']),
                  orders: _int(c['orders']),
                  amountFcfa: _intN(c['amount_fcfa']),
                ),
            ],
      toRelaunch: j['to_relaunch'] == null
          ? null
          : [
              for (final c in _list(j['to_relaunch']))
                (
                  id: c['id'] as String,
                  name: _person(c['name']),
                  orders: _int(c['orders']),
                  days: _int(c['days']),
                  whatsapp: c['whatsapp'] as String?,
                ),
            ],
      dues: j['dues'] == null
          ? null
          : [
              for (final d in _list(j['dues']))
                (
                  orderId: d['order_id'] as String,
                  number: d['number'] as String,
                  name: _person(d['name']),
                  status: d['status'] as String,
                  balanceFcfa: _int(d['balance_fcfa']),
                ),
            ],
    );
  }

  /// Sexe des acheteurs (lot 5).
  final GenderStats? genders;
  final DateTime from;
  final DateTime to;
  final DateTime prevFrom;
  final DateTime prevTo;
  final StatsGroup group;
  final bool canFinance;
  final bool canPeople;
  final int? stockAlerts;
  final int? stockOut;
  final StatsSummary current;
  final StatsSummary previous;
  final List<StatsPoint> series;
  final Map<String, int>? byMethod;
  final int? outstandingFcfa;
  final int? handedOverUnpaidFcfa;
  final List<StatsCategory> byCategory;
  final List<StatsProduct> topProducts;
  final int delivery;
  final int pickup;
  final List<({String name, int orders})> districts;
  final List<({int dow, int slot, int orders})> heatmap;
  final String? cancelReason;
  final List<({DateTime week, int customers})> newByWeek;
  final double? daysBetweenOrders;
  final double? ordersPerCustomer;
  final int? basketNewFcfa;
  final int? basketReturningFcfa;
  final List<StatsCustomer>? topCustomers;
  final List<StatsRelaunch>? toRelaunch;
  final List<StatsDue>? dues;
}

String statsDate(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

class StatsRepository {
  StatsRepository(this._client);

  final SupabaseClient _client;

  Future<Stats> load(DateTime from, DateTime to, StatsGroup group) async {
    try {
      return Stats.fromJson(
        await _client.rpc<Map<String, dynamic>>(
          'admin_stats',
          params: {'p_from': statsDate(from), 'p_to': statsDate(to), 'p_group': group.name},
        ),
      );
    } on PostgrestException catch (e) {
      if (e.code == '22023') throw CatalogFailure(e.message);
      throw mapCatalogError(e);
    } catch (e) {
      if (e is CatalogFailure) rethrow;
      throw mapCatalogError(e);
    }
  }

  /// Détail des commandes de la période (lot 8.6, stats.finance) : une ligne par commande.
  Future<List<Map<String, dynamic>>> ordersReport(DateTime from, DateTime to) async {
    try {
      final rows = await _client.rpc<List<dynamic>>(
        'admin_orders_report',
        params: {'p_from': statsDate(from), 'p_to': statsDate(to)},
      );
      return rows.cast<Map<String, dynamic>>();
    } catch (e) {
      throw mapCatalogError(e);
    }
  }
}

// ------------------------------------------------------------------------------------------------ Périodes
enum StatsPeriod {
  today('Aujourd’hui'),
  week('7 jours'),
  month('30 jours'),
  calendar('Ce mois'),
  year('Cette année'),
  thisWeek('Cette semaine'),
  lastMonth('Mois dernier');

  const StatsPeriod(this.label);
  final String label;

  static const sales = [today, week, month, calendar, year];
  static const clients = [week, month, calendar, year];
  static const report = [thisWeek, calendar, lastMonth, year];
  static const profit = [week, calendar, lastMonth, year];
  static const market = [week, month, calendar, lastMonth, year];

  (DateTime, DateTime) range(DateTime now) {
    final t = DateTime(now.year, now.month, now.day);
    DateTime back(int n) => DateTime(t.year, t.month, t.day - n);
    return switch (this) {
      today => (t, t),
      week => (back(6), t),
      month => (back(29), t),
      calendar => (DateTime(t.year, t.month), t),
      year => (DateTime(t.year), t),
      thisWeek => (back(t.weekday - 1), t),
      lastMonth => (DateTime(t.year, t.month - 1), DateTime(t.year, t.month, 0)),
    };
  }
}

/// Regroupement par défaut : jour jusqu'à 31 jours, semaine jusqu'à 120, mois au-delà.
StatsGroup defaultGroup(DateTime from, DateTime to) {
  final days = to.difference(from).inDays + 1;
  return days <= 31 ? StatsGroup.day : (days <= 120 ? StatsGroup.week : StatsGroup.month);
}

// ------------------------------------------------------------------------------------------------ Calculs
int pct(num part, num total) => total > 0 ? (part / total * 100).round() : 0;

/// « 9 000 » (espaces simples) ; `digits` décimales au plus, virgule française.
String fmt(num n, [int digits = 0]) {
  final neg = n < 0;
  final abs = n.abs();
  var s = digits == 0 ? abs.round().toString() : abs.toStringAsFixed(digits);
  var dec = '';
  if (s.contains('.')) {
    final parts = s.split('.');
    s = parts[0];
    final d = parts[1].replaceAll(RegExp(r'0+$'), '');
    if (d.isNotEmpty) dec = ',$d';
  }
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(' ');
    b.write(s[i]);
  }
  return '${neg ? '−' : ''}$b$dec';
}

String fcfaOr(int? n) => n == null ? '—' : '${fmt(n)} F';

enum TrendKind { pct, diff, pts, days, rating }

typedef Trend = ({String text, int dir, bool good});

/// Évolution face à la période précédente (`dir` : 1 hausse, -1 baisse, 0 stable).
Trend? trend(num? cur, num? prev, [TrendKind kind = TrendKind.pct, bool lowerIsBetter = false]) {
  if (cur == null || prev == null) return null;
  num value;
  if (kind == TrendKind.pct) {
    if (prev == 0) return null;
    value = ((cur - prev) / prev * 100).round();
  } else if (kind == TrendKind.days || kind == TrendKind.rating) {
    value = ((cur - prev) * 10).round() / 10;
  } else {
    value = (cur - prev).round();
  }
  final dir = value > 0 ? 1 : (value < 0 ? -1 : 0);
  final unit = switch (kind) {
    TrendKind.pct => ' %',
    TrendKind.pts => ' pts',
    TrendKind.days => ' j',
    _ => '',
  };
  final sign = dir > 0 ? '+' : (dir < 0 ? '−' : '±');
  return (text: '$sign${fmt(value.abs(), 1)}$unit', dir: dir, good: dir == 0 || (dir > 0) != lowerIsBetter);
}

int? growth(int q, int prev) => prev > 0 ? ((q - prev) / prev * 100).round() : null;

const methodLabels = {
  'cash': 'Espèces',
  'orange_money': 'Orange Money',
  'moov_money': 'Moov Money',
  'mobile_money': 'Mobile money',
  'other': 'Autre',
};

typedef MethodShare = ({String method, String label, int amount, int share});

List<MethodShare> methods(Stats s) {
  final m = s.byMethod;
  if (m == null) return const [];
  final total = m.values.fold<int>(0, (a, b) => a + b);
  return [
    for (final e in m.entries)
      (method: e.key, label: methodLabels[e.key] ?? e.key, amount: e.value, share: pct(e.value, total)),
  ]..sort((a, b) => b.amount.compareTo(a.amount));
}

const statsDays = ['Lundi', 'Mardi', 'Mercredi', 'Jeudi', 'Vendredi', 'Samedi', 'Dimanche'];

/// Lignes de « Jours et heures forts » : 9 h (jusqu'à 12 h, nuit comprise), 12 h, 15 h, 18 h, 21 h.
const statsSlots = <({String label, String title, List<int> slots})>[
  (label: '9 h', title: 'avant 12 h', slots: [0, 1, 2, 3]),
  (label: '12 h', title: '12 h – 15 h', slots: [4]),
  (label: '15 h', title: '15 h – 18 h', slots: [5]),
  (label: '18 h', title: '18 h – 21 h', slots: [6]),
  (label: '21 h', title: 'après 21 h', slots: [7]),
];

List<List<int>> heatGrid(Stats s) => [
  for (final row in statsSlots)
    [
      for (var d = 1; d <= 7; d++)
        s.heatmap.where((h) => h.dow == d && row.slots.contains(h.slot)).fold<int>(0, (a, h) => a + h.orders),
    ],
];

({String day, String slot, int orders})? peak(Stats s) {
  final g = heatGrid(s);
  ({int r, int d, int n})? best;
  for (var r = 0; r < g.length; r++) {
    for (var d = 0; d < 7; d++) {
      final n = g[r][d];
      if (n > 0 && (best == null || n > best.n)) best = (r: r, d: d, n: n);
    }
  }
  if (best == null) return null;
  return (day: statsDays[best.d], slot: statsSlots[best.r].label, orders: best.n);
}

String? bestDay(Stats s) {
  if (s.group != StatsGroup.day) return null;
  int pick(StatsPoint x) => s.canFinance ? (x.orderedFcfa ?? 0) : x.orders;
  StatsPoint? best;
  for (final x in s.series) {
    if (pick(x) > (best == null ? 0 : pick(best))) best = x;
  }
  if (best == null) return null;
  return '${statsDays[best.at.weekday - 1]} ${best.at.day}';
}

const _months = [
  'janvier',
  'février',
  'mars',
  'avril',
  'mai',
  'juin',
  'juillet',
  'août',
  'septembre',
  'octobre',
  'novembre',
  'décembre',
];

String longDate(DateTime d, {bool year = true}) => '${d.day} ${_months[d.month - 1]}${year ? ' ${d.year}' : ''}';

String rangeLabel(DateTime from, DateTime to) {
  if (from == to) return longDate(from);
  return '${longDate(from, year: from.year != to.year)} au ${longDate(to)}';
}

// ------------------------------------------------------------------------------------------------ Rapport
typedef StatsReport = ({
  String headline,
  String summary,
  List<String> strengths,
  List<String> watch,
  List<(String, String)> brief,
});

String _s(int n, [String plural = 's']) => n > 1 ? plural : '';

/// Seuils des règles du rapport (Paramètres › Catalogue et clients, lot F2), identiques à la console Web.
typedef ReportRules = ({int growth, int cancel, int relaunchDays});
const defaultReportRules = (growth: 10, cancel: 10, relaunchDays: 60);

/// Rapport de la boutique : phrases construites par des règles fixes sur les chiffres, identiques à la console Web.
StatsReport buildReport(Stats s, String periodName, [ReportRules rules = defaultReportRules, Profit? profit]) {
  final pl = profitReportLines(profit);
  final c = s.current;
  final p = s.previous;
  final strengths = <String>[];
  final watch = <String>[];
  final cashT = s.canFinance && p.cashedFcfa > 0 ? ((c.cashedFcfa - p.cashedFcfa) / p.cashedFcfa * 100).round() : null;

  String headline;
  if (s.canFinance) {
    if (cashT == null) {
      headline = c.cashedFcfa > 0
          ? '$periodName : ${fcfaOr(c.cashedFcfa)} encaissés.'
          : '$periodName : aucun encaissement pour l’instant.';
    } else if (cashT >= 5) {
      headline = '$periodName : l’encaissé progresse de $cashT %.';
    } else if (cashT <= -5) {
      headline = '$periodName : l’encaissé recule de ${cashT.abs()} %.';
    } else {
      headline = '$periodName : l’encaissé est stable.';
    }
  } else {
    final d = c.orders - p.orders;
    headline = d > 0
        ? '$periodName : $d commande${_s(d)} de plus que la période précédente.'
        : d < 0
        ? '$periodName : ${-d} commande${_s(-d)} de moins que la période précédente.'
        : '$periodName : autant de commandes que la période précédente.';
  }
  final summary =
      '${c.orders} commande${_s(c.orders)} passée${_s(c.orders)} par ${c.activeCustomers} client${_s(c.activeCustomers)}'
      '${s.canFinance ? ', ${fcfaOr(c.cashedFcfa)} encaissés' : ''}. Comparaison : ${rangeLabel(s.prevFrom, s.prevTo)}.';

  if (cashT != null && cashT > 0) {
    strengths.add(
      'Encaissé en hausse de $cashT % : ${fcfaOr(c.cashedFcfa)}, soit ${pct(c.cashedFcfa, c.orderedFcfa)} % du commandé.',
    );
  } else if (c.orders > p.orders && p.orders > 0) {
    strengths.add('Commandes en hausse : ${c.orders} contre ${p.orders}.');
  }
  strengths.addAll(pl.strengths);
  final pk = peak(s);
  if (pk != null && pk.orders >= 2) {
    strengths.add('Le ${pk.day.toLowerCase()} vers ${pk.slot} concentre le plus de commandes.');
  }
  final rising = [
    for (final t in s.topProducts)
      if ((growth(t.quantity, t.previousQuantity) ?? -1) >= rules.growth)
        (t: t, g: growth(t.quantity, t.previousQuantity)!),
  ]..sort((a, b) => b.g.compareTo(a.g));
  if (rising.isNotEmpty) {
    strengths.add('${rising.first.t.name} progresse de ${rising.first.g} %.');
  } else if (s.topProducts.isNotEmpty) {
    strengths.add('${s.topProducts.first.name} est la meilleure vente (${s.topProducts.first.quantity} pièces).');
  }
  if (c.newCustomers > 0) {
    strengths.add('${c.newCustomers} nouveau${_s(c.newCustomers, 'x')} client${_s(c.newCustomers)}.');
  }
  if (c.rating != null && c.rating! >= 4) strengths.add('Note moyenne des avis : ${fmt(c.rating!, 1)} / 5.');

  if (s.canFinance && (s.outstandingFcfa ?? 0) > 0) {
    watch.add(
      '${fcfaOr(s.outstandingFcfa)} restent à encaisser'
      '${(s.handedOverUnpaidFcfa ?? 0) > 0 ? ', dont ${fcfaOr(s.handedOverUnpaidFcfa)} de commandes déjà remises.' : '.'}',
    );
  }
  watch.addAll(pl.watch);
  if ((s.stockAlerts ?? 0) > 0) {
    final n = s.stockAlerts!;
    final out = s.stockOut ?? 0;
    watch.add('$n article${_s(n)} sous leur seuil${out > 0 ? ', dont $out épuisé${_s(out)}.' : '.'}');
  }
  if (s.toRelaunch != null && s.toRelaunch!.isNotEmpty) {
    final n = s.toRelaunch!.length;
    watch.add('$n client${_s(n)} sans commande depuis plus de ${rules.relaunchDays} jours.');
  }
  if (cashT != null && cashT <= -5) watch.add('Encaissé en baisse de ${cashT.abs()} % (${fcfaOr(c.cashedFcfa)}).');
  final bT = s.canFinance && p.basket > 0 ? ((c.basket - p.basket) / p.basket * 100).round() : null;
  if (bT != null && bT <= -3) watch.add('Panier moyen en baisse de ${bT.abs()} % (${fcfaOr(c.basket)}).');
  if (c.cancelRate >= rules.cancel) watch.add('Taux d’annulation de ${c.cancelRate} %.');
  if (c.returns > 0) watch.add('${c.returns} demande${_s(c.returns)} de retour.');

  final brief = <(String, String)>[];
  if (s.topProducts.isNotEmpty) brief.add(('Meilleure vente', s.topProducts.first.name));
  if (s.byCategory.isNotEmpty) {
    final cat = [...s.byCategory]..sort((a, b) => b.quantity.compareTo(a.quantity));
    final total = s.byCategory.fold<int>(0, (a, x) => a + x.quantity);
    brief.add(('Meilleure catégorie', '${cat.first.name} · ${pct(cat.first.quantity, total)} %'));
  }
  final bd = bestDay(s);
  if (bd != null) brief.add(('Meilleur jour', bd));
  if (s.districts.isNotEmpty) brief.add(('Quartier', s.districts.first.name));
  final m = methods(s);
  if (m.isNotEmpty) brief.add(('Moyen', '${m.first.label} · ${m.first.share} %'));
  return (
    headline: headline,
    summary: summary,
    strengths: strengths.take(4).toList(),
    watch: watch.take(4).toList(),
    brief: brief,
  );
}

/// Client sans nom (fiche créée par la boutique, invité) : jamais de page refusée pour autant.
String _person(Object? v) => v is String && v.trim().isNotEmpty ? v : 'Client sans nom';

typedef GenderGroup = ({int? buyers, bool hidden, int? orders, int? cashedFcfa, int? basketFcfa, int? backPercent});

/// Acheteurs par sexe : facultatif ; un groupe de moins de [minGroup] personnes n'est pas détaillé.
class GenderStats {
  const GenderStats({required this.buyers, required this.groups, required this.categories, this.minGroup = 5});

  factory GenderStats.fromJson(Map<String, dynamic> j) => GenderStats(
    buyers: _int(j['buyers']),
    minGroup: _intN(j['min_group']) ?? 5,
    groups: {
      for (final MapEntry(:key, :value) in (j['groups'] as Map? ?? const {}).cast<String, dynamic>().entries)
        key: (
          buyers: _intN((value as Map)['buyers']),
          hidden: value['hidden'] == true,
          orders: _intN(value['orders']),
          cashedFcfa: _intN(value['cashed_fcfa']),
          basketFcfa: _intN(value['basket_fcfa']),
          backPercent: _intN(value['back_percent']),
        ),
    },
    categories: [
      for (final c in _list(j['categories']))
        (name: c['name'] as String, female: _int(c['female']), male: _int(c['male'])),
    ],
  );

  final int buyers;
  final int minGroup;

  /// Clés : female, male, unknown.
  final Map<String, GenderGroup> groups;
  final List<({String name, int female, int male})> categories;

  int of(String key) => groups[key]?.buyers ?? 0;
  bool get anyHidden => groups.values.any((g) => g.hidden);
}

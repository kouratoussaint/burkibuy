import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../catalog/data/catalog_repository.dart';
import '../../exports/export_document.dart';
import 'stats.dart';

/// Statistiques › Gain de BurkiBuy (P2-B D101, lot C4) : admin_profit (stats.finance), mêmes règles que la console
/// Web. Ventes terminées = parties de la boutique BurkiBuy livrées ou retirées et payées ; marge brute = ses ventes
/// d'articles à coût connu − coût gardé à la vente ; gain = commission sur les ventes des vendeurs + marge brute −
/// dépenses (frais de livraison non comptés).
class ProfitPeriod {
  const ProfitPeriod({
    required this.sales,
    required this.orders,
    required this.deliveryFees,
    required this.knownSales,
    required this.unknownSales,
    required this.unknownPieces,
    required this.pieces,
    required this.cost,
    required this.grossMargin,
    required this.expenses,
    required this.expensesCount,
    required this.profit,
    required this.byCategory,
    required this.products,
    required this.expensesByCategory,
    this.marginPct,
    this.commission = 0,
    this.sellerSales = 0,
  });

  factory ProfitPeriod.fromJson(Map<String, dynamic> j) {
    int n(String k) => (j[k] as num? ?? 0).toInt();
    return ProfitPeriod(
      sales: n('sales_fcfa'),
      orders: n('orders'),
      deliveryFees: n('delivery_fees_fcfa'),
      knownSales: n('known_sales_fcfa'),
      unknownSales: n('unknown_sales_fcfa'),
      unknownPieces: n('unknown_pieces'),
      pieces: n('pieces'),
      cost: n('cost_fcfa'),
      grossMargin: n('gross_margin_fcfa'),
      marginPct: (j['margin_pct'] as num?)?.toDouble(),
      expenses: n('expenses_fcfa'),
      expensesCount: n('expenses_count'),
      profit: n('profit_fcfa'),
      commission: n('commission_fcfa'),
      sellerSales: n('seller_sales_fcfa'),
      byCategory: [
        for (final c in (j['by_category'] as List? ?? const []).cast<Map<String, dynamic>>())
          (
            name: c['name'] as String,
            sales: (c['sales_fcfa'] as num).toInt(),
            margin: (c['margin_fcfa'] as num).toInt(),
            pct: (c['margin_pct'] as num?)?.toDouble(),
          ),
      ],
      products: [
        for (final p in (j['products'] as List? ?? const []).cast<Map<String, dynamic>>())
          (
            id: p['id'] as String,
            name: p['name'] as String,
            thumb: p['thumb'] as String?,
            pieces: (p['pieces'] as num).toInt(),
            sales: (p['sales_fcfa'] as num).toInt(),
            margin: (p['margin_fcfa'] as num?)?.toInt(),
            pct: (p['margin_pct'] as num?)?.toDouble(),
            unknown: p['unknown'] as bool? ?? false,
          ),
      ],
      expensesByCategory: [
        for (final c in (j['expenses_by_category'] as List? ?? const []).cast<Map<String, dynamic>>())
          (name: c['name'] as String, amount: (c['amount_fcfa'] as num).toInt()),
      ],
    );
  }

  final int sales;
  final int orders;
  final int deliveryFees;
  final int knownSales;
  final int unknownSales;
  final int unknownPieces;
  final int pieces;
  final int cost;
  final int grossMargin;
  final double? marginPct;
  final int expenses;
  final int expensesCount;
  final int profit;

  /// Commission sur les ventes des vendeurs (lot C4) et ces ventes.
  final int commission;
  final int sellerSales;
  final List<({String name, int sales, int margin, double? pct})> byCategory;
  final List<({String id, String name, String? thumb, int pieces, int sales, int? margin, double? pct, bool unknown})>
  products;
  final List<({String name, int amount})> expensesByCategory;
}

class Profit {
  const Profit({
    required this.from,
    required this.to,
    required this.prevFrom,
    required this.prevTo,
    required this.marginDropPts,
    required this.current,
    required this.previous,
  });

  factory Profit.fromJson(Map<String, dynamic> j) => Profit(
    from: DateTime.parse(j['from'] as String),
    to: DateTime.parse(j['to'] as String),
    prevFrom: DateTime.parse(j['prev_from'] as String),
    prevTo: DateTime.parse(j['prev_to'] as String),
    marginDropPts: (j['margin_drop_pts'] as num? ?? 5).toInt(),
    current: ProfitPeriod.fromJson((j['current'] as Map).cast<String, dynamic>()),
    previous: ProfitPeriod.fromJson((j['previous'] as Map).cast<String, dynamic>()),
  );

  final DateTime from;
  final DateTime to;
  final DateTime prevFrom;
  final DateTime prevTo;
  final int marginDropPts;
  final ProfitPeriod current;
  final ProfitPeriod previous;

  /// Écart de marge en points (une décimale), null sans comparaison possible.
  double? get marginDelta {
    final a = current.marginPct;
    final b = previous.marginPct;
    return a == null || b == null ? null : ((a - b) * 10).round() / 10;
  }
}

Future<Profit> loadProfit(SupabaseClient client, DateTime from, DateTime to) async {
  try {
    return Profit.fromJson(
      await client.rpc<Map<String, dynamic>>(
        'admin_profit',
        params: {'p_from': statsDate(from), 'p_to': statsDate(to)},
      ),
    );
  } on PostgrestException catch (e) {
    if (const {'22023', '42501'}.contains(e.code)) throw CatalogFailure(e.message);
    throw mapCatalogError(e);
  }
}

/// Deux chiffres clés de plus avec « Statistiques financières » : marge brute et bénéfice (identiques au Web).
List<(String, String, Trend?)> profitTiles(Profit? pr) {
  if (pr == null) return const [];
  final c = pr.current;
  final p = pr.previous;
  return [
    (
      'Marge brute',
      '${fcfaOr(c.grossMargin)}${c.marginPct != null ? ' · ${fmt(c.marginPct!, 1)} %' : ''}',
      trend(c.marginPct, p.marginPct, TrendKind.pts),
    ),
    ('Gain de BurkiBuy', fcfaOr(c.profit), p.profit > 0 ? trend(c.profit, p.profit) : null),
  ];
}

/// Règles du rapport liées à la marge (identiques au Web) : point fort et points à surveiller.
({List<String> strengths, List<String> watch}) profitReportLines(Profit? pr) {
  if (pr == null) return (strengths: const [], watch: const []);
  final md = pr.marginDelta;
  final c = pr.current;
  return (
    strengths: [if (md != null && md >= 1) 'Marge brute en hausse de ${fmt(md, 1)} points.'],
    watch: [
      if (md != null && md <= -pr.marginDropPts)
        'Marge brute en baisse de ${fmt(md.abs(), 1)} points (${fmt(c.marginPct ?? 0, 1)} %).',
      if (c.unknownPieces > 0)
        '${fcfaOr(c.unknownSales)} de ventes sans prix d’achat (${c.unknownPieces} pièce${c.unknownPieces > 1 ? 's' : ''}) : '
            'hors marge et gain.',
    ],
  );
}

/// Classeur Excel : gain de BurkiBuy, articles, catégories, dépenses.
Uint8List buildProfitWorkbook(Profit pr, String filename) {
  final c = pr.current;
  final p = pr.previous;
  return buildWorkbook([
    ExportSpec<List<Object?>>(
      title: 'Gain de BurkiBuy',
      filename: filename,
      columns: [
        ExportColumn('Chiffre', (r) => r[0], width: 36),
        ExportColumn('Période', (r) => r[1], money: true),
        ExportColumn('Période précédente', (r) => r[2], money: true, width: 18),
      ],
      rows: [
        ['Ventes des vendeurs', c.sellerSales, p.sellerSales],
        ['Commission sur les ventes des vendeurs', c.commission, p.commission],
        ['Ventes de la boutique BurkiBuy (livraison comprise)', c.sales, p.sales],
        ['dont frais de livraison (non comptés)', c.deliveryFees, p.deliveryFees],
        ['Ventes d’articles à coût connu', c.knownSales, p.knownSales],
        ['Ventes sans prix d’achat (hors calcul)', c.unknownSales, p.unknownSales],
        ['Coût des articles vendus', c.cost, p.cost],
        ['Marge de la boutique BurkiBuy', c.grossMargin, p.grossMargin],
        ['Dépenses', c.expenses, p.expenses],
        ['Gain de BurkiBuy', c.profit, p.profit],
      ],
    ),
    ExportSpec<
      ({String id, String name, String? thumb, int pieces, int sales, int? margin, double? pct, bool unknown})
    >(
      title: 'Articles',
      filename: filename,
      columns: [
        ExportColumn('Article', (r) => r.name, width: 30),
        ExportColumn('Pièces', (r) => r.pieces),
        ExportColumn('Ventes', (r) => r.sales, money: true),
        ExportColumn('Marge', (r) => r.unknown ? null : r.margin, money: true),
        ExportColumn('Marge (%)', (r) => r.unknown ? 'coût inconnu' : r.pct),
      ],
      rows: c.products,
    ),
    ExportSpec<({String name, int amount})>(
      title: 'Dépenses',
      filename: filename,
      columns: [
        ExportColumn('Catégorie', (r) => r.name, width: 28),
        ExportColumn('Montant', (r) => r.amount, money: true),
      ],
      rows: c.expensesByCategory,
    ),
  ]);
}

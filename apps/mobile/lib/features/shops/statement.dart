import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/supabase/providers.dart';
import '../exports/export_document.dart';
import 'shops.dart' show shopGuard;

/// Relevé mensuel du vendeur et fiche d'une boutique (lot C3) : mêmes données et même calcul que la console Web.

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

/// « novembre 2026 ».
String statementMonthLabel(DateTime m) => '${_months[m.month - 1]} ${m.year}';

/// « 01/11/2026 ».
String statementDay(DateTime d) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(d.day)}/${two(d.month)}/${d.year}';
}

DateTime _day(Object? v) => DateTime.parse('$v'.substring(0, 10));
int _int(Object? v) => (v as num?)?.toInt() ?? 0;

class StatementMonth {
  const StatementMonth({required this.month, required this.complete, required this.salesFcfa});

  factory StatementMonth.fromJson(Map<String, dynamic> j) =>
      StatementMonth(month: _day(j['month']), complete: j['complete'] == true, salesFcfa: _int(j['sales_fcfa']));

  final DateTime month;
  final bool complete;
  final int salesFcfa;

  String get iso => '${month.year}-${month.month.toString().padLeft(2, '0')}-01';
}

List<StatementMonth> statementMonthsFrom(Object? v) => [
  for (final m in (v as List? ?? const [])) StatementMonth.fromJson(Map<String, dynamic>.from(m as Map)),
];

class StatementOrder {
  const StatementOrder(this.number, this.date, this.salesFcfa, this.deliveryFcfa, this.commissionFcfa, this.methods);
  final String number;
  final DateTime date;
  final int salesFcfa;
  final int deliveryFcfa;
  final int commissionFcfa;
  final List<String> methods;
}

class StatementPayout {
  const StatementPayout(this.number, this.date, this.method, this.amountFcfa);
  final String number;
  final DateTime date;
  final String method;
  final int amountFcfa;
}

class Statement {
  const Statement({
    required this.month,
    required this.to,
    required this.issuedOn,
    required this.shopName,
    required this.shopLine,
    required this.orders,
    required this.salesFcfa,
    required this.deliveryFcfa,
    required this.commissionFcfa,
    required this.cashFcfa,
    required this.returnsFcfa,
    required this.payoutsFcfa,
    required this.settlementsFcfa,
    required this.correctionsFcfa,
    required this.balanceFcfa,
    required this.orderRows,
    required this.payoutRows,
  });

  factory Statement.fromJson(Map<String, dynamic> j) {
    final t = Map<String, dynamic>.from(j['totals'] as Map);
    final s = Map<String, dynamic>.from(j['shop'] as Map);
    final place = [s['city'], s['district']].whereType<String>().where((x) => x.isNotEmpty).join(', ');
    return Statement(
      month: _day(j['month']),
      to: _day(j['to']),
      issuedOn: _day(j['issued_on']),
      shopName: '${s['name']}',
      shopLine: [s['owner'], s['phone'], place].whereType<String>().where((x) => x.isNotEmpty).join(' · '),
      orders: _int(t['orders']),
      salesFcfa: _int(t['sales_fcfa']),
      deliveryFcfa: _int(t['delivery_fcfa']),
      commissionFcfa: _int(t['commission_fcfa']),
      cashFcfa: _int(t['cash_fcfa']),
      returnsFcfa: _int(t['returns_fcfa']),
      payoutsFcfa: _int(t['payouts_fcfa']),
      settlementsFcfa: _int(t['settlements_fcfa']),
      correctionsFcfa: _int(t['corrections_fcfa']),
      balanceFcfa: _int(j['balance_fcfa']),
      orderRows: [
        for (final o in (j['orders'] as List? ?? const []))
          StatementOrder(
            '${o['number']}',
            DateTime.parse('${o['date']}').toLocal(),
            _int(o['sales_fcfa']),
            _int(o['delivery_fcfa']),
            _int(o['commission_fcfa']),
            [for (final m in (o['methods'] as List? ?? const [])) '$m'],
          ),
      ],
      payoutRows: [
        for (final p in (j['payouts'] as List? ?? const []))
          StatementPayout(
            '${p['number']}',
            DateTime.parse('${p['date']}').toLocal(),
            '${p['method']}',
            _int(p['amount_fcfa']),
          ),
      ],
    );
  }

  final DateTime month;
  final DateTime to;
  final DateTime issuedOn;
  final String shopName;
  final String shopLine;
  final int orders;
  final int salesFcfa;
  final int deliveryFcfa;
  final int commissionFcfa;
  final int cashFcfa;
  final int returnsFcfa;
  final int payoutsFcfa;
  final int settlementsFcfa;
  final int correctionsFcfa;
  final int balanceFcfa;
  final List<StatementOrder> orderRows;
  final List<StatementPayout> payoutRows;

  /// Ce que le mois a ajouté (ou retiré) à l'argent du vendeur.
  int get movement =>
      salesFcfa +
      deliveryFcfa -
      commissionFcfa -
      cashFcfa +
      returnsFcfa +
      settlementsFcfa +
      correctionsFcfa -
      payoutsFcfa;

  /// Lignes du résumé : solde au début du mois, mouvements, solde à la fin du mois.
  List<({String label, int amount, bool total})> get lines => [
    (label: 'Solde au ${statementDay(month)}', amount: balanceFcfa - movement, total: false),
    (label: 'Ventes livrées ($orders commande${orders > 1 ? 's' : ''})', amount: salesFcfa, total: false),
    (label: 'Frais de livraison', amount: deliveryFcfa, total: false),
    (label: 'Commission BurkiBuy', amount: -commissionFcfa, total: false),
    (label: 'Espèces reçues par le vendeur (paiement à la livraison)', amount: -cashFcfa, total: false),
    if (returnsFcfa != 0) (label: 'Retours remboursés', amount: returnsFcfa, total: false),
    if (settlementsFcfa != 0) (label: 'Sommes dues réglées à BurkiBuy', amount: settlementsFcfa, total: false),
    if (correctionsFcfa != 0) (label: 'Corrections', amount: correctionsFcfa, total: false),
    (label: 'Retraits', amount: -payoutsFcfa, total: false),
    balanceFcfa >= 0
        ? (label: 'Argent du vendeur au ${statementDay(to)}', amount: balanceFcfa, total: true)
        : (label: 'Somme due à BurkiBuy au ${statementDay(to)}', amount: -balanceFcfa, total: true),
  ];

  String get filename {
    final slug = shopName
        .toLowerCase()
        .replaceAll(RegExp('[àâä]'), 'a')
        .replaceAll(RegExp('[éèêë]'), 'e')
        .replaceAll(RegExp('[îï]'), 'i')
        .replaceAll(RegExp('[ôö]'), 'o')
        .replaceAll(RegExp('[ùûü]'), 'u')
        .replaceAll('ç', 'c')
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-|-$'), '');
    return 'burkibuy-releve-$slug-${month.year}-${month.month.toString().padLeft(2, '0')}.pdf';
  }
}

const statementMethods = {
  'cash': 'Espèces',
  'orange_money': 'Orange Money',
  'moov_money': 'Moov Money',
  'mobile_money': 'Mobile money',
  'other': 'Autre',
};

class StatementRepository {
  StatementRepository(this._ref);
  final Ref _ref;

  /// Relevé d'un mois : celui de sa boutique ([shopId] vide) ou, pour l'équipe, celui d'une boutique.
  Future<Statement> statement(String? shopId, StatementMonth month) => shopGuard(() async {
    final j = await _ref
        .read(supabaseClientProvider)
        .rpc<Map<String, dynamic>>('shop_statement', params: {'p_shop_id': shopId, 'p_month': month.iso});
    return Statement.fromJson(j);
  });

  Future<List<StatementMonth>> myMonths() => shopGuard(() async {
    final rows = await _ref.read(supabaseClientProvider).rpc<List<dynamic>>('my_shop_statements');
    return statementMonthsFrom(rows);
  });
}

final statementRepositoryProvider = Provider<StatementRepository>(StatementRepository.new);
final myStatementsProvider = FutureProvider.autoDispose<List<StatementMonth>>(
  (ref) => ref.watch(statementRepositoryProvider).myMonths(),
);

String _signed(int n) => n < 0 ? '− ${pdfMoney(-n)}' : pdfMoney(n);

/// Relevé mensuel en PDF A4 (lot C3, maquette C3-3-Releve).
Future<Uint8List> buildStatementPdf(Statement s) async {
  final kit = await PdfKit.load();
  final doc = pw.Document(theme: kit.theme, title: 'Relevé de ${statementMonthLabel(s.month)}', author: 'BurkiBuy');
  pw.Widget heading(String t) => pw.Padding(
    padding: const pw.EdgeInsets.only(top: 14, bottom: 4),
    child: pw.Text(
      t,
      style: pw.TextStyle(font: kit.title, fontSize: 12, color: pdfOrange),
    ),
  );
  pw.Widget table(List<String> headers, List<List<String>> rows, Set<int> right) => pw.TableHelper.fromTextArray(
    headers: headers,
    data: rows,
    headerStyle: pw.TextStyle(font: kit.semi, fontSize: 8.5, color: pdfInk),
    headerDecoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFFF3F4F6)),
    cellStyle: const pw.TextStyle(fontSize: 8.5, color: pdfInk),
    cellAlignments: {for (final i in right) i: pw.Alignment.centerRight},
    border: const pw.TableBorder(horizontalInside: pw.BorderSide(color: pdfLine, width: .5)),
    cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
  );
  final lines = s.lines;
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(36, 30, 36, 36),
      footer: (ctx) => pw.Text(
        'Relevé établi à partir des commandes livrées et payées. Une question : contact@burkibuy.com ou WhatsApp '
        '65 25 82 01. Développé par FasoSoft.',
        style: const pw.TextStyle(fontSize: 7.5, color: pdfMuted),
      ),
      build: (ctx) => [
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Image(kit.logo, height: 34),
            pw.Spacer(),
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Text(
                  'Relevé de ${statementMonthLabel(s.month)}',
                  style: pw.TextStyle(font: kit.title, fontSize: 16, color: pdfInk),
                ),
                pw.Text(
                  'Du ${statementDay(s.month)} au ${statementDay(s.to)} · émis le ${statementDay(s.issuedOn)}',
                  style: const pw.TextStyle(fontSize: 8.5, color: pdfMuted),
                ),
              ],
            ),
          ],
        ),
        pw.SizedBox(height: 4),
        pw.Text(
          'BURKIBUY · Ouagadougou · contact@burkibuy.com',
          style: const pw.TextStyle(fontSize: 8.5, color: pdfMuted),
        ),
        pw.SizedBox(height: 8),
        pw.Container(
          padding: const pw.EdgeInsets.all(8),
          decoration: pw.BoxDecoration(
            color: const PdfColor.fromInt(0xFFF3F4F6),
            borderRadius: pw.BorderRadius.circular(4),
          ),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(s.shopName, style: pw.TextStyle(font: kit.semi, fontSize: 10)),
              if (s.shopLine.isNotEmpty) pw.Text(s.shopLine, style: const pw.TextStyle(fontSize: 8.5, color: pdfMuted)),
            ],
          ),
        ),
        heading('Résumé'),
        pw.Table(
          border: const pw.TableBorder(horizontalInside: pw.BorderSide(color: pdfLine, width: .5)),
          children: [
            for (final l in lines)
              pw.TableRow(
                children: [
                  pw.Padding(
                    padding: const pw.EdgeInsets.symmetric(vertical: 4),
                    child: pw.Text(l.label, style: pw.TextStyle(fontSize: 9.5, font: l.total ? kit.semi : kit.regular)),
                  ),
                  pw.Padding(
                    padding: const pw.EdgeInsets.symmetric(vertical: 4),
                    child: pw.Align(
                      alignment: pw.Alignment.centerRight,
                      child: pw.Text(
                        l.total ? pdfMoney(l.amount) : _signed(l.amount),
                        style: pw.TextStyle(fontSize: 9.5, font: l.total ? kit.semi : kit.regular),
                      ),
                    ),
                  ),
                ],
              ),
          ],
        ),
        heading('Commandes du mois'),
        table(
          ['Commande', 'Date', 'Ventes', 'Livraison', 'Commission', 'Paiement'],
          s.orderRows.isEmpty
              ? [
                  ['Aucune vente ce mois-ci', '', '', '', '', ''],
                ]
              : [
                  for (final o in s.orderRows)
                    [
                      o.number,
                      statementDay(o.date),
                      pdfMoney(o.salesFcfa),
                      pdfMoney(o.deliveryFcfa),
                      pdfMoney(o.commissionFcfa),
                      o.methods.map((m) => statementMethods[m] ?? m).join(', '),
                    ],
                ],
          {2, 3, 4},
        ),
        heading('Retraits envoyés'),
        table(
          ['Retrait', 'Date', 'Moyen', 'Montant'],
          s.payoutRows.isEmpty
              ? [
                  ['Aucun retrait ce mois-ci', '', '', ''],
                ]
              : [
                  for (final p in s.payoutRows)
                    [p.number, statementDay(p.date), statementMethods[p.method] ?? p.method, pdfMoney(p.amountFcfa)],
                ],
          {3},
        ),
      ],
    ),
  );
  return doc.save();
}

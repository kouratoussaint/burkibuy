import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../exports/export_document.dart';
import 'stats.dart';
import 'profit.dart';

/// Parties à inclure (feuille « Exporter les statistiques », maquette ST-M-Export).
enum StatsPart {
  summary('Vue d’ensemble et chiffres clés'),
  series('Commandé et encaissé par jour'),
  products('Ventes par catégorie et par article'),
  methods('Encaissements par moyen'),
  customers('Clients, lieux et remise'),
  orders('Détail des commandes de la période');

  const StatsPart(this.label);
  final String label;

  /// Cochées par défaut : toutes sauf le détail des commandes.
  static const defaults = {summary, series, products, methods, customers};
}

typedef StatsRow = List<Object?>;

ExportSpec<StatsRow> _sheet(String title, List<String> headers, List<StatsRow> rows, {Set<int> money = const {}}) =>
    ExportSpec<StatsRow>(
      title: title,
      filename: '',
      columns: [
        for (var i = 0; i < headers.length; i++)
          ExportColumn<StatsRow>(headers[i], (r) => r[i], money: money.contains(i), width: i == 0 ? 32 : 16),
      ],
      rows: rows,
    );

typedef KeyFigure = ({String label, Object cur, Object prev, Trend? t});

List<KeyFigure> keyFigures(Stats s) {
  final c = s.current;
  final p = s.previous;
  return [
    if (s.canFinance) ...[
      (label: 'Montant encaissé', cur: c.cashedFcfa, prev: p.cashedFcfa, t: trend(c.cashedFcfa, p.cashedFcfa)),
      (label: 'Montant commandé', cur: c.orderedFcfa, prev: p.orderedFcfa, t: trend(c.orderedFcfa, p.orderedFcfa)),
      (label: 'Panier moyen', cur: c.basket, prev: p.basket, t: trend(c.basket, p.basket)),
    ],
    (label: 'Commandes', cur: c.orders, prev: p.orders, t: trend(c.orders, p.orders, TrendKind.diff)),
    (label: 'Articles vendus', cur: c.itemsSold, prev: p.itemsSold, t: trend(c.itemsSold, p.itemsSold, TrendKind.diff)),
    (
      label: 'Taux d’annulation (%)',
      cur: c.cancelRate,
      prev: p.cancelRate,
      t: trend(c.cancelRate, p.cancelRate, TrendKind.pts, true),
    ),
    (
      label: 'Clients actifs',
      cur: c.activeCustomers,
      prev: p.activeCustomers,
      t: trend(c.activeCustomers, p.activeCustomers, TrendKind.diff),
    ),
    (
      label: 'Nouveaux clients',
      cur: c.newCustomers,
      prev: p.newCustomers,
      t: trend(c.newCustomers, p.newCustomers, TrendKind.diff),
    ),
    (
      label: 'Taux de réachat (%)',
      cur: c.returningRate,
      prev: p.returningRate,
      t: trend(c.returningRate, p.returningRate, TrendKind.pts),
    ),
    if (s.canFinance)
      (
        label: 'Valeur par client',
        cur: c.valuePerCustomer,
        prev: p.valuePerCustomer,
        t: trend(c.valuePerCustomer, p.valuePerCustomer),
      ),
    (
      label: 'Délai moyen de remise (jours)',
      cur: c.handoverDays ?? '—',
      prev: p.handoverDays ?? '—',
      t: trend(c.handoverDays, p.handoverDays, TrendKind.days, true),
    ),
    (
      label: 'Note moyenne des avis',
      cur: c.rating ?? '—',
      prev: p.rating ?? '—',
      t: trend(c.rating, p.rating, TrendKind.rating),
    ),
  ];
}

String _period(Stats s) => '${rangeLabel(s.from, s.to)} · comparé au ${rangeLabel(s.prevFrom, s.prevTo)}';

const _statusLabels = {
  'received': 'Reçue',
  'approved': 'Confirmée',
  'production_preparation': 'En préparation',
  'ready': 'Prête',
  'ready_for_pickup': 'Prête au retrait',
  'out_for_delivery': 'En livraison',
  'delivery_failed': 'Livraison échouée',
  'delivered': 'Livrée',
  'collected': 'Retirée',
  'closed': 'Clôturée',
  'cancelled': 'Annulée',
  'returned': 'Retournée',
};

/// Onglets du classeur, dans l'ordre des parties choisies. `orders` : détail des commandes (admin_orders_report).
List<ExportSpec<StatsRow>> statsSheets(Stats s, Set<StatsPart> parts, {List<Map<String, dynamic>> orders = const []}) {
  final c = s.current;
  final out = <ExportSpec<StatsRow>>[];
  if (parts.contains(StatsPart.summary)) {
    out.add(
      _sheet(
        'Chiffres clés',
        ['Indicateur', 'Période', 'Période précédente', 'Évolution'],
        [
          ['Période : ${_period(s)}', null, null, null],
          for (final k in keyFigures(s)) [k.label, k.cur, k.prev, k.t?.text ?? '—'],
        ],
      ),
    );
    out.add(
      _sheet(
        'Rapidité et qualité',
        ['Indicateur', 'Valeur'],
        [
          ['Reçue → confirmée (minutes)', c.confirmMinutes],
          ['Commande → remise (jours)', c.handoverDays],
          ['Captures vérifiées en moins d’1 h (%)', c.proofsReviewed > 0 ? pct(c.proofsFast, c.proofsReviewed) : null],
          ['Annulations', c.cancelled],
          ['Motif le plus fréquent', s.cancelReason],
          ['Demandes de retour', c.returns],
          ['Note moyenne des avis', c.rating],
          ['Avis publiés', c.reviews],
        ],
      ),
    );
    final g = heatGrid(s);
    out.add(
      _sheet(
        'Jours et heures',
        ['Tranche', ...statsDays],
        [
          for (var r = 0; r < statsSlots.length; r++) [statsSlots[r].title, ...g[r]],
        ],
      ),
    );
  }
  if (parts.contains(StatsPart.series)) {
    out.add(
      _sheet(
        'Évolution',
        s.canFinance ? ['Date', 'Commandes', 'Commandé', 'Encaissé'] : ['Date', 'Commandes'],
        [
          for (final x in s.series)
            [
              statsDate(x.at),
              x.orders,
              if (s.canFinance) ...[x.orderedFcfa ?? 0, x.cashedFcfa ?? 0],
            ],
        ],
        money: {2, 3},
      ),
    );
  }
  if (parts.contains(StatsPart.products)) {
    final totalQ = s.byCategory.fold<int>(0, (a, x) => a + x.quantity);
    out.add(
      _sheet(
        'Catégories',
        ['Catégorie', 'Pièces', 'Part (%)', if (s.canFinance) 'Commandé'],
        [
          for (final x in s.byCategory)
            [x.name, x.quantity, pct(x.quantity, totalQ), if (s.canFinance) x.amountFcfa ?? 0],
        ],
        money: {3},
      ),
    );
    out.add(
      _sheet(
        'Articles',
        ['Article', 'Pièces', if (s.canFinance) 'Commandé', 'Pièces période précédente', 'Évolution (%)'],
        [
          for (final t in s.topProducts)
            [
              t.name,
              t.quantity,
              if (s.canFinance) t.amountFcfa ?? 0,
              t.previousQuantity,
              growth(t.quantity, t.previousQuantity),
            ],
        ],
        money: s.canFinance ? {2} : {},
      ),
    );
  }
  if (parts.contains(StatsPart.methods) && s.canFinance) {
    out.add(
      _sheet(
        'Moyens de paiement',
        ['Moyen', 'Encaissé', 'Part (%)'],
        [
          for (final m in methods(s)) [m.label, m.amount, m.share],
          ['Reste à encaisser', s.outstandingFcfa ?? 0, null],
          ['dont commandes déjà remises', s.handedOverUnpaidFcfa ?? 0, null],
        ],
        money: {1},
      ),
    );
  }
  if (parts.contains(StatsPart.customers)) {
    final kept = s.delivery + s.pickup;
    out.add(
      _sheet(
        'Remise et quartiers',
        ['Mode ou quartier', 'Commandes', 'Part (%)'],
        [
          ['Livraison', s.delivery, pct(s.delivery, kept)],
          ['Retrait', s.pickup, pct(s.pickup, kept)],
          for (final d in s.districts) ['Quartier : ${d.name}', d.orders, pct(d.orders, s.delivery)],
        ],
      ),
    );
    out.add(
      _sheet(
        'Clients',
        ['Indicateur', 'Valeur'],
        [
          ['Clients actifs', c.activeCustomers],
          ['Avec compte', c.activeCustomers - c.guestCustomers],
          ['Invités (sans compte)', c.guestCustomers],
          ['Nouveaux clients (1re commande)', c.newCustomers],
          ['Clients fidèles (2 commandes et +)', c.returningCustomers],
          ['Taux de réachat (%)', c.returningRate],
          ['Délai moyen entre deux commandes (jours)', s.daysBetweenOrders],
          ['Commandes par client actif', s.ordersPerCustomer],
          if (s.canFinance) ...[
            ['Valeur par client (F)', c.valuePerCustomer],
            ['Panier moyen nouveau client (F)', s.basketNewFcfa],
            ['Panier moyen client fidèle (F)', s.basketReturningFcfa],
          ],
          ['Clients ayant laissé un avis', c.reviewers],
          for (final w in s.newByWeek) ['Nouveaux clients, semaine du ${statsDate(w.week)}', w.customers],
        ],
      ),
    );
    if (s.topCustomers != null) {
      out.add(
        _sheet(
          'Meilleurs clients',
          ['Client', 'Commandes', if (s.canFinance) 'Commandé'],
          [
            for (final t in s.topCustomers!) [t.name, t.orders, if (s.canFinance) t.amountFcfa ?? 0],
          ],
          money: {2},
        ),
      );
    }
    if (s.toRelaunch != null) {
      out.add(
        _sheet(
          'À relancer',
          ['Client', 'WhatsApp', 'Jours sans commande', 'Commandes'],
          [
            for (final t in s.toRelaunch!) [t.name, t.whatsapp, t.days, t.orders],
          ],
        ),
      );
    }
    if (s.dues != null) {
      out.add(
        _sheet(
          'Reste à payer',
          ['Client', 'Commande', 'Reste'],
          [
            for (final d in s.dues!) [d.name, d.number, d.balanceFcfa],
          ],
          money: {2},
        ),
      );
    }
  }
  if (parts.contains(StatsPart.orders) && orders.isNotEmpty) {
    out.add(
      _sheet(
        'Détail des commandes',
        ['Commande', 'Date', 'Client', 'Statut', 'Mode', 'Commandé', 'Encaissé', 'Reste'],
        [
          for (final o in orders)
            [
              o['number'],
              o['day'],
              o['customer'],
              _statusLabels[o['status']] ?? o['status'],
              o['fulfillment'] == 'delivery' ? 'Livraison' : 'Retrait',
              o['ordered_fcfa'],
              o['paid_fcfa'],
              o['balance_fcfa'],
            ],
        ],
        money: {5, 6, 7},
      ),
    );
  }
  return out;
}

Uint8List buildStatsWorkbook(Stats s, Set<StatsPart> parts, {List<Map<String, dynamic>> orders = const []}) =>
    buildWorkbook(statsSheets(s, parts, orders: orders));

// ------------------------------------------------------------------------------------------------ Rapport PDF
const _green = PdfColor.fromInt(0xFF047857);
const _red = PdfColor.fromInt(0xFFB91C1C);

/// Rapport de la boutique en PDF A4 : page 1 rapport (titre, chiffres clés, points forts, à surveiller, graphique,
/// en bref), puis le détail des parties choisies.
Future<Uint8List> buildStatsReportPdf(
  Stats s,
  String periodName, {
  String? author,
  Set<StatsPart> parts = StatsPart.defaults,
  List<Map<String, dynamic>> orders = const [],
  DateTime? now,
  ReportRules rules = defaultReportRules,
  Profit? profit,
}) async {
  final kit = await PdfKit.load();
  final r = buildReport(s, periodName, rules, profit);
  final c = s.current;
  final p = s.previous;
  final tiles = <(String, String, Trend?)>[
    if (s.canFinance) ...[
      ('Encaissé', pdfMoney(c.cashedFcfa), trend(c.cashedFcfa, p.cashedFcfa)),
      ('Commandé', pdfMoney(c.orderedFcfa), trend(c.orderedFcfa, p.orderedFcfa)),
      ('Commandes', fmt(c.orders), trend(c.orders, p.orders, TrendKind.diff)),
      ('Clients actifs', fmt(c.activeCustomers), trend(c.activeCustomers, p.activeCustomers, TrendKind.diff)),
      ('Panier moyen', pdfMoney(c.basket), trend(c.basket, p.basket)),
    ] else ...[
      ('Commandes', fmt(c.orders), trend(c.orders, p.orders, TrendKind.diff)),
      ('Articles vendus', fmt(c.itemsSold), trend(c.itemsSold, p.itemsSold, TrendKind.diff)),
      ('Clients actifs', fmt(c.activeCustomers), trend(c.activeCustomers, p.activeCustomers, TrendKind.diff)),
      ('Nouveaux clients', fmt(c.newCustomers), trend(c.newCustomers, p.newCustomers, TrendKind.diff)),
      ('Taux de réachat', '${c.returningRate} %', trend(c.returningRate, p.returningRate, TrendKind.pts)),
    ],
    ('Annulations', '${c.cancelRate} %', trend(c.cancelRate, p.cancelRate, TrendKind.pts, true)),
    (
      'Délai de remise',
      c.handoverDays == null ? '—' : '${fmt(c.handoverDays!, 1)} j',
      trend(c.handoverDays, p.handoverDays, TrendKind.days, true),
    ),
    ('Note des avis', c.rating == null ? '—' : '${fmt(c.rating!, 1)} / 5', trend(c.rating, p.rating, TrendKind.rating)),
    ...profitTiles(profit),
  ];
  const muted = pw.TextStyle(fontSize: 8.5, color: pdfMuted);

  pw.Widget box(String title, List<String> items, PdfColor bg, PdfColor dot) => pw.Expanded(
    child: pw.Container(
      padding: const pw.EdgeInsets.all(10),
      decoration: pw.BoxDecoration(color: bg, borderRadius: pw.BorderRadius.circular(6)),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(title, style: pw.TextStyle(font: kit.semi, fontSize: 10)),
          pw.SizedBox(height: 6),
          for (final it in items)
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 4),
              child: pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Container(
                    width: 4,
                    height: 4,
                    margin: const pw.EdgeInsets.only(top: 3.5, right: 6),
                    decoration: pw.BoxDecoration(color: dot, shape: pw.BoxShape.circle),
                  ),
                  pw.Expanded(child: pw.Text(it, style: const pw.TextStyle(fontSize: 8.5))),
                ],
              ),
            ),
        ],
      ),
    ),
  );

  pw.Widget chart() {
    final a = [for (final x in s.series) (s.canFinance ? (x.orderedFcfa ?? 0) : x.orders).toDouble()];
    final b = [for (final x in s.series) (x.cashedFcfa ?? 0).toDouble()];
    final max = [1.0, ...a, if (s.canFinance) ...b].reduce((x, y) => x > y ? x : y);
    final step = (s.series.length / 6).ceil().clamp(1, 1000);
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(
          '${s.canFinance ? 'Commandé et encaissé' : 'Commandes'} ${s.group.title}',
          style: pw.TextStyle(font: kit.semi, fontSize: 10),
        ),
        pw.SizedBox(height: 6),
        pw.SizedBox(
          height: 110,
          child: pw.CustomPaint(
            size: const PdfPoint(double.infinity, 110),
            painter: (canvas, size) {
              final n = (s.series.length - 1).clamp(1, 1 << 30);
              double x(int i) => i / n * size.x;
              double y(double v) => v / max * size.y;
              canvas
                ..setStrokeColor(pdfLine)
                ..setLineWidth(.5);
              for (var k = 0; k <= 2; k++) {
                canvas
                  ..moveTo(0, size.y * k / 2)
                  ..lineTo(size.x, size.y * k / 2)
                  ..strokePath();
              }
              void line(List<double> v, PdfColor color) {
                if (v.length < 2) return;
                canvas
                  ..setStrokeColor(color)
                  ..setLineWidth(1.4)
                  ..moveTo(x(0), y(v[0]));
                for (var i = 1; i < v.length; i++) {
                  canvas.lineTo(x(i), y(v[i]));
                }
                canvas.strokePath();
              }

              line(a, pdfOrange);
              if (s.canFinance) line(b, pdfInk);
            },
          ),
        ),
        pw.SizedBox(height: 3),
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            for (var i = 0; i < s.series.length; i += step)
              pw.Text(
                '${s.series[i].at.day}/${s.series[i].at.month}',
                style: const pw.TextStyle(fontSize: 6.5, color: pdfMuted),
              ),
          ],
        ),
        if (s.canFinance)
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 4),
            child: pw.Row(
              children: [
                pw.Container(width: 8, height: 2, color: pdfOrange),
                pw.Text(' Commandé   ', style: const pw.TextStyle(fontSize: 7, color: pdfMuted)),
                pw.Container(width: 8, height: 2, color: pdfInk),
                pw.Text(' Encaissé', style: const pw.TextStyle(fontSize: 7, color: pdfMuted)),
              ],
            ),
          ),
      ],
    );
  }

  pw.Widget table(String title, List<String> headers, List<List<String>> rows, {Set<int> right = const {}}) =>
      pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.SizedBox(height: 10),
          pw.Text(title, style: pw.TextStyle(font: kit.semi, fontSize: 10.5)),
          pw.SizedBox(height: 4),
          pw.TableHelper.fromTextArray(
            headers: headers,
            data: rows,
            headerStyle: pw.TextStyle(font: kit.semi, fontSize: 8.5, color: PdfColors.white),
            headerDecoration: const pw.BoxDecoration(color: pdfOrange),
            cellStyle: const pw.TextStyle(fontSize: 8.5, color: pdfInk),
            cellAlignments: {
              for (var i = 0; i < headers.length; i++)
                i: right.contains(i) ? pw.Alignment.centerRight : pw.Alignment.centerLeft,
            },
            oddRowDecoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFFF9FAFB)),
            border: const pw.TableBorder(horizontalInside: pw.BorderSide(color: pdfLine, width: .5)),
            cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
          ),
        ],
      );

  final totalQ = s.byCategory.fold<int>(0, (a, x) => a + x.quantity);
  final detail = <pw.Widget>[
    if (parts.contains(StatsPart.products) && s.topProducts.isNotEmpty)
      table(
        'Articles',
        ['Article', 'Pièces', if (s.canFinance) 'Commandé', 'Évol.'],
        [
          for (final t in s.topProducts)
            [
              t.name,
              '${t.quantity}',
              if (s.canFinance) pdfMoney(t.amountFcfa ?? 0),
              switch (growth(t.quantity, t.previousQuantity)) {
                null => 'nouveau',
                final g => '${g > 0 ? '+' : ''}$g %',
              },
            ],
        ],
        right: {1, 2, 3},
      ),
    if (parts.contains(StatsPart.products) && s.byCategory.isNotEmpty)
      table(
        'Ventes par catégorie',
        ['Catégorie', 'Pièces', 'Part', if (s.canFinance) 'Commandé'],
        [
          for (final x in s.byCategory)
            [x.name, '${x.quantity}', '${pct(x.quantity, totalQ)} %', if (s.canFinance) pdfMoney(x.amountFcfa ?? 0)],
        ],
        right: {1, 2, 3},
      ),
    if (parts.contains(StatsPart.methods) && s.canFinance && methods(s).isNotEmpty)
      table(
        'Encaissé par moyen',
        ['Moyen', 'Encaissé', 'Part'],
        [
          for (final m in methods(s)) [m.label, pdfMoney(m.amount), '${m.share} %'],
        ],
        right: {1, 2},
      ),
    if (parts.contains(StatsPart.customers) && (s.topCustomers?.isNotEmpty ?? false))
      table(
        'Meilleurs clients',
        ['Client', 'Commandes', if (s.canFinance) 'Commandé'],
        [
          for (final t in s.topCustomers!) [t.name, '${t.orders}', if (s.canFinance) pdfMoney(t.amountFcfa ?? 0)],
        ],
        right: {1, 2},
      ),
    if (parts.contains(StatsPart.customers) && (s.toRelaunch?.isNotEmpty ?? false))
      table(
        'À relancer (sans commande récente)',
        ['Client', 'WhatsApp', 'Jours'],
        [
          for (final t in s.toRelaunch!) [t.name, t.whatsapp ?? '', '${t.days}'],
        ],
        right: {2},
      ),
    if (parts.contains(StatsPart.summary))
      table(
        'Rapidité et qualité',
        ['Indicateur', 'Valeur'],
        [
          ['Reçue → confirmée', c.confirmMinutes == null ? '—' : '${c.confirmMinutes} min'],
          ['Commande → remise', c.handoverDays == null ? '—' : '${fmt(c.handoverDays!, 1)} jour'],
          [
            'Captures vérifiées en moins d’1 h',
            c.proofsReviewed > 0 ? '${pct(c.proofsFast, c.proofsReviewed)} %' : '—',
          ],
          ['Annulations', '${c.cancelled}${s.cancelReason != null ? ' · ${s.cancelReason}' : ''}'],
          ['Demandes de retour', '${c.returns}'],
          ['Note moyenne des avis', c.rating == null ? '—' : '${fmt(c.rating!, 1)} / 5 · ${c.reviews} avis'],
        ],
        right: {1},
      ),
    if (parts.contains(StatsPart.orders) && orders.isNotEmpty)
      table(
        'Détail des commandes',
        ['Commande', 'Date', 'Client', 'Commandé', 'Encaissé', 'Reste'],
        [
          for (final o in orders)
            [
              '${o['number']}',
              '${o['day']}',
              '${o['customer']}',
              pdfMoney(o['ordered_fcfa'] as num),
              pdfMoney(o['paid_fcfa'] as num),
              pdfMoney(o['balance_fcfa'] as num),
            ],
        ],
        right: {3, 4, 5},
      ),
  ];

  final doc = pw.Document(theme: kit.theme, title: 'Rapport de la boutique', author: 'BurkiBuy');
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(40, 34, 40, 36),
      footer: (ctx) => pw.Row(
        children: [
          pw.Text('BurkiBuy · Rapport de la boutique', style: const pw.TextStyle(fontSize: 8, color: pdfMuted)),
          pw.Spacer(),
          pw.Text(
            'Page ${ctx.pageNumber} / ${ctx.pagesCount}',
            style: const pw.TextStyle(fontSize: 8, color: pdfMuted),
          ),
        ],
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
                pw.Text('Édité le ${pdfStamp(now ?? DateTime.now()).split(' ').first}', style: muted),
                if (author != null) pw.Text('par $author', style: muted),
              ],
            ),
          ],
        ),
        pw.SizedBox(height: 14),
        pw.Text('Rapport de la boutique · ${rangeLabel(s.from, s.to)}', style: muted),
        pw.SizedBox(height: 3),
        pw.Text(
          r.headline,
          style: pw.TextStyle(font: kit.title, fontSize: 17, color: pdfInk),
        ),
        pw.SizedBox(height: 3),
        pw.Text(r.summary, style: const pw.TextStyle(fontSize: 9, color: pdfMuted)),
        pw.SizedBox(height: 10),
        pw.GridView(
          crossAxisCount: 4,
          childAspectRatio: .42,
          crossAxisSpacing: 6,
          mainAxisSpacing: 6,
          children: [
            for (final (label, value, t) in tiles)
              pw.Container(
                padding: const pw.EdgeInsets.all(7),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: pdfLine, width: .6),
                  borderRadius: pw.BorderRadius.circular(4),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(label, style: const pw.TextStyle(fontSize: 7.5, color: pdfMuted)),
                    pw.Text(value, style: pw.TextStyle(font: kit.semi, fontSize: 12)),
                    if (t != null) pw.Text(t.text, style: pw.TextStyle(fontSize: 7.5, color: t.good ? _green : _red)),
                  ],
                ),
              ),
          ],
        ),
        pw.SizedBox(height: 10),
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            box(
              'Points forts',
              r.strengths.isEmpty ? ['Rien de marquant sur cette période.'] : r.strengths,
              const PdfColor.fromInt(0xFFDCF7EC),
              _green,
            ),
            pw.SizedBox(width: 8),
            box(
              'À surveiller',
              r.watch.isEmpty ? ['Rien à signaler.'] : r.watch,
              const PdfColor.fromInt(0xFFFEF3C7),
              const PdfColor.fromInt(0xFFD97706),
            ),
          ],
        ),
        pw.SizedBox(height: 12),
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(flex: 6, child: parts.contains(StatsPart.series) ? chart() : pw.SizedBox()),
            pw.SizedBox(width: 14),
            pw.Expanded(
              flex: 5,
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text('En bref', style: pw.TextStyle(font: kit.semi, fontSize: 10)),
                  pw.SizedBox(height: 4),
                  for (final (k, v) in r.brief)
                    pw.Container(
                      padding: const pw.EdgeInsets.symmetric(vertical: 3.5),
                      decoration: const pw.BoxDecoration(
                        border: pw.Border(bottom: pw.BorderSide(color: pdfLine, width: .5)),
                      ),
                      child: pw.Row(
                        children: [
                          pw.Text(k, style: muted),
                          pw.Spacer(),
                          pw.Text(v, style: pw.TextStyle(font: kit.semi, fontSize: 8.5)),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        if (detail.isNotEmpty) ...[
          pw.NewPage(),
          pw.Text(
            'Détail de la période',
            style: pw.TextStyle(font: kit.title, fontSize: 14, color: pdfInk),
          ),
          pw.Text(_period(s), style: muted),
          ...detail,
        ],
      ],
    ),
  );
  return doc.save();
}

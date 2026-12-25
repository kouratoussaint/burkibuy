import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:burkibuy/features/exports/export_document.dart';
import 'package:burkibuy/features/exports/receipt_pdf.dart';

typedef _Row = ({String n, int total, int paid});

ExportSpec<_Row> _spec(List<_Row> rows) => ExportSpec(
  title: 'Commandes',
  filename: 'burkibuy-commandes',
  totals: true,
  rows: rows,
  columns: [
    ExportColumn('Commande', (r) => r.n),
    ExportColumn('Total', (r) => r.total, money: true),
    ExportColumn('Payé', (r) => r.paid, money: true),
  ],
);

Map<String, dynamic> _receiptJson({bool voided = false}) => {
  'shop': {'name': 'BurkiBuy', 'whatsapp': '+22670000000'},
  'receipt_number': 'REC-000004',
  'received_at': '2026-12-16T14:14:00Z',
  'amount_fcfa': 6000,
  'method': 'orange_money',
  'reference': 'MP241216',
  'voided': voided,
  'void_reason': voided ? 'Doublon' : null,
  'received_by': 'Moussa Koura',
  'order': {
    'number': 'BB-000131',
    'created_at': '2026-12-16T13:50:00Z',
    'fulfillment': 'delivery',
    'items_total_fcfa': 8000,
    'delivery_fee_fcfa': 1000,
    'total_fcfa': 9000,
    'customer': 'Awa Zongo',
    'phone': '+22670000001',
    'items': [
      {'title': 'T-shirt Burkina Fière · Noir · L', 'quantity': 1, 'total_fcfa': 4000},
      {'title': 'T-shirt Ouaga Vibes · Blanc · M', 'quantity': 1, 'total_fcfa': 4000},
    ],
  },
  'paid_at_receipt_fcfa': 6000,
  'paid_fcfa': 6000,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('ligne de total sur les montants, aucune sur une liste vide', () {
    expect(_spec([(n: 'BB-1', total: 9000, paid: 6000), (n: 'BB-2', total: 5500, paid: 0)]).data(), [
      ['BB-1', 9000, 6000],
      ['BB-2', 5500, 0],
      ['Total', 14500, 6000],
    ]);
    expect(_spec([]).data(), isEmpty);
  });

  test('montants « 9 000 F » et nom de fichier daté', () {
    expect(pdfMoney(1948000), '1 948 000 F');
    expect(pdfMoney(0), '0 F');
    expect(exportName('stock', DateTime(2026, 12, 6)), 'burkibuy-stock-2026-12-06');
  });

  test('classeur .xlsx : feuille nommée, en-tête, nombres, texte échappé', () {
    final bytes = buildXlsx(_spec([(n: 'A & <B>', total: 9000, paid: 6000)]));
    final zip = ZipDecoder().decodeBytes(bytes);
    String file(String name) => utf8.decode(zip.findFile(name)!.content as List<int>);
    expect(file('xl/workbook.xml'), contains('name="Commandes"'));
    final sheet = file('xl/worksheets/sheet1.xml');
    expect(sheet, contains('<t xml:space="preserve">Commande</t>'));
    expect(sheet, contains('A &amp; &lt;B&gt;'));
    expect(sheet, contains('<c r="B2" s="2"><v>9000</v></c>'));
    expect(sheet, contains('<c r="B3" s="4"><v>9000</v></c>'), reason: 'total en gras, format monétaire');
    expect(file('xl/styles.xml'), contains('FF306E35'));
  });

  test('reçu : lecture et reste à la date du reçu', () {
    final r = Receipt.fromJson(_receiptJson());
    expect(r.method, 'Orange Money');
    expect(r.items, hasLength(2));
    expect(r.restAtReceipt, 3000);
  });

  test('reçu PDF et liste PDF fabriqués (logo et polices de l’application)', () async {
    final pdf = await buildReceiptPdf(Receipt.fromJson(_receiptJson(voided: true)));
    expect(String.fromCharCodes(pdf.take(4)), '%PDF');
    final table = await buildTablePdf(_spec([(n: 'BB-1', total: 9000, paid: 6000)]));
    expect(String.fromCharCodes(table.take(4)), '%PDF');
  });
}

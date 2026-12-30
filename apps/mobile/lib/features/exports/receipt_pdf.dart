import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../orders/data/orders_repository.dart' show PaymentMethod;
import 'export_document.dart';

/// Reçu d'encaissement (RPC get_receipt), même présentation que le reçu de la console Web.
class Receipt {
  const Receipt({
    required this.shopName,
    required this.shopWhatsapp,
    this.shopLines = const [],
    this.shopFooter,
    required this.number,
    required this.receivedAt,
    required this.amountFcfa,
    required this.method,
    required this.reference,
    required this.voided,
    required this.voidReason,
    required this.receivedBy,
    required this.orderNumber,
    required this.orderCreatedAt,
    required this.delivery,
    required this.deliveryFeeFcfa,
    this.discountFcfa = 0,
    this.promoCode,
    required this.totalFcfa,
    this.dueFcfa,
    this.deliveryApart = false,
    required this.customer,
    required this.phone,
    required this.items,
    required this.paidAtReceiptFcfa,
  });

  factory Receipt.fromJson(Map<String, dynamic> j) {
    final o = j['order'] as Map<String, dynamic>;
    final shop = j['shop'] as Map<String, dynamic>;
    int n(Object? v) => (v as num? ?? 0).toInt();
    return Receipt(
      shopName: shop['name'] as String? ?? 'BurkiBuy',
      shopWhatsapp: shop['whatsapp'] as String?,
      shopLines: receiptShopLines(shop),
      shopFooter: shop['footer'] as String?,
      number: j['receipt_number'] as String,
      receivedAt: DateTime.parse(j['received_at'] as String).toLocal(),
      amountFcfa: n(j['amount_fcfa']),
      method: PaymentMethod.of(j['method'] as String).label,
      reference: j['reference'] as String?,
      voided: j['voided'] == true,
      voidReason: j['void_reason'] as String?,
      receivedBy: j['received_by'] as String?,
      orderNumber: o['number'] as String,
      orderCreatedAt: DateTime.parse(o['created_at'] as String).toLocal(),
      delivery: o['fulfillment'] == 'delivery',
      deliveryFeeFcfa: n(o['delivery_fee_fcfa']),
      discountFcfa: n(o['discount_fcfa']),
      promoCode: o['promo_code'] as String?,
      totalFcfa: n(o['total_fcfa']),
      dueFcfa: (o['due_fcfa'] as num?)?.toInt(),
      deliveryApart: o['delivery_apart'] == true,
      customer: o['customer'] as String? ?? 'Client',
      phone: o['phone'] as String?,
      items: [
        for (final i in (o['items'] as List? ?? const []).cast<Map<String, dynamic>>())
          (title: i['title'] as String, quantity: n(i['quantity']), totalFcfa: n(i['total_fcfa'])),
      ],
      paidAtReceiptFcfa: n(j['paid_at_receipt_fcfa']),
    );
  }

  final String shopName;
  final String? shopWhatsapp;

  /// En-tête (lot F2) : nom et téléphones, adresse, RCCM et IFU ; une ligne vide est omise.
  final List<String> shopLines;
  final String? shopFooter;
  final String number;
  final DateTime receivedAt;
  final int amountFcfa;
  final String method;
  final String? reference;
  final bool voided;
  final String? voidReason;
  final String? receivedBy;
  final String orderNumber;
  final DateTime orderCreatedAt;
  final bool delivery;
  final int deliveryFeeFcfa;

  /// Remise sur la commande (lots C2 et C3) et code promo utilisé.
  final int discountFcfa;
  final String? promoCode;
  final int totalFcfa;

  /// Sans la livraison, payée au livreur ; vide : le total.
  final int? dueFcfa;
  final bool deliveryApart;
  final String customer;
  final String? phone;
  final List<({String title, int quantity, int totalFcfa})> items;
  final int paidAtReceiptFcfa;

  int get restAtReceipt => ((dueFcfa ?? totalFcfa) - paidAtReceiptFcfa).clamp(0, totalFcfa);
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
String _long(DateTime d) =>
    '${d.day} ${_months[d.month - 1]} ${d.year} à ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
String _short(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

/// Reçu au format A5 : logo, numéro, client, commande, montant reçu en grand, articles, payé et reste à cette date.
Future<Uint8List> buildReceiptPdf(Receipt r, {DateTime? now}) async {
  final kit = await PdfKit.load();
  const orange = PdfColor.fromInt(0xFF306E35);
  const soft = PdfColor.fromInt(0xFFE2EFE3);
  const ink = PdfColor.fromInt(0xFF111827);
  const muted = PdfColor.fromInt(0xFF4B5563);
  final small = const pw.TextStyle(fontSize: 9, color: muted);
  final body = const pw.TextStyle(fontSize: 9, color: ink);
  final strong = pw.TextStyle(font: kit.semi, fontSize: 9, color: ink);

  pw.Widget kv(String k, String v) => pw.Padding(
    padding: const pw.EdgeInsets.only(bottom: 4),
    child: pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.SizedBox(width: 100, child: pw.Text(k, style: small)),
        pw.Expanded(child: pw.Text(v, style: body)),
      ],
    ),
  );

  final doc = pw.Document(theme: kit.theme, title: 'Reçu ${r.number}', author: r.shopName);
  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a5,
      margin: const pw.EdgeInsets.fromLTRB(32, 0, 32, 24),
      build: (ctx) => pw.Stack(
        children: [
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Container(height: 10, color: orange),
              pw.SizedBox(height: 18),
              pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Image(kit.receiptLogo, height: 42),
                  pw.Spacer(),
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Text(
                        'Reçu',
                        style: pw.TextStyle(font: kit.title, fontSize: 20, color: ink),
                      ),
                      pw.Text(r.number, style: const pw.TextStyle(fontSize: 10, color: muted)),
                    ],
                  ),
                ],
              ),
              pw.SizedBox(height: 6),
              for (final line
                  in r.shopLines.isEmpty
                      ? [
                          [r.shopName, if (r.shopWhatsapp != null) 'WhatsApp ${r.shopWhatsapp}'].join(' · '),
                        ]
                      : r.shopLines)
                pw.Text(line, style: small),
              pw.Divider(color: const PdfColor.fromInt(0xFFE5E7EB)),
              kv('Date', _long(r.receivedAt)),
              kv('Client', [r.customer, if (r.phone != null) r.phone!].join(' · ')),
              kv('Commande', '${r.orderNumber} du ${_short(r.orderCreatedAt)}'),
              kv('Moyen de paiement', r.method),
              if (r.reference != null) kv('Référence', r.reference!),
              if (r.receivedBy != null) kv('Encaissé par', r.receivedBy!),
              pw.SizedBox(height: 8),
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: const pw.BoxDecoration(
                  color: soft,
                  borderRadius: pw.BorderRadius.all(pw.Radius.circular(8)),
                ),
                child: pw.Row(
                  children: [
                    pw.Text('Montant reçu', style: body),
                    pw.Spacer(),
                    pw.Text(
                      pdfMoney(r.amountFcfa),
                      style: pw.TextStyle(font: kit.title, fontSize: 20, color: ink),
                    ),
                  ],
                ),
              ),
              pw.SizedBox(height: 12),
              pw.TableHelper.fromTextArray(
                headers: const ['Article', 'Qté', 'Montant'],
                data: [
                  for (final i in r.items) [i.title, '${i.quantity}', pdfMoney(i.totalFcfa)],
                  if (r.delivery)
                    [
                      r.deliveryApart ? 'Livraison, en espèces au livreur' : 'Livraison',
                      '',
                      pdfMoney(r.deliveryFeeFcfa),
                    ],
                  if (r.discountFcfa > 0)
                    [
                      r.promoCode != null ? 'Remise (code ${r.promoCode})' : 'Remise',
                      '',
                      '-${pdfMoney(r.discountFcfa)}',
                    ],
                  ['Total de la commande', '', pdfMoney(r.totalFcfa)],
                ],
                headerStyle: pw.TextStyle(font: kit.semi, fontSize: 8.5, color: PdfColors.white),
                headerDecoration: const pw.BoxDecoration(color: ink),
                cellStyle: const pw.TextStyle(fontSize: 8.5, color: ink),
                columnWidths: const {0: pw.FlexColumnWidth(), 1: pw.FixedColumnWidth(32), 2: pw.FixedColumnWidth(70)},
                cellAlignments: const {0: pw.Alignment.centerLeft, 1: pw.Alignment.center, 2: pw.Alignment.centerRight},
                oddRowDecoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFFF3F4F6)),
                border: null,
                textStyleBuilder: (index, data, rowNum) =>
                    rowNum == r.items.length + (r.delivery ? 1 : 0) + (r.discountFcfa > 0 ? 1 : 0) + 1 ? strong : null,
              ),
              pw.SizedBox(height: 10),
              pw.Row(
                children: [
                  pw.Text('Payé à cette date', style: small),
                  pw.Spacer(),
                  pw.Text(pdfMoney(r.paidAtReceiptFcfa), style: body),
                ],
              ),
              pw.SizedBox(height: 3),
              pw.Row(
                children: [
                  pw.Text('Reste à payer à cette date', style: small),
                  pw.Spacer(),
                  pw.Text(pdfMoney(r.restAtReceipt), style: strong),
                ],
              ),
              if (r.voided) ...[
                pw.SizedBox(height: 10),
                pw.Text(
                  'Encaissement annulé : ${r.voidReason ?? ''}',
                  style: const pw.TextStyle(fontSize: 9, color: PdfColors.red),
                ),
              ],
              pw.Spacer(),
              if (r.shopFooter != null && r.shopFooter!.trim().isNotEmpty)
                pw.Padding(
                  padding: const pw.EdgeInsets.only(bottom: 4),
                  child: pw.Center(
                    child: pw.Text(
                      r.shopFooter!,
                      textAlign: pw.TextAlign.center,
                      style: const pw.TextStyle(fontSize: 8.5, color: muted),
                    ),
                  ),
                ),
              pw.Center(
                child: pw.Text(
                  'Merci pour votre achat. Ce reçu atteste du paiement indiqué ci-dessus.',
                  style: const pw.TextStyle(fontSize: 8, color: muted),
                ),
              ),
              pw.Center(
                child: pw.Text(
                  'Édité le ${_short(now ?? DateTime.now())}',
                  style: const pw.TextStyle(fontSize: 8, color: muted),
                ),
              ),
            ],
          ),
          if (r.voided)
            pw.Center(
              child: pw.Transform.rotateBox(
                angle: 0.4,
                child: pw.Text(
                  'ANNULÉ',
                  style: pw.TextStyle(font: kit.title, fontSize: 52, color: const PdfColor(0.94, 0.27, 0.27, 0.55)),
                ),
              ),
            ),
        ],
      ),
    ),
  );
  return doc.save();
}

/// Lignes d'en-tête du reçu à partir de l'identité de la boutique (mêmes règles que la console Web).
List<String> receiptShopLines(Map<String, dynamic> shop) {
  String join(List<String?> parts) => parts.whereType<String>().where((p) => p.trim().isNotEmpty).join(' · ');
  String? tag(String label, Object? v) => v is String && v.trim().isNotEmpty ? '$label $v' : null;
  return [
    join([shop['name'] as String? ?? 'BurkiBuy', tag('Tél.', shop['phone']), tag('WhatsApp', shop['whatsapp'])]),
    join([shop['email'] as String?]),
    join([shop['address'] as String?, shop['city'] as String?]),
    join([tag('RCCM', shop['rccm']), tag('IFU', shop['ifu'])]),
  ].where((l) => l.isNotEmpty).toList();
}

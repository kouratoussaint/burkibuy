import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/format/date_time.dart';
import '../orders/presentation/order_parts.dart' show mmF;
import '../shops/seller_money.dart';
import 'export_document.dart';

/// Reçu d'un retrait envoyé au vendeur (lot 4).
Future<Uint8List> buildPayoutReceipt(SellerPayout p, {required String shop, DateTime? now}) async {
  final kit = await PdfKit.load();
  final doc = pw.Document(theme: kit.theme, title: 'Reçu de retrait ${p.number}');
  final muted = PdfColor.fromHex('#4B5563'), line = PdfColor.fromHex('#E5E7EB');
  String plain(String s) => s.replaceAll('\u202f', '\u00a0');
  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a5,
      margin: const pw.EdgeInsets.all(32),
      build: (_) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          pw.Align(alignment: pw.Alignment.centerLeft, child: pw.Image(kit.receiptLogo, height: 40)),
          pw.SizedBox(height: 18),
          pw.Text('Reçu de retrait', style: pw.TextStyle(font: kit.title, fontSize: 20)),
          pw.Text(p.number, style: pw.TextStyle(color: muted)),
          pw.SizedBox(height: 18),
          pw.Text(plain(mmF(p.amountFcfa)), style: pw.TextStyle(font: kit.title, fontSize: 30)),
          pw.SizedBox(height: 12),
          for (final (l, v) in [
            ('Boutique', shop),
            ('Envoyé sur', '${moneyMethodLabel(p.method)}, ${localPhone(p.phone)}'),
            ('Au nom de', p.holder),
            ('Demandé le', mmDateTime(p.requestedAt)),
            if (p.decidedAt != null) ('Envoyé le', mmDateTime(p.decidedAt!)),
            if (p.reference != null) ('Référence', p.reference!),
          ])
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(vertical: 8),
              decoration: pw.BoxDecoration(
                border: pw.Border(top: pw.BorderSide(color: line)),
              ),
              child: pw.Row(
                children: [
                  pw.Expanded(
                    child: pw.Text(l, style: pw.TextStyle(color: muted)),
                  ),
                  pw.Text(v, style: pw.TextStyle(font: kit.semi)),
                ],
              ),
            ),
          pw.Spacer(),
          pw.Text(
            'Document édité le ${mmDateTime(now ?? DateTime.now())} par BurkiBuy.',
            style: pw.TextStyle(fontSize: 9, color: muted),
          ),
        ],
      ),
    ),
  );
  return doc.save();
}

Future<void> sharePayoutReceipt(SellerPayout p, {required String shop}) async => shareBytes(
  await buildPayoutReceipt(p, shop: shop),
  'burkibuy-retrait-${p.number}.pdf',
  pdfMime,
  subject: 'Retrait ${p.number}',
);

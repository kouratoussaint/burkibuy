import 'dart:ui' as ui;

import 'package:barcode/barcode.dart' as bc;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../../../../design_system/components/mm_banner.dart';
import '../../../../design_system/components/mm_tabs.dart';
import '../../../../design_system/components/mm_toast.dart';
import '../../../../design_system/components/mm_v2.dart' show mmErrorMessage;
import '../../../../design_system/tokens.g.dart';
import '../../../banners/banner_design.dart' show DanfaniBand;
import '../../../exports/export_document.dart' show PdfKit, pdfMime, shareBytes;
import '../../shop_options.dart';
import '../../shops.dart';
import 'option_parts.dart';

const _dark = Color(0xFF14361A);

/// Carrés noirs du QR code, dans un carré de côté 1.
List<Rect> qrRects(String data) => [
  for (final e in bc.Barcode.qrCode(
    errorCorrectLevel: bc.BarcodeQRCorrectionLevel.medium,
  ).make(data, width: 1, height: 1))
    if (e is bc.BarcodeBar && e.black) Rect.fromLTWH(e.left, e.top, e.width, e.height),
];

class QrPainter extends CustomPainter {
  QrPainter(String data) : rects = qrRects(data);

  final List<Rect> rects;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = _dark
      ..isAntiAlias = false;
    for (final r in rects) {
      canvas.drawRect(
        Rect.fromLTRB(r.left * size.width, r.top * size.height, r.right * size.width, r.bottom * size.height),
        p,
      );
    }
  }

  @override
  bool shouldRepaint(QrPainter old) => false;
}

/// QR code seul, en PNG, avec sa marge blanche.
Future<Uint8List> qrPng(String data, {int side = 1200}) async {
  final rec = ui.PictureRecorder();
  final canvas = Canvas(rec)..drawColor(Colors.white, BlendMode.src);
  final m = side * .08;
  canvas.translate(m, m);
  QrPainter(data).paint(canvas, Size.square(side - 2 * m));
  final img = await rec.endRecording().toImage(side, side);
  return (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
}

/// Affiche A4 à imprimer : nom de la boutique, bande tissée, QR code et lien.
Future<Uint8List> posterPdf(String shop, String link) async {
  final kit = await PdfKit.load();
  final doc = pw.Document(theme: kit.theme);
  final green = PdfColor.fromHex('#14361A'), yellow = PdfColor.fromHex('#FFE14D');
  final threads = [
    (6.0, yellow),
    (3.0, green),
    (3.0, PdfColors.white),
    (3.0, PdfColor.fromHex('#B91C1C')),
    (5.0, green),
  ];
  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: pw.EdgeInsets.zero,
      build: (_) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          pw.Container(
            color: green,
            padding: const pw.EdgeInsets.fromLTRB(40, 70, 40, 60),
            child: pw.Column(
              children: [
                pw.Text(
                  shop,
                  textAlign: pw.TextAlign.center,
                  style: pw.TextStyle(font: kit.title, fontSize: 52, color: yellow),
                ),
                pw.SizedBox(height: 8),
                pw.Text('est sur BurkiBuy', style: const pw.TextStyle(fontSize: 26, color: PdfColors.white)),
              ],
            ),
          ),
          pw.SizedBox(
            height: 18,
            child: pw.Row(
              children: [
                for (var i = 0; i < 160; i++)
                  pw.Container(width: threads[i % 5].$1 * 1.6, height: 18, color: threads[i % 5].$2),
              ],
            ),
          ),
          pw.Expanded(
            child: pw.Column(
              mainAxisAlignment: pw.MainAxisAlignment.center,
              children: [
                pw.BarcodeWidget(
                  barcode: pw.Barcode.qrCode(errorCorrectLevel: pw.BarcodeQRCorrectionLevel.medium),
                  data: link,
                  width: 300,
                  height: 300,
                  color: green,
                ),
                pw.SizedBox(height: 34),
                pw.Text('Scannez et commandez', style: pw.TextStyle(font: kit.title, fontSize: 32)),
                pw.SizedBox(height: 10),
                pw.Text(link.replaceFirst('https://', ''), style: const pw.TextStyle(fontSize: 20)),
              ],
            ),
          ),
          pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 34),
            child: pw.Text(
              'Achetez et vendez en toute sérénité.',
              textAlign: pw.TextAlign.center,
              style: const pw.TextStyle(fontSize: 14),
            ),
          ),
        ],
      ),
    ),
  );
  return doc.save();
}

/// Partager : lien, affiche et QR code (maquette L4-13).
class ShopSharePage extends ConsumerWidget {
  const ShopSharePage({super.key});

  static const route = '/ma-boutique/partager';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shop = ref.watch(myShopProvider).value;
    Future<void> send(Future<void> Function() action) async {
      try {
        await action();
      } catch (e) {
        if (context.mounted) MmToast.show(context, mmErrorMessage(e, 'Partage impossible.'), kind: MmBannerKind.error);
      }
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Partager ma boutique')),
      body: OptionBody(
        value: ref.watch(shopShareProvider),
        retry: () => ref.invalidate(shopShareProvider),
        builder: (s) {
          final link = shopShortLink(s.slug);
          final shown = link.replaceFirst('https://', '');
          final name = shop?.name ?? '';
          return MmTabList(
            children: [
              MmPanel(
                children: [
                  Row(
                    spacing: 8,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Votre lien', style: TextStyle(fontWeight: FontWeight.w700)),
                            Text(
                              shown,
                              style: const TextStyle(color: MmColors.primary, fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                      ),
                      IconButton.outlined(
                        key: const ValueKey('share-copy'),
                        tooltip: 'Copier le lien',
                        icon: const Icon(Icons.copy, size: 20),
                        onPressed: () async {
                          await Clipboard.setData(ClipboardData(text: link));
                          if (context.mounted) MmToast.show(context, 'Lien copié.', kind: MmBannerKind.success);
                        },
                      ),
                      IconButton.outlined(
                        key: const ValueKey('share-send'),
                        tooltip: 'Partager',
                        icon: const Icon(Icons.share_outlined, size: 20),
                        onPressed: () => send(
                          () => SharePlus.instance.share(
                            ShareParams(text: 'Découvrez la boutique $name sur BurkiBuy : $link', subject: name),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: const Color(0xFFE2EFE3),
                  borderRadius: BorderRadius.circular(MmRadius.lg),
                ),
                child: Center(
                  child: _Poster(name: name, link: link, shown: shown),
                ),
              ),
              Row(
                spacing: 10,
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const ValueKey('share-poster'),
                      icon: const Icon(Icons.file_download_outlined, size: 20),
                      label: const Text('Affiche A4'),
                      onPressed: () => send(
                        () async => shareBytes(
                          await posterPdf(name, link),
                          'affiche-${s.slug}.pdf',
                          pdfMime,
                          subject: 'Affiche $name',
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const ValueKey('share-qr'),
                      icon: const Icon(Icons.file_download_outlined, size: 20),
                      label: const Text('QR code seul'),
                      onPressed: () => send(
                        () async =>
                            shareBytes(await qrPng(link), 'qr-${s.slug}.png', 'image/png', subject: 'QR code $name'),
                      ),
                    ),
                  ),
                ],
              ),
              MmPanel(
                title: 'Visites par votre lien',
                children: [
                  const SizedBox(height: 6),
                  MmFigures([
                    (label: 'en 7 jours', value: '${s.week}'),
                    (label: 'en 30 jours', value: '${s.month}'),
                    (label: 'commandes', value: '${s.orders}'),
                  ]),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Poster extends StatelessWidget {
  const _Poster({required this.name, required this.link, required this.shown});

  final String name;
  final String link;
  final String shown;

  @override
  Widget build(BuildContext context) => Container(
    width: 230,
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: MmColors.border),
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: double.infinity,
          color: _dark,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
          child: Column(
            children: [
              Text(
                name,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontFamily: MmFonts.heading,
                  fontSize: 21,
                  fontWeight: FontWeight.w700,
                  color: MmColors.brandYellow,
                ),
              ),
              const Text('est sur BurkiBuy', style: TextStyle(color: Colors.white)),
            ],
          ),
        ),
        const CustomPaint(size: Size(230, 8), painter: DanfaniBand()),
        Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            children: [
              Semantics(
                image: true,
                label: 'QR code de la boutique',
                child: CustomPaint(size: const Size.square(130), painter: QrPainter(link)),
              ),
              const SizedBox(height: 10),
              const Text('Scannez et commandez', style: TextStyle(fontWeight: FontWeight.w700)),
              Text(
                shown,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12.5, color: MmColors.inkMuted),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

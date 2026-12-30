import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../design_system/components/mm_banner.dart';
import '../../design_system/components/mm_toast.dart';
import '../../design_system/tokens.g.dart';
import '../orders/presentation/payments_widgets.dart' show paymentsRepositoryProvider;
import 'export_document.dart';
import 'receipt_pdf.dart';

Future<void> _export<T>(BuildContext context, Future<ExportSpec<T>> Function() load, {required bool pdf}) async {
  try {
    final spec = await load();
    if (spec.rows.isEmpty) {
      if (context.mounted) MmToast.show(context, 'Rien à exporter.', kind: MmBannerKind.info);
      return;
    }
    if (pdf) {
      await shareBytes(await buildTablePdf(spec), '${spec.filename}.pdf', pdfMime, subject: spec.title);
    } else {
      await shareBytes(buildXlsx(spec), '${spec.filename}.xlsx', xlsxMime, subject: spec.title);
    }
  } catch (e) {
    if (context.mounted) MmToast.show(context, 'Export impossible : $e', kind: MmBannerKind.error);
  }
}

/// Choix du format, pour toute une liste ou pour une sélection (lot 2).
Future<void> showExportSheet<T>(BuildContext context, Future<ExportSpec<T>> Function() load) =>
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(MmSpace.s4, 0, MmSpace.s4, MmSpace.s2),
              child: Text('Exporter la liste', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            ),
            ListTile(
              key: const ValueKey('export-xlsx'),
              leading: const Icon(Icons.table_chart_outlined, color: MmColors.successInk),
              title: const Text('Excel (.xlsx)'),
              subtitle: const Text('À ouvrir dans Excel, Google Sheets ou WPS'),
              onTap: () {
                Navigator.pop(sheet);
                _export(context, load, pdf: false);
              },
            ),
            ListTile(
              key: const ValueKey('export-pdf'),
              leading: const Icon(Icons.picture_as_pdf_outlined, color: MmColors.error),
              title: const Text('PDF'),
              subtitle: const Text('À imprimer ou à envoyer'),
              onTap: () {
                Navigator.pop(sheet);
                _export(context, load, pdf: true);
              },
            ),
          ],
        ),
      ),
    );

/// Copie en colonnes, à coller dans un message ou un tableur.
Future<void> copyRows<T>(BuildContext context, ExportSpec<T> spec) async {
  String cell(Object? v) => '${v ?? ''}'.replaceAll(RegExp(r'[\t\n]+'), ' ');
  await Clipboard.setData(
    ClipboardData(
      text: [
        spec.columns.map((c) => c.header).join('\t'),
        for (final r in spec.rows) spec.columns.map((c) => cell(c.value(r))).join('\t'),
      ].join('\n'),
    ),
  );
  if (context.mounted) MmToast.show(context, 'Copié.', kind: MmBannerKind.success);
}

/// Bouton « Exporter » de la barre d'une liste de la console : Excel (.xlsx) ou PDF, puis partage.
/// `load` fournit toutes les lignes au moment de l'export.
class ExportAction<T> extends StatelessWidget {
  const ExportAction({super.key, required this.load});

  final Future<ExportSpec<T>> Function() load;

  @override
  Widget build(BuildContext context) => IconButton(
    key: const ValueKey('export-action'),
    tooltip: 'Exporter',
    icon: const Icon(Icons.ios_share),
    onPressed: () => showExportSheet(context, load),
  );
}

/// « Reçu PDF » d'un encaissement : télécharge le contenu (client ou équipe), fabrique le PDF, le partage.
class ReceiptPdfButton extends ConsumerStatefulWidget {
  const ReceiptPdfButton({super.key, required this.paymentId, required this.receiptNumber});

  final String paymentId;
  final String receiptNumber;

  @override
  ConsumerState<ReceiptPdfButton> createState() => _ReceiptPdfButtonState();
}

class _ReceiptPdfButtonState extends ConsumerState<ReceiptPdfButton> {
  bool _busy = false;

  Future<void> _open() async {
    setState(() => _busy = true);
    try {
      final json = await ref.read(paymentsRepositoryProvider).receipt(widget.paymentId);
      final bytes = await buildReceiptPdf(Receipt.fromJson(json));
      await shareBytes(bytes, 'recu-${widget.receiptNumber}.pdf', pdfMime, subject: 'Reçu ${widget.receiptNumber}');
    } catch (e) {
      if (mounted) MmToast.show(context, 'Reçu indisponible : $e', kind: MmBannerKind.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => TextButton.icon(
    key: ValueKey('receipt-pdf-${widget.receiptNumber}'),
    onPressed: _busy ? null : _open,
    icon: _busy
        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
        : const Icon(Icons.picture_as_pdf_outlined, size: 18),
    label: const Text('Reçu PDF'),
  );
}

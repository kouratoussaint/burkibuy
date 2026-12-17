import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';

import '../../../../core/supabase/providers.dart';
import '../../../../design_system/components/mm_banner.dart';
import '../../../../design_system/components/mm_button.dart';
import '../../../../design_system/components/mm_tile.dart';
import '../../../../design_system/components/mm_toast.dart';
import '../../../../design_system/components/mm_v2.dart';
import '../../../../design_system/tokens.g.dart';
import '../../../catalog/data/catalog_repository.dart';
import '../../../exports/export_document.dart';
import '../../data/print_docs.dart';
import 'admin_orders_page.dart' show adminOrdersProvider;

/// Actions du téléphone sur le PDF (remplaçables dans les tests) : imprimer (service d'impression Android),
/// partager (WhatsApp, e-mail, ordinateur), et aperçu des pages en images.
typedef PrintActions = ({
  Future<void> Function(Uint8List bytes, String name) print,
  Future<void> Function(Uint8List bytes, String name) share,
  Stream<Uint8List> Function(Uint8List bytes) pages,
});

final printActionsProvider = Provider<PrintActions>(
  (ref) => (
    print: (bytes, name) => Printing.layoutPdf(onLayout: (_) async => bytes, name: name),
    share: (bytes, name) => shareBytes(bytes, '$name.pdf', pdfMime, subject: name),
    pages: (bytes) => Printing.raster(bytes, dpi: 70).asyncMap((p) => p.toPng()),
  ),
);

/// Choix du document pour une commande (maquette P2C-M-Commande) : bon, étiquette ou les deux.
Future<void> showPrintSheet(BuildContext context, {required String orderId, required String number}) async {
  final kind = await showModalBottomSheet<PrintKind>(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Imprimer $number',
              style: const TextStyle(fontFamily: MmFonts.heading, fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const Text(
              'PDF A4 : imprimez-le ou partagez-le (WhatsApp, e-mail, ordinateur de la boutique).',
              style: TextStyle(fontSize: 12.5, color: MmColors.inkMuted),
            ),
            const SizedBox(height: 8),
            for (final (k, icon, sub) in [
              (PrintKind.slips, Icons.description_outlined, 'Demi-page A4'),
              (PrintKind.labels, Icons.local_offer_outlined, 'Quart de page A4'),
              (PrintKind.both, Icons.print_outlined, 'Bon puis étiquette'),
            ])
              ListTile(
                key: ValueKey('print-${k.name}'),
                contentPadding: EdgeInsets.zero,
                leading: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: MmColors.iconTint, borderRadius: BorderRadius.circular(12)),
                  child: Icon(icon, color: MmColors.ink),
                ),
                title: Text(k.label, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(sub),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.pop(c, k),
              ),
          ],
        ),
      ),
    ),
  );
  if (kind != null && context.mounted) {
    await context.push(AdminPrintPage.route, extra: (ids: <String>[orderId], kind: kind));
  }
}

/// Aperçu du PDF (maquette P2C-M-Apercu) : pages, options, « Partager » et « Imprimer ». `ids` null : toutes les
/// commandes à préparer (étape « Confirmée »).
class AdminPrintPage extends ConsumerStatefulWidget {
  const AdminPrintPage({super.key, required this.ids, required this.kind});

  static const route = '/admin/impression';

  final List<String>? ids;
  final PrintKind kind;

  @override
  ConsumerState<AdminPrintPage> createState() => _AdminPrintPageState();
}

class _AdminPrintPageState extends ConsumerState<AdminPrintPage> {
  bool _notes = true;
  bool _prepare = false;
  bool _busy = false;
  List<String>? _ids;
  List<PrintOrder>? _orders;
  Uint8List? _pdf;
  List<Uint8List> _pages = const [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _error = null;
      _pdf = null;
      _pages = const [];
    });
    try {
      final repo = ref.read(printRepositoryProvider);
      final ids = _ids ??= widget.ids ?? await repo.toPrepare();
      if (ids.isEmpty) {
        setState(() => _error = 'Aucune commande à préparer pour l’instant.');
        return;
      }
      final orders = await repo.orders(ids, teamNotes: _notes);
      final pdf = await buildPrintPdf(orders, widget.kind);
      if (!mounted) return;
      setState(() {
        _orders = orders;
        _pdf = pdf;
      });
      final pages = <Uint8List>[];
      await for (final p in ref.read(printActionsProvider).pages(pdf)) {
        pages.add(p);
        if (mounted) setState(() => _pages = List.of(pages));
      }
    } on CatalogFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted && _pdf == null) setState(() => _error = 'PDF impossible : $e');
    }
  }

  Future<void> _act({required bool print}) async {
    final pdf = _pdf;
    final orders = _orders;
    if (pdf == null || orders == null) return;
    setState(() => _busy = true);
    try {
      final name = printFileName(widget.kind, orders);
      final actions = ref.read(printActionsProvider);
      await (print ? actions.print(pdf, name) : actions.share(pdf, name));
      if (_prepare && (ref.read(myPermissionsProvider).value?.contains('orders.manage') ?? false)) {
        final n = await ref.read(printRepositoryProvider).markPreparing(_ids!);
        ref.invalidate(adminOrdersProvider);
        if (mounted && n > 0) {
          MmToast.show(
            context,
            '$n commande${n > 1 ? 's' : ''} passée${n > 1 ? 's' : ''} à « En préparation ».',
            kind: MmBannerKind.success,
          );
        }
        _prepare = false;
      }
    } catch (e) {
      if (mounted) MmToast.show(context, mmErrorMessage(e, 'Action impossible.'), kind: MmBannerKind.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canManage = ref.watch(myPermissionsProvider).value?.contains('orders.manage') ?? false;
    final orders = _orders;
    final layout = orders == null ? null : printLayout(orders, widget.kind);
    final pageCount = layout == null ? 0 : layout.slips.length + layout.labels.length;
    final title = switch (widget.kind) {
      PrintKind.slips => 'Bons de préparation',
      PrintKind.labels => 'Étiquettes de livraison',
      PrintKind.both => 'Bons et étiquettes',
    };
    return Scaffold(
      backgroundColor: MmColors.background,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title),
            if (orders != null)
              Text(
                '${orders.length} commande${orders.length > 1 ? 's' : ''} · $pageCount page${pageCount > 1 ? 's' : ''} A4',
                style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
              ),
          ],
        ),
      ),
      bottomNavigationBar: MmActionBar(
        children: [
          Row(
            children: [
              Expanded(
                child: MmButton(
                  key: const ValueKey('print-share'),
                  label: 'Partager',
                  variant: MmButtonVariant.secondary,
                  onPressed: _pdf == null || _busy ? null : () => _act(print: false),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: MmButton(
                  key: const ValueKey('print-print'),
                  label: 'Imprimer',
                  loading: _busy,
                  onPressed: _pdf == null || _busy ? null : () => _act(print: true),
                ),
              ),
            ],
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(16),
              child: MmBanner(kind: MmBannerKind.info, message: _error!),
            )
          else
            Container(
              height: 440,
              color: const Color(0xFFE5E7EB),
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: _pages.isEmpty
                  ? Center(
                      child: _pdf == null
                          ? const CircularProgressIndicator(color: MmColors.primary)
                          : const Icon(Icons.picture_as_pdf_outlined, size: 64, color: MmColors.inkMuted),
                    )
                  : PageView(
                      key: const ValueKey('print-pages'),
                      children: [
                        for (final p in _pages)
                          Center(
                            child: Container(
                              decoration: const BoxDecoration(
                                boxShadow: [BoxShadow(color: Color(0x33000000), blurRadius: 12)],
                              ),
                              child: Image.memory(p, fit: BoxFit.contain),
                            ),
                          ),
                      ],
                    ),
            ),
          if (pageCount > 1)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '$pageCount pages · glissez pour la suivante',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12.5, color: MmColors.inkMuted),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
            child: Material(
              color: MmColors.tile,
              borderRadius: BorderRadius.circular(14),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  SwitchListTile(
                    key: const ValueKey('print-notes'),
                    value: _notes,
                    title: const Text('Ajouter les notes de l’équipe'),
                    onChanged: (v) {
                      setState(() => _notes = v);
                      _load();
                    },
                  ),
                  if (canManage)
                    SwitchListTile(
                      key: const ValueKey('print-prepare'),
                      value: _prepare,
                      title: const Text('Passer à « En préparation »'),
                      subtitle: const Text('Commandes « Confirmée », après l’impression ou le partage'),
                      onChanged: (v) => setState(() => _prepare = v),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Feuille « Imprimer » d'une sélection ou de toutes les commandes à préparer (maquette P2C-M-Selection).
Future<void> showBulkPrintSheet(BuildContext context, {required List<String>? ids}) async {
  final kind = await showModalBottomSheet<PrintKind>(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            ids == null
                ? 'Imprimer les commandes à préparer'
                : 'Imprimer ${ids.length} commande${ids.length > 1 ? 's' : ''}',
            style: const TextStyle(fontFamily: MmFonts.heading, fontSize: 17, fontWeight: FontWeight.w700),
          ),
          for (final (k, sub) in [
            (PrintKind.slips, '2 bons par page A4'),
            (PrintKind.labels, '4 étiquettes par page A4'),
            (PrintKind.both, 'Bons puis étiquettes'),
          ])
            ListTile(
              key: ValueKey('bulk-print-${k.name}'),
              title: Text(
                k == PrintKind.slips
                    ? 'Bons de préparation'
                    : k == PrintKind.labels
                    ? 'Étiquettes de livraison'
                    : 'Les deux',
              ),
              subtitle: Text(sub),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.pop(c, k),
            ),
        ],
      ),
    ),
  );
  if (kind != null && context.mounted) {
    await context.push(AdminPrintPage.route, extra: (ids: ids, kind: kind));
  }
}

import '../../admin/presentation/peek.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_pinned_search.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../../design_system/tokens.g.dart';
import '../../catalog/data/catalog_repository.dart';
import '../../orders/presentation/admin/console_v3_widgets.dart' show InitialsAvatar;
import '../../orders/presentation/order_detail_page.dart' show externalLinkLauncherProvider;
import '../../stats/data/stats.dart' show fcfaOr;
import '../data/purchases_repository.dart';

String _dm(DateTime d) {
  final l = d.toLocal();
  return '${l.day.toString().padLeft(2, '0')}/${l.month.toString().padLeft(2, '0')}';
}

/// Console › Fournisseurs (P2-B, C10) : liste, ajout ; permission « Stock ».
class AdminSuppliersPage extends ConsumerStatefulWidget {
  const AdminSuppliersPage({super.key});

  static const route = '/admin/fournisseurs';

  @override
  ConsumerState<AdminSuppliersPage> createState() => _AdminSuppliersPageState();
}

class _AdminSuppliersPageState extends ConsumerState<AdminSuppliersPage> {
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    if (!perms.contains('stock.read')) {
      return Scaffold(
        appBar: AppBar(title: const Text('Fournisseurs')),
        body: const Padding(
          padding: EdgeInsets.all(MmSizes.pageGutter),
          child: MmBanner(kind: MmBannerKind.info, message: 'Cette page demande la permission « Stock ».'),
        ),
      );
    }
    final list = ref.watch(suppliersProvider(_search));
    return Scaffold(
      backgroundColor: MmColors.background,
      appBar: AppBar(title: const Text('Fournisseurs')),
      floatingActionButton: (list.value?.canManage ?? false)
          ? FloatingActionButton.extended(
              key: const ValueKey('supplier-add'),
              backgroundColor: MmColors.primary,
              foregroundColor: MmColors.onPrimary,
              onPressed: () => showSupplierSheet(context, ref),
              icon: const Icon(Icons.add),
              label: const Text('Nouveau fournisseur'),
            )
          : null,
      body: MmPinnedSearch(
        search: TextField(
          decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Rechercher un fournisseur'),
          onChanged: (v) => setState(() => _search = v),
        ),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 96),
          children: [
            switch (list) {
              AsyncError(:final error) => MmBanner(
                kind: MmBannerKind.error,
                message: error is CatalogFailure ? error.message : 'Chargement impossible.',
              ),
              AsyncData(:final value) when value.items.isEmpty => const MmEmptyState(
                icon: Icons.local_shipping_outlined,
                title: 'Aucun fournisseur.',
                message: 'Ajoutez-en un ici ou à la prochaine réception.',
              ),
              AsyncData(:final value) => Column(
                children: [
                  for (final s in value.items)
                    Card(
                      key: ValueKey('supplier-${s.id}'),
                      margin: const EdgeInsets.only(bottom: 8),
                      color: MmColors.tile,
                      elevation: 0,
                      child: ListTile(
                        leading: InitialsAvatar(name: s.name, size: 38),
                        title: Text(s.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text(
                          [
                            s.city,
                            '${s.receipts} réception${s.receipts > 1 ? 's' : ''}',
                            if (s.lastAt != null) 'dernière le ${_dm(s.lastAt!)}',
                            if (!s.active) 'archivé',
                          ].whereType<String>().join(' · '),
                        ),
                        trailing: s.total == null
                            ? const Icon(Icons.chevron_right)
                            : Text(fcfaOr(s.total), style: const TextStyle(fontWeight: FontWeight.w700)),
                        onTap: () => context.push(AdminSupplierPage.routeFor(s.id)),
                      ),
                    ),
                ],
              ),
              _ => const MmListSkeleton(),
            },
          ],
        ),
      ),
    );
  }
}

/// Fiche fournisseur et historique des achats (maquette P2B-M-Fournisseur).
class AdminSupplierPage extends ConsumerStatefulWidget {
  const AdminSupplierPage({super.key, required this.supplierId});

  final String supplierId;

  static const route = '/admin/fournisseurs/:id';
  static String routeFor(String id) => '/admin/fournisseurs/$id';

  @override
  ConsumerState<AdminSupplierPage> createState() => _AdminSupplierPageState();
}

class _AdminSupplierPageState extends ConsumerState<AdminSupplierPage> {
  int _months = 3;

  @override
  Widget build(BuildContext context) {
    final suppliers = ref.watch(suppliersProvider('')).value;
    final s = suppliers?.items.where((x) => x.id == widget.supplierId).firstOrNull;
    final history = ref.watch(
      supplierPurchasesProvider((supplierId: widget.supplierId, productId: null, months: _months)),
    );
    final open = ref.read(externalLinkLauncherProvider);
    final wa = s?.phone?.replaceAll(RegExp(r'[^\d]'), '');
    return Scaffold(
      backgroundColor: MmColors.background,
      appBar: AppBar(
        title: const Text('Fournisseur'),
        actions: [
          if (s != null && (suppliers?.canManage ?? false))
            IconButton(
              tooltip: 'Modifier',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => showSupplierSheet(context, ref, supplier: s),
            ),
        ],
      ),
      body: s == null
          ? const MmListSkeleton()
          : ListView(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 24),
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(color: MmColors.tile, borderRadius: BorderRadius.circular(14)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          InitialsAvatar(name: s.name, size: 48),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  s.name,
                                  style: const TextStyle(
                                    fontFamily: MmFonts.heading,
                                    fontSize: 17,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  [s.phone, s.city].whereType<String>().join(' · '),
                                  style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (s.note != null) ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: MmColors.background,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(s.note!, style: const TextStyle(fontSize: 13.5)),
                        ),
                      ],
                      if (wa != null && wa.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: MmButton(
                                label: 'Appeler',
                                variant: MmButtonVariant.secondary,
                                onPressed: () => open(Uri(scheme: 'tel', path: s.phone)),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: MmButton(label: 'WhatsApp', onPressed: () => open(Uri.https('wa.me', '/$wa'))),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final (m, l) in [(3, '3 derniers mois'), (12, '12 mois'), (0, 'Tout')])
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: Text(l),
                            selected: _months == m,
                            onSelected: (_) => setState(() => _months = m),
                          ),
                        ),
                    ],
                  ),
                ),
                switch (history) {
                  AsyncError(:final error) => MmBanner(
                    kind: MmBannerKind.error,
                    message: error is CatalogFailure ? error.message : 'Chargement impossible.',
                  ),
                  AsyncData(:final value) => _History(p: value),
                  _ => const MmListSkeleton(rows: 3),
                },
              ],
            ),
    );
  }
}

class _History extends StatelessWidget {
  const _History({required this.p});

  final Purchases p;

  @override
  Widget build(BuildContext context) {
    Widget kpi(String l, String v) => Expanded(
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(color: MmColors.tile, borderRadius: BorderRadius.circular(14)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l, style: const TextStyle(fontSize: 12, color: MmColors.inkMuted)),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                v,
                style: const TextStyle(fontFamily: MmFonts.heading, fontSize: 18, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        Row(
          children: [
            if (p.canFinance) ...[kpi('Acheté', fcfaOr(p.total)), const SizedBox(width: 8)],
            kpi('Pièces reçues', '${p.pieces}'),
          ],
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(color: MmColors.tile, borderRadius: BorderRadius.circular(14)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Historique des achats', style: TextStyle(fontWeight: FontWeight.w700)),
              if (p.items.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text('Aucune réception sur la période.', style: TextStyle(color: MmColors.inkMuted)),
                ),
              for (final r in p.items)
                Container(
                  key: ValueKey('purchase-${r.id}'),
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: const BoxDecoration(
                    border: Border(top: BorderSide(color: MmColors.background)),
                  ),
                  child: PeekScope(
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              PeekName(
                                r.productName,
                                type: PeekType.product,
                                id: r.productId,
                                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                              ),
                              Text(
                                [
                                  _dm(r.at),
                                  r.unitCost == null ? '${r.quantity} pièces' : '${r.quantity} × ${fcfaOr(r.unitCost)}',
                                  ?r.invoiceRef,
                                ].join(' · '),
                                style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
                              ),
                            ],
                          ),
                        ),
                        if (r.total != null) Text(fcfaOr(r.total), style: const TextStyle(fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ),
                ),
              if (p.canFinance && p.items.isNotEmpty)
                Container(
                  padding: const EdgeInsets.only(top: 8),
                  decoration: const BoxDecoration(
                    border: Border(top: BorderSide(color: MmColors.border, width: 2)),
                  ),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text('Total', style: TextStyle(color: MmColors.inkMuted)),
                      ),
                      Text(fcfaOr(p.total), style: const TextStyle(fontWeight: FontWeight.w700)),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Ajout ou modification d'un fournisseur.
Future<void> showSupplierSheet(BuildContext context, WidgetRef ref, {Supplier? supplier}) async {
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _SupplierSheet(supplier: supplier),
  );
  if (saved ?? false) ref.invalidate(suppliersProvider);
}

class _SupplierSheet extends ConsumerStatefulWidget {
  const _SupplierSheet({this.supplier});

  final Supplier? supplier;

  @override
  ConsumerState<_SupplierSheet> createState() => _SupplierSheetState();
}

class _SupplierSheetState extends ConsumerState<_SupplierSheet> {
  late final _name = TextEditingController(text: widget.supplier?.name ?? '');
  late final _phone = TextEditingController(text: widget.supplier?.phone ?? '');
  late final _city = TextEditingController(text: widget.supplier?.city ?? '');
  late final _note = TextEditingController(text: widget.supplier?.note ?? '');
  late bool _active = widget.supplier?.active ?? true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_name, _phone, _city, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    String? clean(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
    try {
      await ref
          .read(purchasesRepositoryProvider)
          .saveSupplier(
            id: widget.supplier?.id,
            name: _name.text.trim(),
            phone: clean(_phone),
            city: clean(_city),
            note: clean(_note),
            active: _active,
          );
      if (mounted) {
        MmToast.show(context, 'Fournisseur enregistré.', kind: MmBannerKind.success);
        Navigator.pop(context, true);
      }
    } on CatalogFailure catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.supplier == null ? 'Nouveau fournisseur' : 'Modifier le fournisseur',
            style: const TextStyle(fontFamily: MmFonts.heading, fontSize: 18, fontWeight: FontWeight.w700),
          ),
          if (_error != null) MmBanner(kind: MmBannerKind.error, message: _error!),
          TextField(
            key: const ValueKey('supplier-name'),
            controller: _name,
            maxLength: 80,
            autofocus: true,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(labelText: 'Nom'),
          ),
          TextField(
            controller: _phone,
            maxLength: 30,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(labelText: 'Téléphone ou WhatsApp'),
          ),
          TextField(
            controller: _city,
            maxLength: 60,
            decoration: const InputDecoration(labelText: 'Ville'),
          ),
          TextField(
            controller: _note,
            maxLength: 500,
            minLines: 5,
            maxLines: 8,
            decoration: const InputDecoration(labelText: 'Note'),
          ),
          if (widget.supplier != null)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: !_active,
              onChanged: (v) => setState(() => _active = !v),
              title: const Text('Archiver'),
              subtitle: const Text('N’est plus proposé à la réception'),
            ),
          const SizedBox(height: 8),
          MmButton(
            key: const ValueKey('supplier-save'),
            label: 'Enregistrer',
            loading: _busy,
            onPressed: _busy || _name.text.trim().isEmpty ? null : _save,
          ),
        ],
      ),
    ),
  );
}

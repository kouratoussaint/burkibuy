import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/supabase/providers.dart';
import '../../../../design_system/components/mm_banner.dart';
import '../../../../design_system/components/mm_button.dart';
import '../../../../design_system/components/mm_tile.dart';
import '../../../../design_system/components/mm_toast.dart';
import '../../../../design_system/tokens.g.dart';
import '../../../catalog/data/catalog_repository.dart';
import '../../../pricing/data/pricing_repository.dart' show fcfa;
import '../../data/admin_orders_repository.dart';
import '../order_detail_page.dart' show externalLinkLauncherProvider;
import '../../../admin/presentation/peek_panels.dart';
import '../payments_widgets.dart';
import 'admin_orders_page.dart';
import '../../../admin/data/console_repository.dart';
import '../../../../design_system/components/mm_v2.dart';
import '../../../exports/export_document.dart';
import '../../../exports/export_widgets.dart';
import '../../../places/place.dart';
import '../../../places/place_widgets.dart';

final deliveriesProvider = FutureProvider.autoDispose.family<List<DeliveryRow>, bool>(
  (ref, all) => ref.watch(adminOrdersRepositoryProvider).deliveries(all: all),
);
final couriersProvider = FutureProvider.autoDispose<List<Courier>>(
  (ref) => ref.watch(adminOrdersRepositoryProvider).couriers(),
);

String _day(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

/// Libellé du bouton d'une étape de livraison.
String deliveryActionLabel(String to) => switch (to) {
  'out_for_delivery' => 'Partir en livraison',
  'delivered' => 'Livrée',
  'delivery_failed' => 'Échec de livraison',
  'returned' => 'Retour à la boutique',
  _ => staffStatusLabel(to),
};

/// Administration → Livraisons (lot 8.2) : les livraisons du livreur connecté ou, pour un responsable, toutes,
/// avec l'affectation du livreur et de la date prévue.
class AdminDeliveriesPage extends ConsumerStatefulWidget {
  const AdminDeliveriesPage({super.key});

  static const route = '/admin/livraisons';

  @override
  ConsumerState<AdminDeliveriesPage> createState() => _AdminDeliveriesPageState();
}

class _AdminDeliveriesPageState extends ConsumerState<AdminDeliveriesPage> {
  bool _all = false;
  bool _busy = false;

  Future<void> _run(Future<void> Function() action, String done) async {
    setState(() => _busy = true);
    try {
      await action();
      ref.invalidate(deliveriesProvider);
      if (mounted) MmToast.show(context, done, kind: MmBannerKind.success);
    } on CatalogFailure catch (e) {
      if (mounted) MmToast.show(context, e.message, kind: MmBannerKind.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _transition(DeliveryRow d, String to) async {
    final repo = ref.read(adminOrdersRepositoryProvider);
    if (to == 'out_for_delivery') {
      return _run(() => repo.transition(d.id, from: d.status, to: to), 'Commande ${d.number} en livraison.');
    }
    final result = await showDialog<(String, DateTime?)>(
      context: context,
      builder: (_) => _OutcomeDialog(to: to),
    );
    if (result == null) return;
    final (comment, newDate) = result;
    await _run(() async {
      await repo.transition(d.id, from: d.status, to: to, comment: comment.isEmpty ? null : comment);
      if (newDate != null) await repo.setDelivery(d.id, courierId: d.courierId, date: newDate);
    }, to == 'delivered' ? 'Commande ${d.number} livrée.' : 'Commande ${d.number} : ${staffStatusLabel(to)}.');
  }

  Future<void> _assign(DeliveryRow d) async {
    final result = await showModalBottomSheet<(String?, DateTime?)>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: MmColors.tile,
      builder: (_) => _AssignSheet(row: d),
    );
    if (result == null) return;
    await _run(
      () => ref.read(adminOrdersRepositoryProvider).setDelivery(d.id, courierId: result.$1, date: result.$2),
      'Livraison de ${d.number} mise à jour.',
    );
  }

  /// Tournée (Q4) : le livreur range ses livraisons dans l'ordre de passage ; l'ordre est gardé sur le serveur.
  Future<void> _orderRoute(List<DeliveryRow> rows) async {
    final ids = await showModalBottomSheet<List<String>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: MmColors.tile,
      builder: (_) => _RouteSheet(rows: rows),
    );
    if (ids == null || !mounted) return;
    try {
      await ref.read(consoleRepositoryProvider).setRouteOrder(ids);
      ref.invalidate(deliveriesProvider);
      if (mounted) MmToast.show(context, 'Tournée enregistrée.', kind: MmBannerKind.success);
    } catch (e) {
      if (mounted) MmToast.show(context, mmErrorMessage(e, 'Enregistrement impossible.'), kind: MmBannerKind.error);
    }
  }

  Future<void> _open(Uri uri) async {
    final ok = await ref.read(externalLinkLauncherProvider)(uri);
    if (!ok && mounted) MmToast.show(context, 'Impossible d’ouvrir l’application.', kind: MmBannerKind.warning);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = text.bodySmall?.copyWith(color: MmColors.inkMuted);
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    final manager = perms.contains('orders.manage');
    if (!manager && !perms.contains('deliveries.manage')) {
      return Scaffold(
        appBar: AppBar(title: const Text('Livraisons')),
        body: const Padding(
          padding: EdgeInsets.all(MmSizes.pageGutter),
          child: MmBanner(kind: MmBannerKind.info, message: 'Cette page demande la permission « Livraisons ».'),
        ),
      );
    }
    final all = _all && manager;
    final list = ref.watch(deliveriesProvider(all));
    return Scaffold(
      appBar: AppBar(
        title: const Text('Livraisons'),
        actions: [
          ExportAction<DeliveryRow>(
            load: () async => ExportSpec(
              title: 'Livraisons',
              filename: exportName('livraisons'),
              totals: true,
              rows: await ref.read(deliveriesProvider(all).future),
              columns: [
                ExportColumn('Commande', (d) => d.number, width: 13),
                ExportColumn('Date prévue', (d) => _d(d.deliveryDate), width: 12),
                ExportColumn('Livreur', (d) => d.courierName ?? 'À confier', width: 18),
                ExportColumn('Client', (d) => d.customerName ?? '', width: 20),
                ExportColumn('Téléphone', (d) => d.contactPhone ?? '', width: 15),
                ExportColumn(
                  'Adresse',
                  (d) => [
                    'city',
                    'district',
                    'landmark',
                  ].map((k) => d.address?[k]).whereType<String>().where((v) => v.isNotEmpty).join(' · '),
                  width: 34,
                ),
                ExportColumn('Articles', (d) => d.articles, width: 9),
                ExportColumn('Montant (FCFA)', (d) => d.totalFcfa, money: true),
                ExportColumn('Reste (FCFA)', (d) => d.balanceFcfa, money: true),
                ExportColumn('Livreur (FCFA)', (d) => d.courierFeeFcfa, money: true),
              ],
            ),
          ),
        ],
      ),
      body: RefreshIndicator(
        color: MmColors.primary,
        onRefresh: () => ref.refresh(deliveriesProvider(all).future),
        child: ListView(
          padding: const EdgeInsets.all(MmSizes.pageGutter),
          children: [
            if (manager) ...[
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('Mes livraisons')),
                  ButtonSegment(value: true, label: Text('Toutes')),
                ],
                selected: {_all},
                onSelectionChanged: (s) => setState(() => _all = s.first),
              ),
              const SizedBox(height: MmSpace.s3),
            ],
            switch (list) {
              AsyncError(:final error) => MmBanner(
                kind: MmBannerKind.error,
                message: error is CatalogFailure ? error.message : 'Chargement impossible.',
              ),
              AsyncData(:final value) when value.isEmpty => const MmTile(children: [Text('Aucune livraison à faire.')]),
              AsyncData(:final value) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!all && value.length > 1)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        key: const ValueKey('route-order'),
                        icon: const Icon(Icons.route_outlined),
                        label: const Text('Ordonner ma tournée'),
                        onPressed: () => _orderRoute(value),
                      ),
                    ),
                  for (final d in value) ...[
                    MmTile(
                      key: ValueKey('delivery-${d.id}'),
                      title: d.number,
                      icon: Icons.local_shipping_outlined,
                      trailing: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(color: MmColors.iconTint, borderRadius: BorderRadius.circular(999)),
                        child: Text(staffStatusLabel(d.status), style: text.labelMedium),
                      ),
                      children: [
                        PeekLinks(
                          key: ValueKey('peek-delivery-${d.id}'),
                          customerName: d.customerName ?? 'Client',
                          orderId: d.id,
                          orderNumber: d.number,
                          trailing: Text(
                            '${d.articles} article${d.articles > 1 ? 's' : ''}',
                            style: text.bodyMedium?.copyWith(color: MmColors.inkMuted),
                          ),
                        ),
                        if (d.address case final a?)
                          Text(
                            [
                              a['city'],
                              a['district'],
                              a['sector'],
                              a['landmark'],
                            ].whereType<String>().where((s) => s.isNotEmpty).join(' · '),
                            style: text.bodyMedium,
                          ),
                        if (!Place.fromJson(d.address).isEmpty) PlaceCard(address: d.address),
                        if (d.contactPhone == null)
                          Text('Compte supprimé : aucun contact.', style: text.bodyMedium)
                        else
                          Row(
                            children: [
                              Expanded(child: Text(d.contactPhone!, style: text.bodyMedium)),
                              IconButton(
                                tooltip: 'Appeler',
                                icon: const Icon(Icons.call_outlined),
                                onPressed: () => _open(Uri(scheme: 'tel', path: d.contactPhone)),
                              ),
                              IconButton(
                                tooltip: 'WhatsApp',
                                icon: const Icon(Icons.chat_outlined),
                                onPressed: () => _open(Uri.https('wa.me', '/${d.contactPhone!.replaceAll('+', '')}')),
                              ),
                            ],
                          ),
                        Text(
                          d.balanceFcfa < d.dueFcfa
                              ? 'Reste à encaisser : ${fcfa(d.balanceFcfa)} sur ${fcfa(d.dueFcfa)}'
                              : 'À encaisser : ${fcfa(d.dueFcfa)}',
                          style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        if (d.courierFeeFcfa > 0)
                          Text(
                            'Livraison pour le livreur, en espèces : ${fcfa(d.courierFeeFcfa)}',
                            style: text.bodyMedium,
                          ),
                        if (d.offeredFcfa > 0)
                          Text(
                            'Livraison offerte : ${fcfa(d.offeredFcfa)} payés au livreur par BurkiBuy. Rien à demander au client.',
                            style: text.bodyMedium,
                          ),
                        Text(
                          [
                            d.deliveryDate == null ? 'Date à fixer' : 'Prévue le ${_day(d.deliveryDate!)}',
                            if (all) d.courierName == null ? 'aucun livreur' : 'livreur : ${d.courierName}',
                          ].join(' · '),
                          style: muted,
                        ),
                        Wrap(
                          spacing: MmSpace.s2,
                          runSpacing: MmSpace.s2,
                          children: [
                            for (final t in d.transitions)
                              OutlinedButton(
                                onPressed: _busy ? null : () => _transition(d, t.to),
                                child: Text(deliveryActionLabel(t.to)),
                              ),
                            if (perms.contains('payments.record') && d.balanceFcfa > 0)
                              FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: MmColors.primary,
                                  foregroundColor: MmColors.onPrimary,
                                ),
                                icon: const Icon(Icons.add_card),
                                label: const Text('Encaisser'),
                                onPressed: _busy
                                    ? null
                                    : () async {
                                        final receipt = await showRecordPaymentSheet(
                                          context,
                                          orderId: d.id,
                                          orderNumber: d.number,
                                          balanceFcfa: d.balanceFcfa,
                                        );
                                        if (receipt == null) return;
                                        ref.invalidate(deliveriesProvider);
                                        if (context.mounted) {
                                          MmToast.show(
                                            context,
                                            'Encaissement enregistré : reçu $receipt.',
                                            kind: MmBannerKind.success,
                                          );
                                        }
                                      },
                              ),
                            if (manager)
                              TextButton.icon(
                                icon: const Icon(Icons.person_pin_circle_outlined),
                                label: const Text('Livreur et date'),
                                onPressed: _busy ? null : () => _assign(d),
                              ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: MmSpace.s3),
                  ],
                ],
              ),
              _ => const Padding(
                padding: EdgeInsets.all(MmSpace.s6),
                child: Center(child: CircularProgressIndicator(color: MmColors.primary)),
              ),
            },
          ],
        ),
      ),
    );
  }
}

/// Note de remise (facultative) ou motif d'échec / de retour (obligatoire), avec nouvelle date facultative.
class _OutcomeDialog extends StatefulWidget {
  const _OutcomeDialog({required this.to});

  final String to;

  @override
  State<_OutcomeDialog> createState() => _OutcomeDialogState();
}

class _OutcomeDialogState extends State<_OutcomeDialog> {
  final _comment = TextEditingController();
  DateTime? _date;

  bool get _failure => widget.to != 'delivered';

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ok = !_failure || _comment.text.trim().isNotEmpty;
    return AlertDialog(
      title: Text(deliveryActionLabel(widget.to)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const ValueKey('outcome-comment'),
            controller: _comment,
            maxLength: 500,
            decoration: InputDecoration(labelText: _failure ? 'Motif' : 'Note (facultatif)'),
            onChanged: (_) => setState(() {}),
          ),
          if (widget.to == 'delivery_failed')
            TextButton.icon(
              icon: const Icon(Icons.event_outlined),
              label: Text(_date == null ? 'Nouvelle date (facultatif)' : 'Nouvelle date : ${_day(_date!)}'),
              onPressed: () async {
                final now = DateTime.now();
                final d = await showDatePicker(
                  context: context,
                  initialDate: now.add(const Duration(days: 1)),
                  firstDate: DateTime(now.year, now.month, now.day),
                  lastDate: now.add(const Duration(days: 90)),
                );
                if (d != null) setState(() => _date = d);
              },
            ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Retour')),
        TextButton(
          onPressed: ok ? () => Navigator.pop(context, (_comment.text.trim(), _date)) : null,
          child: const Text('Valider'),
        ),
      ],
    );
  }
}

/// Choix du livreur et de la date prévue (responsable des commandes).
class _AssignSheet extends ConsumerStatefulWidget {
  const _AssignSheet({required this.row});

  final DeliveryRow row;

  @override
  ConsumerState<_AssignSheet> createState() => _AssignSheetState();
}

class _AssignSheetState extends ConsumerState<_AssignSheet> {
  late String? _courier = widget.row.courierId;
  late DateTime? _date = widget.row.deliveryDate;

  @override
  Widget build(BuildContext context) {
    final couriers = ref.watch(couriersProvider).value ?? const <Courier>[];
    return Padding(
      padding: const EdgeInsets.fromLTRB(MmSizes.pageGutter, 0, MmSizes.pageGutter, MmSpace.s4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Livraison de ${widget.row.number}', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: MmSpace.s3),
          DropdownButtonFormField<String?>(
            initialValue: couriers.any((c) => c.id == _courier) ? _courier : null,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Livreur'),
            items: [
              const DropdownMenuItem(value: null, child: Text('Aucun livreur')),
              for (final c in couriers) DropdownMenuItem(value: c.id, child: Text(c.name)),
            ],
            onChanged: (v) => setState(() => _courier = v),
          ),
          const SizedBox(height: MmSpace.s2),
          OutlinedButton.icon(
            icon: const Icon(Icons.event_outlined),
            label: Text(_date == null ? 'Choisir la date prévue' : 'Prévue le ${_day(_date!)}'),
            onPressed: () async {
              final now = DateTime.now();
              final d = await showDatePicker(
                context: context,
                initialDate: _date ?? now,
                firstDate: DateTime(now.year, now.month, now.day),
                lastDate: now.add(const Duration(days: 90)),
              );
              if (d != null) setState(() => _date = d);
            },
          ),
          const SizedBox(height: MmSpace.s3),
          MmButton(label: 'Enregistrer', onPressed: () => Navigator.pop(context, (_courier, _date))),
        ],
      ),
    );
  }
}

class _RouteSheet extends StatefulWidget {
  const _RouteSheet({required this.rows});

  final List<DeliveryRow> rows;

  @override
  State<_RouteSheet> createState() => _RouteSheetState();
}

class _RouteSheetState extends State<_RouteSheet> {
  late final _rows = [...widget.rows];

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SizedBox(
      height: MediaQuery.sizeOf(context).height * .7,
      child: Column(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              'Faites glisser les livraisons dans l\'ordre de passage.',
              style: TextStyle(color: MmColors.inkMuted),
            ),
          ),
          Expanded(
            child: ReorderableListView(
              onReorderItem: (from, to) => setState(() => _rows.insert(to, _rows.removeAt(from))),
              children: [
                for (var i = 0; i < _rows.length; i++)
                  ListTile(
                    key: ValueKey(_rows[i].id),
                    leading: CircleAvatar(
                      backgroundColor: MmColors.iconTint,
                      child: Text(
                        '${i + 1}',
                        style: const TextStyle(color: MmColors.ink, fontWeight: FontWeight.w700),
                      ),
                    ),
                    title: Text('${_rows[i].number} · ${_rows[i].customerName ?? 'Client'}'),
                    subtitle: Text(
                      [_rows[i].address?['district'], _rows[i].address?['city']].whereType<String>().join(', '),
                    ),
                    trailing: const Icon(Icons.drag_handle),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: FilledButton(
              key: const ValueKey('route-save'),
              style: FilledButton.styleFrom(
                backgroundColor: MmColors.primary,
                foregroundColor: MmColors.onPrimary,
                minimumSize: const Size.fromHeight(48),
              ),
              onPressed: () => Navigator.pop(context, [for (final r in _rows) r.id]),
              child: const Text('Enregistrer la tournée', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          ),
        ],
      ),
    ),
  );
}

String _d(DateTime? d) =>
    d == null ? '' : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

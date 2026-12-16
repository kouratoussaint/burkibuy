import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../design_system/components/mm_v2.dart';
import '../../../../design_system/components/mm_banner.dart';
import '../../../../design_system/components/mm_button.dart';
import '../../../../design_system/components/mm_text_field.dart';
import '../../../../design_system/components/mm_tile.dart';
import '../../../../design_system/components/mm_toast.dart';
import '../../../../design_system/tokens.g.dart';
import '../../data/catalog_repository.dart';
import 'catalog_admin_providers.dart';

/// Section « Stocks » du catalogue admin Android (lot 3.4, règles S1 à S5).
class AdminStockList extends ConsumerStatefulWidget {
  const AdminStockList({super.key, required this.canManage});

  /// Permission stock.manage : entrées, inventaire, seuil. Sinon lecture seule.
  final bool canManage;

  @override
  ConsumerState<AdminStockList> createState() => _AdminStockListState();
}

class _AdminStockListState extends ConsumerState<AdminStockList> {
  final _search = TextEditingController();
  Timer? _debounce;
  String _query = '';
  bool _alertOnly = false;

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  StockFilter get _filter => (search: _query, alertOnly: _alertOnly);

  @override
  Widget build(BuildContext context) {
    final stock = ref.watch(stockOverviewProvider(_filter));
    final text = Theme.of(context).textTheme;
    return RefreshIndicator(
      color: MmColors.primary,
      onRefresh: () => ref.refresh(stockOverviewProvider(_filter).future),
      child: ListView(
        padding: const EdgeInsets.all(MmSizes.pageGutter),
        children: [
          MmTile(
            children: [
              MmTextField(
                label: 'Rechercher dans le stock',
                hint: 'Produit ou SKU…',
                icon: Icons.search,
                controller: _search,
                onChanged: (v) {
                  _debounce?.cancel();
                  _debounce = Timer(const Duration(milliseconds: 400), () => setState(() => _query = v.trim()));
                },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('À réapprovisionner uniquement'),
                value: _alertOnly,
                activeTrackColor: MmColors.success,
                onChanged: (v) => setState(() => _alertOnly = v),
              ),
            ],
          ),
          const SizedBox(height: MmSpace.s2),
          Text(
            'Disponible = en stock − réservé. Négatif : commandes acceptées en attente d\'articles.',
            style: text.bodySmall,
          ),
          const SizedBox(height: MmSpace.s3),
          ...switch (stock) {
            AsyncData(:final value) when value.isEmpty => [
              MmTile(
                title: _alertOnly ? 'Aucune alerte' : 'Aucune variante',
                icon: Icons.inventory_outlined,
                children: [
                  Text(
                    _alertOnly
                        ? 'Tout le stock est au-dessus des seuils.'
                        : 'Créez des variantes dans la fiche produit.',
                  ),
                ],
              ),
            ],
            AsyncData(:final value) => [
              for (final r in value) ...[
                _StockTile(row: r, onTap: () => _openActions(r)),
                const SizedBox(height: MmSpace.s3),
              ],
            ],
            AsyncError(:final error) => [
              MmBanner(
                kind: MmBannerKind.error,
                message: error is CatalogFailure ? error.message : 'Chargement impossible.',
              ),
            ],
            _ => [const MmListSkeleton()],
          },
        ],
      ),
    );
  }

  Future<void> _openActions(StockRow r) async {
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: MmColors.tile,
      builder: (_) => _StockSheet(row: r, canManage: widget.canManage),
    );
    if (changed ?? false) {
      ref.invalidate(stockOverviewProvider);
      if (mounted) MmToast.show(context, 'Stock mis à jour', kind: MmBannerKind.success);
    }
  }
}

Color _alertColor(StockAlert a) => switch (a) {
  StockAlert.shortage => const Color(0xFFFEE2E2),
  StockAlert.out => MmColors.border,
  StockAlert.reorder => const Color(0xFFFEF3C7),
  StockAlert.ok => const Color(0xFFD1FAE5),
};

class _StockTile extends StatelessWidget {
  const _StockTile({required this.row, required this.onTap});

  final StockRow row;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    Widget figure(String label, int value, {bool strong = false}) => Expanded(
      child: Column(
        children: [
          Text(
            '$value',
            style: TextStyle(
              fontSize: strong ? 20 : 16,
              fontWeight: strong ? FontWeight.w700 : FontWeight.w600,
              color: value < 0 ? MmColors.error : MmColors.ink,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          Text(label, style: text.bodySmall),
        ],
      ),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(MmRadius.tile),
        boxShadow: MmShadows.light,
        border: row.alert == StockAlert.shortage ? Border.all(color: MmColors.error.withValues(alpha: 0.5)) : null,
      ),
      child: Material(
        color: MmColors.tile,
        borderRadius: BorderRadius.circular(MmRadius.tile),
        child: InkWell(
          borderRadius: BorderRadius.circular(MmRadius.tile),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(MmSpace.s3),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(row.productName, style: text.titleMedium, maxLines: 2, overflow: TextOverflow.ellipsis),
                          Text(
                            [if (row.variantLabel.isNotEmpty) row.variantLabel, row.sku].join(' · '),
                            style: text.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: MmSpace.s2),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: MmSpace.s2, vertical: 2),
                      decoration: BoxDecoration(
                        color: _alertColor(row.alert),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(row.alert.label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                    ),
                  ],
                ),
                const SizedBox(height: MmSpace.s3),
                Row(
                  children: [
                    figure('En stock', row.onHand),
                    figure('Réservé', row.reserved),
                    figure('Disponible', row.available, strong: true),
                    figure('Seuil', row.threshold),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

enum _StockAction { receive, count, threshold }

class _StockSheet extends ConsumerStatefulWidget {
  const _StockSheet({required this.row, required this.canManage});

  final StockRow row;
  final bool canManage;

  @override
  ConsumerState<_StockSheet> createState() => _StockSheetState();
}

class _StockSheetState extends ConsumerState<_StockSheet> {
  _StockAction _action = _StockAction.receive;
  final _value = TextEditingController();
  final _note = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _value.dispose();
    _note.dispose();
    super.dispose();
  }

  void _select(_StockAction a) => setState(() {
    _action = a;
    _error = null;
    _value.text = switch (a) {
      _StockAction.receive => '',
      _StockAction.count => '${widget.row.onHand}',
      _StockAction.threshold => '${widget.row.threshold}',
    };
  });

  Future<void> _save() async {
    final n = int.tryParse(_value.text.trim());
    if (n == null || n < 0 || (_action == _StockAction.receive && n == 0)) {
      setState(
        () => _error = _action == _StockAction.receive
            ? 'Indiquez une quantité reçue (1 ou plus).'
            : 'Indiquez un nombre (0 ou plus).',
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final repo = ref.read(stockRepositoryProvider);
    final note = _note.text.trim().isEmpty ? null : _note.text.trim();
    try {
      switch (_action) {
        case _StockAction.receive:
          await repo.receive(widget.row.variantId, n, note);
        case _StockAction.count:
          await repo.count(widget.row.variantId, n, note);
        case _StockAction.threshold:
          await repo.setThreshold(widget.row.variantId, n);
      }
      if (mounted) Navigator.pop(context, true);
    } on CatalogFailure catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.row;
    final text = Theme.of(context).textTheme;
    final counted = int.tryParse(_value.text.trim());
    return Padding(
      padding: EdgeInsets.fromLTRB(
        MmSizes.pageGutter,
        0,
        MmSizes.pageGutter,
        MediaQuery.viewInsetsOf(context).bottom + MmSpace.s4,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(r.productName, style: text.titleLarge),
            Text([if (r.variantLabel.isNotEmpty) r.variantLabel, r.sku].join(' · '), style: text.bodySmall),
            const SizedBox(height: MmSpace.s2),
            Text(
              'En stock : ${r.onHand} · Réservé : ${r.reserved} · Disponible : ${r.available}',
              style: text.bodyMedium,
            ),
            if (widget.canManage) ...[
              const SizedBox(height: MmSpace.s4),
              SegmentedButton<_StockAction>(
                segments: const [
                  ButtonSegment(value: _StockAction.receive, label: Text('Entrée')),
                  ButtonSegment(value: _StockAction.count, label: Text('Inventaire')),
                  ButtonSegment(value: _StockAction.threshold, label: Text('Seuil')),
                ],
                selected: {_action},
                showSelectedIcon: false,
                style: SegmentedButton.styleFrom(
                  selectedBackgroundColor: MmColors.primary,
                  selectedForegroundColor: MmColors.ink,
                ),
                onSelectionChanged: (s) => _select(s.first),
              ),
              const SizedBox(height: MmSpace.s3),
              if (_error != null) ...[
                MmBanner(kind: MmBannerKind.error, message: _error!),
                const SizedBox(height: MmSpace.s3),
              ],
              TextField(
                controller: _value,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: switch (_action) {
                    _StockAction.receive => 'Quantité reçue',
                    _StockAction.count => 'Quantité comptée en stock',
                    _StockAction.threshold => 'Alerter à partir de (disponible ≤)',
                  },
                  helperText: _action == _StockAction.count && counted != null && counted != r.onHand
                      ? 'Écart enregistré : ${counted - r.onHand > 0 ? '+' : ''}${counted - r.onHand}'
                      : null,
                ),
              ),
              if (_action != _StockAction.threshold) ...[
                const SizedBox(height: MmSpace.s3),
                TextField(
                  controller: _note,
                  maxLength: 300,
                  decoration: InputDecoration(
                    labelText: 'Note (facultatif)',
                    hintText: _action == _StockAction.receive
                        ? 'Fournisseur, bon de livraison…'
                        : 'Inventaire mensuel…',
                  ),
                ),
              ],
              const SizedBox(height: MmSpace.s3),
              MmButton(label: 'Enregistrer', loading: _saving, onPressed: _saving ? null : _save),
            ],
            const SizedBox(height: MmSpace.s4),
            Text('Derniers mouvements', style: text.titleSmall),
            const SizedBox(height: MmSpace.s2),
            _History(variantId: r.variantId),
          ],
        ),
      ),
    );
  }
}

class _History extends ConsumerWidget {
  const _History({required this.variantId});

  final String variantId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final history = ref.watch(stockHistoryProvider(variantId));
    if (history.hasError) return const Text('Historique indisponible.');
    if (!history.hasValue) return const LinearProgressIndicator(color: MmColors.primary);
    final list = history.requireValue;
    if (list.isEmpty) return Text('Aucun mouvement.', style: text.bodySmall);
    String two(int v) => v.toString().padLeft(2, '0');
    return Column(
      children: [
        for (final m in list.take(10))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(m.label, style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text(
                        [
                          '${two(m.createdAt.toLocal().day)}/${two(m.createdAt.toLocal().month)} '
                              '${two(m.createdAt.toLocal().hour)}:${two(m.createdAt.toLocal().minute)}',
                          if (m.actorName != null) m.actorName!,
                          if (m.note != null) m.note!,
                        ].join(' · '),
                        style: text.bodySmall,
                      ),
                    ],
                  ),
                ),
                Text(
                  m.quantity > 0 ? '+${m.quantity}' : '${m.quantity}',
                  style: const TextStyle(fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()]),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

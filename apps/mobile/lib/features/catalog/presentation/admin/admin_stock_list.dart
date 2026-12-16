import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../design_system/components/mm_v2.dart';
import '../../../../design_system/components/mm_banner.dart';
import '../../../../design_system/components/mm_button.dart';
import '../../../../design_system/components/mm_toast.dart';
import '../../../../design_system/tokens.g.dart';
import '../../data/catalog_repository.dart';
import 'admin_catalog_page.dart' show ProductThumb;
import 'catalog_admin_providers.dart';
import '../../../../core/supabase/providers.dart';

/// Section « Stocks » du catalogue admin Android (lot 3.4, règles S1 à S5), groupée par article (maquette ADM4-Stock).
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
  _StockFilterKind _kind = _StockFilterKind.all;
  final _expanded = <String>{};

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  StockFilter get _filter => (search: _query, alertOnly: false);

  @override
  Widget build(BuildContext context) {
    final stock = ref.watch(stockOverviewProvider(_filter));
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    // Vignettes : seulement si le rôle lit le catalogue (le stock seul ne charge pas les articles).
    final thumbs = perms.contains('catalog.manage')
        ? {
            for (final p
                in ref.watch(adminProductsProvider((search: '', status: null))).value ?? const <ProductSummary>[])
              p.id: p.thumbPath,
          }
        : const <String, String?>{};
    final rows = stock.value ?? const <StockRow>[];
    final groups = <String, List<StockRow>>{};
    for (final r in rows) {
      (groups[r.productId] ??= []).add(r);
    }
    bool isOut(StockRow r) => r.alert == StockAlert.out || r.alert == StockAlert.shortage;
    int count(_StockFilterKind k) => groups.values.where((g) => k.matches(g)).length;
    final visible = groups.entries.where((e) => _kind.matches(e.value)).toList();

    return RefreshIndicator(
      color: MmColors.primary,
      onRefresh: () => ref.refresh(stockOverviewProvider(_filter).future),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
        children: [
          Row(
            children: [
              for (final (v, l, c) in [
                ('${groups.length}', 'Articles', MmColors.ink),
                ('${rows.fold<int>(0, (n, r) => n + (r.onHand > 0 ? r.onHand : 0))}', 'Pièces', MmColors.ink),
                ('${rows.where(isOut).length}', 'Ruptures', MmColors.error),
                ('${rows.where((r) => r.alert == StockAlert.reorder).length}', 'Stock bas', const Color(0xFF92400E)),
              ]) ...[
                if (l != 'Articles') const SizedBox(width: 6),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(color: MmColors.tile, borderRadius: BorderRadius.circular(12)),
                    child: Column(
                      children: [
                        Text(
                          v,
                          style: TextStyle(
                            fontFamily: MmFonts.heading,
                            fontWeight: FontWeight.w700,
                            fontSize: 18,
                            color: c,
                          ),
                        ),
                        Text(l, style: const TextStyle(fontSize: 11, color: MmColors.inkMuted)),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _search,
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Article ou SKU…',
              isDense: true,
            ),
            onChanged: (v) {
              _debounce?.cancel();
              _debounce = Timer(const Duration(milliseconds: 400), () => setState(() => _query = v.trim()));
            },
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final k in _StockFilterKind.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text('${k.label} ${count(k)}'),
                      selected: _kind == k,
                      showCheckmark: false,
                      selectedColor: MmColors.ink,
                      labelStyle: TextStyle(
                        color: _kind == k ? Colors.white : MmColors.ink,
                        fontWeight: FontWeight.w600,
                      ),
                      onSelected: (_) => setState(() => _kind = k),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          ...switch (stock) {
            AsyncData() when visible.isEmpty => [
              MmEmptyState(
                icon: Icons.inventory_2_outlined,
                title: rows.isEmpty ? 'Aucune variante' : 'Rien dans ce filtre',
                message: rows.isEmpty ? 'Créez des variantes dans la fiche de l\'article.' : null,
              ),
            ],
            AsyncData() => [
              for (final e in visible)
                _ProductStock(
                  key: ValueKey('stock-${e.key}'),
                  variants: e.value,
                  thumbPath: thumbs[e.key],
                  expanded: _expanded.contains(e.key),
                  canManage: widget.canManage,
                  onToggle: () =>
                      setState(() => _expanded.contains(e.key) ? _expanded.remove(e.key) : _expanded.add(e.key)),
                  onOpenVariant: _openActions,
                ),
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

enum _StockFilterKind {
  all('Tous'),
  out('Ruptures'),
  low('Stock bas'),
  ok('OK');

  const _StockFilterKind(this.label);
  final String label;

  bool matches(List<StockRow> g) => switch (this) {
    all => true,
    out => g.any((r) => r.alert == StockAlert.out || r.alert == StockAlert.shortage),
    low => g.any((r) => r.alert == StockAlert.reorder),
    ok => g.every((r) => r.alert == StockAlert.ok),
  };
}

/// Changement en attente sur une variante : entrée (+n, journal « Réception ») ou quantité fixée (inventaire).
typedef _Pending = ({bool add, int qty});

/// Carte d'un article : en-tête (vignette, variantes, pièces disponibles, alertes) ; dépliée, réglage de toutes
/// les variantes d'un coup (ajouter ou fixer) et réglage de chacune, enregistrés en une seule opération.
class _ProductStock extends ConsumerStatefulWidget {
  const _ProductStock({
    super.key,
    required this.variants,
    required this.thumbPath,
    required this.expanded,
    required this.canManage,
    required this.onToggle,
    required this.onOpenVariant,
  });

  final List<StockRow> variants;
  final String? thumbPath;
  final bool expanded;
  final bool canManage;
  final VoidCallback onToggle;
  final ValueChanged<StockRow> onOpenVariant;

  @override
  ConsumerState<_ProductStock> createState() => _ProductStockState();
}

class _ProductStockState extends ConsumerState<_ProductStock> {
  final _pending = <String, _Pending>{};
  final _bulk = TextEditingController();
  bool _bulkAdd = true;
  bool _saving = false;

  @override
  void dispose() {
    _bulk.dispose();
    super.dispose();
  }

  int _shown(StockRow r) => switch (_pending[r.variantId]) {
    (add: true, :final qty) => r.onHand + qty,
    (add: false, :final qty) => qty,
    null => r.onHand,
  };

  void _step(StockRow r, int delta) {
    final next = _shown(r) + delta;
    if (next < 0) return;
    setState(() {
      final p = _pending[r.variantId];
      if (p != null && p.add) {
        final q = p.qty + delta;
        q == 0 ? _pending.remove(r.variantId) : _pending[r.variantId] = (add: true, qty: q);
      } else {
        next == r.onHand ? _pending.remove(r.variantId) : _pending[r.variantId] = (add: false, qty: next);
      }
    });
  }

  void _applyBulk() {
    final n = int.tryParse(_bulk.text.trim());
    if (n == null || n < 0 || (_bulkAdd && n == 0)) {
      MmToast.show(context, 'Indiquez une quantité.', kind: MmBannerKind.error);
      return;
    }
    setState(() {
      for (final r in widget.variants) {
        if (!_bulkAdd && n == r.onHand) {
          _pending.remove(r.variantId);
        } else {
          _pending[r.variantId] = (add: _bulkAdd, qty: n);
        }
      }
    });
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await ref.read(stockRepositoryProvider).applyMany([
        for (final e in _pending.entries) (variantId: e.key, add: e.value.add, quantity: e.value.qty),
      ]);
      _pending.clear();
      _bulk.clear();
      ref.invalidate(stockOverviewProvider);
      if (mounted) MmToast.show(context, 'Stock mis à jour', kind: MmBannerKind.success);
    } on CatalogFailure catch (e) {
      if (mounted) MmToast.show(context, e.message, kind: MmBannerKind.error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.variants;
    final first = v.first;
    final available = v.fold<int>(0, (n, r) => n + r.available);
    final outs = v.where((r) => r.alert == StockAlert.out || r.alert == StockAlert.shortage).length;
    final lows = v.where((r) => r.alert == StockAlert.reorder).length;
    final repo = ref.read(catalogRepositoryProvider);
    const muted = TextStyle(fontSize: 12, color: MmColors.inkMuted);
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: MmColors.tile, borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: widget.onToggle,
            child: Row(
              children: [
                ProductThumb(url: widget.thumbPath == null ? null : repo.publicUrl(widget.thumbPath!), size: 52),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        first.productName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                      ),
                      Text.rich(
                        TextSpan(
                          style: muted,
                          children: [
                            TextSpan(text: '${v.length} variante${v.length > 1 ? 's' : ''} · '),
                            TextSpan(
                              text: '$available pièce${available.abs() > 1 ? 's' : ''}',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: available < 0 ? MmColors.error : MmColors.ink,
                              ),
                            ),
                            const TextSpan(text: ' disponibles'),
                          ],
                        ),
                      ),
                      const SizedBox(height: 5),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          if (outs > 0) MmStatusPill(label: 'Rupture : $outs', kind: MmPillKind.bad),
                          if (lows > 0) MmStatusPill(label: 'Stock bas : $lows', kind: MmPillKind.warn),
                          if (outs == 0 && lows == 0) const MmStatusPill(label: 'OK', kind: MmPillKind.ok),
                          if (v.any((r) => r.alert == StockAlert.shortage))
                            const MmStatusPill(label: 'Articles à commander', kind: MmPillKind.bad),
                        ],
                      ),
                    ],
                  ),
                ),
                AnimatedRotation(
                  turns: widget.expanded ? .5 : 0,
                  duration: const Duration(milliseconds: 200),
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: const BoxDecoration(color: MmColors.background, shape: BoxShape.circle),
                    child: Icon(
                      Icons.expand_more,
                      semanticLabel: widget.expanded ? 'Replier les variantes' : 'Voir les variantes',
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (widget.expanded) ...[
            if (widget.canManage && v.length > 1) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF7ED),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFFED7AA)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('Toutes les variantes', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        SegmentedButton<bool>(
                          segments: const [
                            ButtonSegment(value: true, label: Text('Ajouter')),
                            ButtonSegment(value: false, label: Text('Fixer à')),
                          ],
                          selected: {_bulkAdd},
                          showSelectedIcon: false,
                          style: SegmentedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            selectedBackgroundColor: MmColors.ink,
                            selectedForegroundColor: Colors.white,
                          ),
                          onSelectionChanged: (s) => setState(() => _bulkAdd = s.first),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            key: ValueKey('bulk-${first.productId}'),
                            controller: _bulk,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                              LengthLimitingTextInputFormatter(5),
                            ],
                            decoration: const InputDecoration(isDense: true, hintText: 'Qté'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _bulkAdd
                                ? 'Ajoute la quantité à chaque variante (réception).'
                                : 'Chaque variante passe à cette quantité (inventaire).',
                            style: muted,
                          ),
                        ),
                        FilledButton(
                          key: ValueKey('bulk-apply-${first.productId}'),
                          onPressed: _applyBulk,
                          style: FilledButton.styleFrom(
                            backgroundColor: MmColors.primary,
                            foregroundColor: MmColors.ink,
                          ),
                          child: const Text('Appliquer'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 6),
            for (final r in v)
              Container(
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: const BoxDecoration(
                  border: Border(top: BorderSide(color: MmColors.background)),
                ),
                child: Row(
                  children: [
                    Container(
                      constraints: const BoxConstraints(minWidth: 44),
                      height: 30,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: MmColors.background, borderRadius: BorderRadius.circular(8)),
                      child: Text(r.size ?? '—', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: InkWell(
                        onTap: () => widget.onOpenVariant(r),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                if (r.colorHex != null) ...[
                                  Container(
                                    width: 10,
                                    height: 10,
                                    decoration: BoxDecoration(
                                      color: _hex(r.colorHex!),
                                      shape: BoxShape.circle,
                                      border: Border.all(color: MmColors.border),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                ],
                                Flexible(
                                  child: Text(
                                    r.variantLabel.isEmpty ? r.sku : r.variantLabel,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 13),
                                  ),
                                ),
                              ],
                            ),
                            Text(
                              'réservé ${r.reserved} · dispo ${r.available}',
                              style: TextStyle(
                                fontSize: 12,
                                color: r.available < 0 ? MmColors.error : MmColors.inkMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (widget.canManage)
                      _Stepper(
                        key: ValueKey('step-${r.variantId}'),
                        value: _shown(r),
                        changed: _pending.containsKey(r.variantId),
                        alert: r.alert,
                        onMinus: () => _step(r, -1),
                        onPlus: () => _step(r, 1),
                      )
                    else
                      Text('${r.onHand}', style: const TextStyle(fontWeight: FontWeight.w700)),
                    IconButton(
                      tooltip: 'Historique et seuil',
                      onPressed: () => widget.onOpenVariant(r),
                      icon: const Icon(Icons.more_vert, size: 20),
                    ),
                  ],
                ),
              ),
            if (_pending.isNotEmpty) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _saving ? null : () => setState(_pending.clear),
                      child: const Text('Annuler'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.icon(
                      key: ValueKey('stock-save-${first.productId}'),
                      onPressed: _saving ? null : _save,
                      style: FilledButton.styleFrom(backgroundColor: MmColors.primary, foregroundColor: MmColors.ink),
                      icon: const Icon(Icons.check),
                      label: Text('Enregistrer (${_pending.length})'),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }

  static Color _hex(String h) {
    final v = int.tryParse(h.replaceFirst('#', ''), radix: 16);
    return v == null ? MmColors.border : Color(0xFF000000 | v);
  }
}

class _Stepper extends StatelessWidget {
  const _Stepper({
    super.key,
    required this.value,
    required this.changed,
    required this.alert,
    required this.onMinus,
    required this.onPlus,
  });

  final int value;
  final bool changed;
  final StockAlert alert;
  final VoidCallback onMinus;
  final VoidCallback onPlus;

  @override
  Widget build(BuildContext context) {
    final color = changed
        ? MmColors.primary
        : switch (alert) {
            StockAlert.out || StockAlert.shortage => MmColors.error,
            StockAlert.reorder => const Color(0xFF92400E),
            StockAlert.ok => MmColors.ink,
          };
    return Container(
      height: 38,
      decoration: BoxDecoration(
        border: Border.all(color: changed ? MmColors.primary : const Color(0xFFD1D5DB)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: onMinus,
            child: const SizedBox(
              width: 34,
              height: 38,
              child: Icon(Icons.remove, size: 16, semanticLabel: 'Retirer un'),
            ),
          ),
          SizedBox(
            width: 34,
            child: Text(
              '$value',
              textAlign: TextAlign.center,
              style: TextStyle(fontWeight: FontWeight.w700, color: color),
            ),
          ),
          InkWell(
            onTap: onPlus,
            child: const SizedBox(width: 34, height: 38, child: Icon(Icons.add, size: 16, semanticLabel: 'Ajouter un')),
          ),
        ],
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

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../design_system/components/mm_banner.dart';
import '../../../../design_system/components/mm_button.dart';
import '../../../../design_system/components/mm_toast.dart';
import '../../../../design_system/components/mm_v2.dart';
import '../../../../design_system/tokens.g.dart';
import '../../data/catalog_repository.dart';
import 'admin_catalog_page.dart' show ProductThumb;
import 'catalog_admin_providers.dart';

const _red = Color(0xFFB91C1C);
const _amber = Color(0xFFFEF3C7);
const _redSoft = Color(0xFFFEE2E2);
const _greenSoft = Color(0xFFE7F8F1);

/// Stock de la console Android (maquette SG-M-Stock, D73) : une ligne par article, toutes couleurs et tailles
/// confondues. Toucher un article ouvre réception, inventaire, seuil d'alerte et historique.
class AdminStockList extends ConsumerStatefulWidget {
  const AdminStockList({super.key, required this.canManage});

  /// Permission stock.manage : réceptions, inventaire, seuil. Sinon lecture seule.
  final bool canManage;

  @override
  ConsumerState<AdminStockList> createState() => _AdminStockListState();
}

enum _Kind {
  all('Tous'),
  low('Stock bas'),
  out('Épuisés');

  const _Kind(this.label);
  final String label;

  bool matches(StockRow r) => switch (this) {
    all => true,
    low => r.alert == StockAlert.reorder || r.alert == StockAlert.shortage,
    out => r.alert == StockAlert.out,
  };
}

class _AdminStockListState extends ConsumerState<AdminStockList> {
  final _search = TextEditingController();
  Timer? _debounce;
  String _query = '';
  _Kind _kind = _Kind.all;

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
    final rows = stock.value ?? const <StockRow>[];
    final visible = rows.where(_kind.matches).toList();
    final out = rows.where(_Kind.out.matches).length;
    final low = rows.where(_Kind.low.matches).length;
    final pieces = rows.fold<int>(0, (n, r) => n + r.onHand);
    final text = Theme.of(context).textTheme;

    return Stack(
      children: [
        RefreshIndicator(
          color: MmColors.primary,
          onRefresh: () => ref.refresh(stockOverviewProvider(_filter).future),
          child: ListView(
            padding: EdgeInsets.fromLTRB(10, 8, 10, widget.canManage ? 96 : 24),
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: MmColors.tile, borderRadius: BorderRadius.circular(14)),
                child: Row(
                  children: [
                    for (final (v, l, bg) in [
                      ('$out', out > 1 ? 'épuisés' : 'épuisé', _redSoft),
                      ('$low', 'stock bas', _amber),
                      ('$pieces', 'pièces', MmColors.background),
                    ]) ...[
                      if (l != 'épuisé' && l != 'épuisés') const SizedBox(width: 8),
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
                          child: Column(
                            children: [
                              Text(
                                v,
                                style: const TextStyle(
                                  fontFamily: MmFonts.heading,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 20,
                                ),
                              ),
                              Text(l, style: const TextStyle(fontSize: 11)),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _search,
                decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Article…', isDense: true),
                onChanged: (v) {
                  _debounce?.cancel();
                  _debounce = Timer(const Duration(milliseconds: 400), () => setState(() => _query = v.trim()));
                },
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final k in _Kind.values)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          key: ValueKey('stock-filter-${k.name}'),
                          label: Text('${k.label} ${rows.where(k.matches).length}'),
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
              const SizedBox(height: 8),
              ...switch (stock) {
                AsyncData() when visible.isEmpty => [
                  MmEmptyState(
                    icon: Icons.inventory_2_outlined,
                    title: rows.isEmpty ? 'Aucun article' : 'Rien dans ce filtre',
                  ),
                ],
                AsyncData() => [
                  Container(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
                    decoration: BoxDecoration(color: MmColors.tile, borderRadius: BorderRadius.circular(14)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('Articles', style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                        Text(
                          'Un stock par article, toutes couleurs et tailles confondues. Touchez un article pour une '
                          'réception ou un inventaire.',
                          style: text.bodySmall?.copyWith(color: MmColors.inkMuted),
                        ),
                        for (final r in visible) _Row(row: r, onTap: () => _open(r)),
                      ],
                    ),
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
        ),
        if (widget.canManage && rows.isNotEmpty)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 14),
              decoration: const BoxDecoration(
                color: MmColors.surface,
                border: Border(top: BorderSide(color: MmColors.border)),
              ),
              child: SafeArea(
                top: false,
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        key: const ValueKey('stock-bar-count'),
                        onPressed: () => _pickThen(StockAction.count),
                        icon: const Icon(Icons.format_list_bulleted),
                        label: const Text('Inventaire'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.icon(
                        key: const ValueKey('stock-bar-receive'),
                        onPressed: () => _pickThen(StockAction.receive),
                        icon: const Icon(Icons.add),
                        label: const Text('Réception'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Future<void> _pickThen(StockAction action) async {
    final rows = ref.read(stockOverviewProvider(_filter)).value ?? const <StockRow>[];
    final picked = await showModalBottomSheet<StockRow>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: MmColors.tile,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * .7),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            children: [
              Text(
                action == StockAction.receive ? 'Réception : quel article ?' : 'Inventaire : quel article ?',
                style: Theme.of(ctx).textTheme.titleMedium,
              ),
              for (final r in rows) _Row(row: r, onTap: () => Navigator.pop(ctx, r)),
            ],
          ),
        ),
      ),
    );
    if (picked != null) await _open(picked, action: action);
  }

  Future<void> _open(StockRow r, {StockAction action = StockAction.receive}) async {
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: MmColors.tile,
      builder: (_) => StockSheet(row: r, canManage: widget.canManage, initial: action),
    );
    if (changed ?? false) {
      ref.invalidate(stockOverviewProvider);
      if (mounted) MmToast.show(context, 'Stock mis à jour', kind: MmBannerKind.success);
    }
  }
}

class _Row extends ConsumerWidget {
  const _Row({required this.row, required this.onTap});

  final StockRow row;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = row;
    final low = r.available <= r.threshold;
    final repo = ref.read(catalogRepositoryProvider);
    return InkWell(
      key: ValueKey('stock-${r.productId}'),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: MmColors.border)),
        ),
        child: Row(
          children: [
            ProductThumb(url: r.thumbPath == null ? null : repo.publicUrl(r.thumbPath!), size: 44),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(r.productName, style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text(
                    '${r.optionsLabel} · seuil ${r.threshold}',
                    style: const TextStyle(fontSize: 12.5, color: MmColors.inkMuted),
                  ),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '${r.available}',
                  style: TextStyle(
                    fontFamily: MmFonts.heading,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: low ? _red : MmColors.ink,
                  ),
                ),
                Text(
                  r.reserved == 0 ? 'dispo.' : '${r.reserved} réservé${r.reserved > 1 ? 's' : ''}',
                  style: const TextStyle(fontSize: 11, color: MmColors.inkMuted),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Opération proposée dans la feuille de stock d'un article.
enum StockAction { receive, count, threshold }

/// Réception, inventaire et seuil d'un article, avec ses derniers mouvements ; aussi ouvert depuis la fiche article.
class StockSheet extends ConsumerStatefulWidget {
  const StockSheet({super.key, required this.row, required this.canManage, this.initial = StockAction.receive});

  final StockRow row;
  final bool canManage;
  final StockAction initial;

  @override
  ConsumerState<StockSheet> createState() => _StockSheetState();
}

class _StockSheetState extends ConsumerState<StockSheet> {
  late StockAction _action = widget.initial;
  late final _value = TextEditingController(text: _initialText(widget.initial));
  final _note = TextEditingController();
  bool _saving = false;
  String? _error;

  String _initialText(StockAction a) => switch (a) {
    StockAction.receive => '',
    StockAction.count => '${widget.row.onHand}',
    StockAction.threshold => '${widget.row.threshold}',
  };

  @override
  void dispose() {
    _value.dispose();
    _note.dispose();
    super.dispose();
  }

  void _select(StockAction a) => setState(() {
    _action = a;
    _error = null;
    _value.text = _initialText(a);
  });

  Future<void> _save() async {
    final n = int.tryParse(_value.text.trim());
    if (n == null || n < 0 || (_action == StockAction.receive && n == 0)) {
      setState(
        () => _error = _action == StockAction.receive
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
        case StockAction.receive:
          await repo.receive(widget.row.productId, n, note);
        case StockAction.count:
          await repo.count(widget.row.productId, n, note);
        case StockAction.threshold:
          await repo.setThreshold(widget.row.productId, n);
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
            Text(r.optionsLabel, style: text.bodySmall),
            const SizedBox(height: MmSpace.s3),
            StockBoxes(onHand: r.onHand, reserved: r.reserved, threshold: r.threshold),
            if (widget.canManage) ...[
              const SizedBox(height: MmSpace.s4),
              SegmentedButton<StockAction>(
                segments: const [
                  ButtonSegment(value: StockAction.receive, label: Text('Réception')),
                  ButtonSegment(value: StockAction.count, label: Text('Inventaire')),
                  ButtonSegment(value: StockAction.threshold, label: Text('Seuil')),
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
                key: const ValueKey('stock-value'),
                controller: _value,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: switch (_action) {
                    StockAction.receive => 'Quantité reçue',
                    StockAction.count => 'Quantité comptée en stock',
                    StockAction.threshold => 'Alerter à partir de (disponible ≤)',
                  },
                  helperText: _action == StockAction.count && counted != null && counted != r.onHand
                      ? 'Écart enregistré : ${counted - r.onHand > 0 ? '+' : ''}${counted - r.onHand}'
                      : null,
                ),
              ),
              if (_action != StockAction.threshold) ...[
                const SizedBox(height: MmSpace.s3),
                TextField(
                  controller: _note,
                  maxLength: 300,
                  decoration: InputDecoration(
                    labelText: 'Note (facultatif)',
                    hintText: _action == StockAction.receive ? 'Fournisseur, bon de livraison…' : 'Inventaire mensuel…',
                  ),
                ),
              ],
              const SizedBox(height: MmSpace.s3),
              MmButton(
                key: const ValueKey('stock-save'),
                label: 'Enregistrer',
                loading: _saving,
                onPressed: _saving ? null : _save,
              ),
            ],
            const SizedBox(height: MmSpace.s4),
            Text('Derniers mouvements', style: text.titleSmall),
            const SizedBox(height: MmSpace.s2),
            _History(productId: r.productId),
          ],
        ),
      ),
    );
  }
}

/// En stock · Réservé · Disponible (maquettes SG-M).
class StockBoxes extends StatelessWidget {
  const StockBoxes({super.key, required this.onHand, required this.reserved, required this.threshold});

  final int onHand;
  final int reserved;
  final int threshold;

  @override
  Widget build(BuildContext context) {
    final available = onHand - reserved;
    Widget box(String v, String l, Color bg, {bool big = false, bool low = false}) => Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
        child: Column(
          children: [
            Text(
              v,
              style: TextStyle(
                fontFamily: MmFonts.heading,
                fontWeight: FontWeight.w700,
                fontSize: big ? 28 : 22,
                color: low ? _red : MmColors.ink,
              ),
            ),
            Text(l, style: const TextStyle(fontSize: 12, color: MmColors.inkMuted)),
          ],
        ),
      ),
    );
    return Row(
      children: [
        box('$onHand', 'En stock', MmColors.background),
        const SizedBox(width: 8),
        box('$reserved', 'Réservé', MmColors.background),
        const SizedBox(width: 8),
        box('$available', 'Disponible', _greenSoft, big: true, low: available <= threshold),
      ],
    );
  }
}

class _History extends ConsumerWidget {
  const _History({required this.productId});

  final String productId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final history = ref.watch(stockHistoryProvider(productId));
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
                      Text(
                        [
                          m.label,
                          if (m.orderNumber != null) m.orderNumber!,
                          if (m.variantLabel != null) m.variantLabel!,
                        ].join(' · '),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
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
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: m.quantity > 0 && m.kind == 'receipt' ? MmColors.successInk : MmColors.ink,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

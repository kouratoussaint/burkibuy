import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_image_viewer.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../../design_system/tokens.g.dart';
import '../../catalog/data/catalog_repository.dart';
import '../../exports/export_document.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../payments/mobile_money_widgets.dart' show PickedProof, proofPickerProvider;
import '../../payments/payment_logos.dart';
import '../../purchases/data/purchases_repository.dart';
import '../../stats/data/stats.dart' show fcfaOr;
import '../data/expenses_repository.dart';

const _red = Color(0xFFB91C1C);

String _dm(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';

enum _Period {
  calendar('Ce mois'),
  lastMonth('Mois dernier'),
  year('Cette année');

  const _Period(this.label);
  final String label;

  (DateTime, DateTime) range(DateTime now) {
    final t = DateTime(now.year, now.month, now.day);
    return switch (this) {
      calendar => (DateTime(t.year, t.month), t),
      lastMonth => (DateTime(t.year, t.month - 1), DateTime(t.year, t.month, 0)),
      year => (DateTime(t.year), t),
    };
  }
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

/// Icône du moyen : logos officiels Orange et Moov, espèces et virement en icône.
Widget methodIcon(String method, {double size = 32}) => switch (method) {
  'orange_money' || 'moov_money' => MobileMoneyLogo(code: method, size: size),
  _ => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: const Color(0xFFE7F8F1), borderRadius: BorderRadius.circular(size * .22)),
    child: Icon(
      method == 'cash' ? Icons.payments_outlined : Icons.account_balance_outlined,
      size: size * .6,
      color: MmColors.successInk,
    ),
  ),
};

/// Console › Dépenses (P2-B, C9 ; maquettes P2B-M-Depenses et P2B-M-Depense). Permission « Dépenses ».
class AdminExpensesPage extends ConsumerStatefulWidget {
  const AdminExpensesPage({super.key, this.now});

  static const route = '/admin/depenses';

  /// Date du jour (tests).
  final DateTime? now;

  @override
  ConsumerState<AdminExpensesPage> createState() => _AdminExpensesPageState();
}

class _AdminExpensesPageState extends ConsumerState<AdminExpensesPage> {
  _Period _period = _Period.calendar;

  (DateTime, DateTime) get _range => _period.range(widget.now ?? DateTime.now());

  Future<void> _open({Expense? editing}) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => ExpenseSheet(editing: editing, today: widget.now ?? DateTime.now()),
    );
    if (saved ?? false) ref.invalidate(expensesProvider);
  }

  Future<void> _actions(Expense e) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Modifier'),
              onTap: () => Navigator.pop(c, 'edit'),
            ),
            if (e.proofPath != null)
              ListTile(
                leading: const Icon(Icons.image_outlined),
                title: const Text('Voir le justificatif'),
                onTap: () => Navigator.pop(c, 'proof'),
              ),
            ListTile(
              key: const ValueKey('expense-cancel'),
              leading: const Icon(Icons.block, color: _red),
              title: const Text('Annuler la dépense', style: TextStyle(color: _red)),
              onTap: () => Navigator.pop(c, 'cancel'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case 'edit':
        await _open(editing: e);
      case 'proof':
        try {
          final url = await ref.read(purchasesRepositoryProvider).signedUrl(e.proofPath!);
          if (mounted) await showMmImageViewer(context, url: url, title: 'Justificatif de la dépense');
        } catch (_) {
          if (mounted) MmToast.show(context, 'Justificatif introuvable.', kind: MmBannerKind.error);
        }
      case 'cancel':
        await _cancel(e);
    }
  }

  Future<void> _cancel(Expense e) async {
    final text = await showDialog<String>(
      context: context,
      builder: (_) => _CancelDialog(e: e),
    );
    if (text == null || !mounted) return;
    try {
      await ref.read(expensesRepositoryProvider).cancel(e.id, text);
      ref.invalidate(expensesProvider);
      if (mounted) MmToast.show(context, 'Dépense annulée.', kind: MmBannerKind.success);
    } on CatalogFailure catch (err) {
      if (mounted) MmToast.show(context, err.message, kind: MmBannerKind.error);
    }
  }

  Future<void> _export(ExpenseList l) async {
    final spec = ExportSpec<Expense>(
      title: 'Dépenses',
      filename: exportName('depenses', widget.now),
      columns: [
        ExportColumn('Date', (r) => '${_dm(r.spentOn)}/${r.spentOn.year}'),
        ExportColumn('Catégorie', (r) => r.category, width: 24),
        ExportColumn('Libellé', (r) => r.note ?? '', width: 30),
        ExportColumn('Moyen', (r) => expenseMethods[r.method]),
        ExportColumn('Montant', (r) => r.amount, money: true),
        ExportColumn('Saisie par', (r) => r.createdBy ?? ''),
      ],
      rows: [
        for (final e in l.items)
          if (!e.cancelled) e,
      ],
      totals: true,
    );
    try {
      await shareBytes(buildXlsx(spec), '${spec.filename}.xlsx', xlsxMime, subject: 'Dépenses');
    } catch (e) {
      if (mounted) MmToast.show(context, 'Export impossible : $e', kind: MmBannerKind.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    if (!perms.contains('expenses.manage')) {
      return Scaffold(
        appBar: AppBar(title: const Text('Dépenses')),
        body: const Padding(
          padding: EdgeInsets.all(MmSizes.pageGutter),
          child: MmBanner(kind: MmBannerKind.info, message: 'Cette page demande la permission « Dépenses ».'),
        ),
      );
    }
    final list = ref.watch(expensesProvider(_range));
    final l = list.value;
    return Scaffold(
      backgroundColor: MmColors.background,
      appBar: AppBar(title: const Text('Dépenses')),
      bottomNavigationBar: MmActionBar(
        children: [
          Row(
            children: [
              Expanded(
                child: MmButton(
                  label: 'Exporter',
                  variant: MmButtonVariant.secondary,
                  onPressed: l == null ? null : () => _export(l),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: MmButton(
                  key: const ValueKey('expense-new'),
                  label: 'Nouvelle dépense',
                  onPressed: () => _open(),
                ),
              ),
            ],
          ),
        ],
      ),
      body: RefreshIndicator(
        color: MmColors.primary,
        onRefresh: () => ref.refresh(expensesProvider(_range).future),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(10, 10, 10, 24),
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final p in _Period.values)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(p.label),
                        selected: p == _period,
                        showCheckmark: false,
                        selectedColor: MmColors.ink,
                        labelStyle: TextStyle(
                          color: p == _period ? Colors.white : MmColors.ink,
                          fontWeight: FontWeight.w600,
                        ),
                        onSelected: (_) => setState(() => _period = p),
                      ),
                    ),
                ],
              ),
            ),
            switch (list) {
              AsyncError(:final error) => MmBanner(
                kind: MmBannerKind.error,
                message: error is CatalogFailure ? error.message : 'Chargement impossible.',
              ),
              AsyncData(:final value) => _Body(
                l: value,
                title: _period == _Period.year
                    ? '${_range.$1.year}'
                    : '${_months[_range.$1.month - 1][0].toUpperCase()}${_months[_range.$1.month - 1].substring(1)}',
                onTap: _actions,
              ),
              _ => const MmListSkeleton(),
            },
          ],
        ),
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.l, required this.title, required this.onTap});

  final ExpenseList l;
  final String title;
  final ValueChanged<Expense> onTap;

  @override
  Widget build(BuildContext context) {
    const shades = [MmColors.ink, Color(0xFF4B5563), Color(0xFF9CA3AF), Color(0xFFD1D5DB), Color(0xFFE5E7EB)];
    final total = l.total > 0 ? l.total : 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        Container(
          key: const ValueKey('expenses-summary'),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: MmColors.tile, borderRadius: BorderRadius.circular(14)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '$title · ${l.count} dépense${l.count > 1 ? 's' : ''}',
                          style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
                        ),
                        Text(
                          fcfaOr(l.total),
                          style: const TextStyle(
                            fontFamily: MmFonts.heading,
                            fontSize: 26,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (l.cancelled > 0)
                    Text(
                      '${l.cancelled} annulée${l.cancelled > 1 ? 's' : ''}',
                      style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
                    ),
                ],
              ),
              if (l.byCategory.isNotEmpty) ...[
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(5),
                  child: SizedBox(
                    height: 10,
                    child: Row(
                      children: [
                        for (var i = 0; i < l.byCategory.length; i++)
                          Expanded(
                            flex: (l.byCategory[i].amount * 1000 ~/ total).clamp(1, 1000),
                            child: ColoredBox(color: shades[i % shades.length]),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  l.byCategory.map((c) => '${c.name} ${fcfaOr(c.amount).replaceAll(' F', '')}').join(' · '),
                  style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),
        if (l.items.isEmpty)
          const MmEmptyState(icon: Icons.receipt_long_outlined, title: 'Aucune dépense sur la période.')
        else
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            decoration: BoxDecoration(color: MmColors.tile, borderRadius: BorderRadius.circular(14)),
            child: Column(
              children: [for (var i = 0; i < l.items.length; i++) _Row(e: l.items[i], first: i == 0, onTap: onTap)],
            ),
          ),
        const Padding(
          padding: EdgeInsets.fromLTRB(4, 10, 4, 0),
          child: Text(
            'Une dépense ne se supprime pas : annulée avec un motif, elle reste visible, barrée, hors des totaux.',
            style: TextStyle(fontSize: 12, color: MmColors.inkMuted),
          ),
        ),
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.e, required this.first, required this.onTap});

  final Expense e;
  final bool first;
  final ValueChanged<Expense> onTap;

  @override
  Widget build(BuildContext context) {
    final strike = e.cancelled ? TextDecoration.lineThrough : null;
    final color = e.cancelled ? MmColors.inkMuted : MmColors.ink;
    return InkWell(
      key: ValueKey('expense-${e.id}'),
      onTap: e.cancelled ? null : () => onTap(e),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: first
            ? null
            : const BoxDecoration(
                border: Border(top: BorderSide(color: MmColors.background)),
              ),
        child: Row(
          children: [
            methodIcon(e.method),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    e.category,
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, color: color, decoration: strike),
                  ),
                  Text(
                    [_dm(e.spentOn), ?e.note].join(' · '),
                    style: TextStyle(fontSize: 12, color: MmColors.inkMuted, decoration: strike),
                  ),
                  if (e.cancelled)
                    Text('Annulée : ${e.cancelReason}', style: const TextStyle(fontSize: 12, color: _red)),
                ],
              ),
            ),
            if (e.proofPath != null)
              const Padding(
                padding: EdgeInsets.only(right: 6),
                child: Icon(Icons.image_outlined, size: 16, color: MmColors.inkMuted),
              ),
            Text(
              fcfaOr(e.amount),
              style: TextStyle(fontWeight: FontWeight.w700, color: color, decoration: strike),
            ),
          ],
        ),
      ),
    );
  }
}

/// Feuille « Nouvelle dépense » ou modification (maquette P2B-M-Depense).
class ExpenseSheet extends ConsumerStatefulWidget {
  const ExpenseSheet({super.key, this.editing, required this.today});

  final Expense? editing;
  final DateTime today;

  @override
  ConsumerState<ExpenseSheet> createState() => _ExpenseSheetState();
}

class _ExpenseSheetState extends ConsumerState<ExpenseSheet> {
  late final _amount = TextEditingController(text: widget.editing?.amount.toString() ?? '');
  late final _note = TextEditingController(text: widget.editing?.note ?? '');
  late DateTime _date = widget.editing?.spentOn ?? DateTime(widget.today.year, widget.today.month, widget.today.day);
  late String? _category = widget.editing?.categoryId;
  late String _method = widget.editing?.method ?? 'cash';
  PickedProof? _photo;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save(String categoryId) async {
    final amount = int.tryParse(_amount.text.trim());
    if (amount == null || amount <= 0) {
      setState(() => _error = 'Indiquez un montant.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final photo = _photo;
      final path = photo == null
          ? widget.editing?.proofPath
          : await ref.read(purchasesRepositoryProvider).upload('expenses', photo.bytes, photo.extension);
      await ref
          .read(expensesRepositoryProvider)
          .save(
            id: widget.editing?.id,
            spentOn: _date,
            amount: amount,
            categoryId: categoryId,
            method: _method,
            note: _note.text.trim().isEmpty ? null : _note.text.trim(),
            proofPath: path,
          );
      if (mounted) {
        MmToast.show(context, 'Dépense enregistrée.', kind: MmBannerKind.success);
        Navigator.pop(context, true);
      }
    } on CatalogFailure catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cats = ref.watch(expenseCategoriesProvider).value ?? const <ExpenseCategory>[];
    final active = [
      for (final c in cats)
        if (c.active || c.id == widget.editing?.categoryId) c,
    ];
    final category = _category ?? (active.isEmpty ? null : active.first.id);
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.editing == null ? 'Nouvelle dépense' : 'Modifier la dépense',
              style: const TextStyle(fontFamily: MmFonts.heading, fontSize: 18, fontWeight: FontWeight.w700),
            ),
            if (_error != null) MmBanner(kind: MmBannerKind.error, message: _error!),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('expense-amount'),
                    controller: _amount,
                    autofocus: widget.editing == null,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(9)],
                    decoration: const InputDecoration(labelText: 'Montant', suffixText: 'F'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: InkWell(
                    onTap: () async {
                      final d = await showDatePicker(
                        context: context,
                        initialDate: _date,
                        firstDate: DateTime(2024),
                        lastDate: widget.today.add(const Duration(days: 1)),
                      );
                      if (d != null) setState(() => _date = d);
                    },
                    child: InputDecorator(
                      decoration: const InputDecoration(labelText: 'Date'),
                      child: Text('${_dm(_date)}/${_date.year}'),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const Text('Catégorie', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final c in active)
                  ChoiceChip(
                    key: ValueKey('expense-cat-${c.name}'),
                    label: Text(c.name),
                    selected: category == c.id,
                    showCheckmark: false,
                    selectedColor: MmColors.ink,
                    labelStyle: TextStyle(
                      color: category == c.id ? Colors.white : MmColors.ink,
                      fontWeight: FontWeight.w600,
                    ),
                    onSelected: (_) => setState(() => _category = c.id),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            const Text('Moyen', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
            const SizedBox(height: 6),
            Row(
              children: [
                for (final (code, label) in [
                  ('cash', 'Espèces'),
                  ('orange_money', 'Orange'),
                  ('moov_money', 'Moov'),
                  ('transfer', 'Virement'),
                ]) ...[
                  if (code != 'cash') const SizedBox(width: 6),
                  Expanded(
                    child: InkWell(
                      key: ValueKey('expense-method-$code'),
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => setState(() => _method = code),
                      child: Container(
                        height: 42,
                        decoration: BoxDecoration(
                          color: _method == code ? MmColors.iconTint : null,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: _method == code ? MmColors.primary : MmColors.border,
                            width: _method == code ? 2 : 1,
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (code != 'transfer') ...[methodIcon(code, size: 18), const SizedBox(width: 4)],
                            Flexible(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5)),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('expense-note'),
              controller: _note,
              maxLength: 200,
              decoration: const InputDecoration(labelText: 'Note (facultatif)'),
            ),
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () async {
                final p = await ref.read(proofPickerProvider)(camera: true).catchError((_) => null);
                if (p != null && mounted) setState(() => _photo = p);
              },
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  border: Border.all(color: MmColors.border, width: 1.5),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.photo_camera_outlined, color: MmColors.inkMuted),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _photo != null || widget.editing?.proofPath != null
                            ? 'Justificatif joint'
                            : 'Justificatif (photo)',
                      ),
                    ),
                    Text(
                      _photo == null ? 'Ajouter' : 'Changer',
                      style: const TextStyle(fontWeight: FontWeight.w700, color: MmColors.discount),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            MmButton(
              key: const ValueKey('expense-save'),
              label: 'Enregistrer la dépense',
              loading: _busy,
              onPressed: _busy || category == null ? null : () => _save(category),
            ),
          ],
        ),
      ),
    );
  }
}

class _CancelDialog extends StatefulWidget {
  const _CancelDialog({required this.e});

  final Expense e;

  @override
  State<_CancelDialog> createState() => _CancelDialogState();
}

class _CancelDialogState extends State<_CancelDialog> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Annuler la dépense'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${widget.e.category} · ${fcfaOr(widget.e.amount)} du ${_dm(widget.e.spentOn)}. '
          'Elle reste visible, barrée, hors des totaux.',
        ),
        TextField(
          key: const ValueKey('expense-cancel-reason'),
          controller: _reason,
          autofocus: true,
          maxLength: 200,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(labelText: 'Motif'),
        ),
      ],
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Retour')),
      TextButton(
        onPressed: _reason.text.trim().isEmpty ? null : () => Navigator.pop(context, _reason.text.trim()),
        child: const Text('Annuler la dépense'),
      ),
    ],
  );
}

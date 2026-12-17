import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../../design_system/tokens.g.dart';
import '../../catalog/data/catalog_repository.dart';
import '../../stats/data/stats.dart' show fcfaOr;
import '../data/purchases_repository.dart';

const _amber = Color(0xFF92400E);
const _greenSoft = Color(0xFFE7F8F1);

String _dm(DateTime d) {
  final l = d.toLocal();
  return '${l.day.toString().padLeft(2, '0')}/${l.month.toString().padLeft(2, '0')}';
}

/// Fiche article › Prix d'achat et marge (P2-B, C8 ; maquette P2B-M-Article). Visible avec « Statistiques
/// financières » ; modifiable si l'on gère aussi le catalogue.
class ProductCostTile extends ConsumerWidget {
  const ProductCostTile({super.key, required this.productId});

  final String productId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    if (!perms.contains('stats.finance')) return const SizedBox.shrink();
    final costs = ref.watch(productCostsProvider(productId));
    return switch (costs) {
      AsyncData(:final value) => _CostEditor(key: ValueKey('cost-$productId'), data: value),
      AsyncError(:final error) => MmBanner(
        kind: MmBannerKind.error,
        message: error is CatalogFailure ? error.message : 'Prix d’achat indisponible.',
      ),
      _ => const SizedBox.shrink(),
    };
  }
}

class _CostEditor extends ConsumerStatefulWidget {
  const _CostEditor({super.key, required this.data});

  final ProductCosts data;

  @override
  ConsumerState<_CostEditor> createState() => _CostEditorState();
}

class _CostEditorState extends ConsumerState<_CostEditor> {
  late final _cost = TextEditingController(text: widget.data.cost?.toString() ?? '');
  late final _sizes = {
    for (final s in widget.data.sizes) s.size: TextEditingController(text: s.cost?.toString() ?? ''),
  };
  bool _busy = false;

  @override
  void dispose() {
    _cost.dispose();
    for (final c in _sizes.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      final d = await ref.read(purchasesRepositoryProvider).saveCosts(
        widget.data.productId,
        int.tryParse(_cost.text.trim()),
        {for (final e in _sizes.entries) e.key: e.value.text.trim()},
      );
      ref.invalidate(productCostsProvider(d.productId));
      if (mounted) MmToast.show(context, 'Prix d’achat enregistré.', kind: MmBannerKind.success);
    } on CatalogFailure catch (e) {
      if (mounted) MmToast.show(context, e.message, kind: MmBannerKind.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final cost = int.tryParse(_cost.text.trim());
    final m = marginOf(d.price, cost);
    final mp = marginOf(d.promoPrice, cost);
    final digits = [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(9)];
    Widget box(String label, String value, {bool ok = false}) => Expanded(
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        decoration: BoxDecoration(
          color: ok ? _greenSoft : MmColors.background,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontSize: 11.5, color: MmColors.inkMuted)),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                style: TextStyle(fontWeight: FontWeight.w700, color: ok ? MmColors.successInk : MmColors.ink),
              ),
            ),
          ],
        ),
      ),
    );
    return MmTile(
      key: const ValueKey('product-cost'),
      title: 'Prix d’achat et marge',
      icon: Icons.account_balance_wallet_outlined,
      children: [
        const Row(
          children: [
            Icon(Icons.lock_outline, size: 13, color: _amber),
            SizedBox(width: 6),
            Text('Statistiques financières', style: TextStyle(fontSize: 12, color: _amber)),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          key: const ValueKey('product-cost-field'),
          controller: _cost,
          enabled: d.canEdit,
          keyboardType: TextInputType.number,
          inputFormatters: digits,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: 'Prix d’achat de l’article',
            suffixText: 'F',
            helperText: d.receipts.isNotEmpty && d.receipts.first.unitCost != null
                ? 'Coût moyen pondéré · réception du ${_dm(d.receipts.first.at)}'
                : 'Les réceptions le recalculent (coût moyen pondéré).',
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            box('Marge à ${fcfaOr(d.price)}', m == null ? '—' : '${fcfaOr(m.amount)} · ${m.pct} %', ok: m != null),
            if (d.promoPrice != null) ...[
              const SizedBox(width: 8),
              box('Marge au promo', mp == null ? '—' : '${fcfaOr(mp.amount)} · ${mp.pct} %'),
            ],
          ],
        ),
        if (d.sizes.isNotEmpty) ...[
          const SizedBox(height: 12),
          const Row(
            children: [
              Expanded(
                child: Text('Par taille', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
              Text('vide = prix de l’article', style: TextStyle(fontSize: 12, color: MmColors.inkMuted)),
            ],
          ),
          for (final s in d.sizes)
            Builder(
              builder: (context) {
                final own = int.tryParse(_sizes[s.size]!.text.trim());
                final sm = marginOf(s.price, own ?? cost);
                return Container(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  decoration: const BoxDecoration(
                    border: Border(top: BorderSide(color: MmColors.background)),
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 52,
                        child: Text(s.size, style: const TextStyle(fontWeight: FontWeight.w700)),
                      ),
                      Expanded(
                        child: TextField(
                          key: ValueKey('size-cost-${s.size}'),
                          controller: _sizes[s.size],
                          enabled: d.canEdit,
                          keyboardType: TextInputType.number,
                          inputFormatters: digits,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            isDense: true,
                            border: InputBorder.none,
                            hintText: cost == null ? '— à renseigner' : '${fcfaOr(cost)} · prix de l’article',
                          ),
                        ),
                      ),
                      if (sm != null)
                        Text(
                          '${sm.pct} %',
                          style: const TextStyle(fontWeight: FontWeight.w700, color: MmColors.successInk),
                        )
                      else
                        const MmStatusPill(label: 'coût inconnu', kind: MmPillKind.warn),
                    ],
                  ),
                );
              },
            ),
        ],
        if (d.unknownSold > 0)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              '${d.unknownSold} pièce${d.unknownSold > 1 ? 's' : ''} vendue${d.unknownSold > 1 ? 's' : ''} sans coût : '
              'hors marge jusqu’au premier prix saisi.',
              style: const TextStyle(fontSize: 12, color: _amber),
            ),
          ),
        const Padding(
          padding: EdgeInsets.only(top: 6),
          child: Text(
            'Les réceptions mettent à jour le prix de l’article, pas les prix par taille.',
            style: TextStyle(fontSize: 12, color: MmColors.inkMuted),
          ),
        ),
        if (d.canEdit) ...[
          const SizedBox(height: 10),
          MmButton(
            key: const ValueKey('product-cost-save'),
            label: 'Enregistrer le prix d’achat',
            variant: MmButtonVariant.secondary,
            loading: _busy,
            onPressed: _busy ? null : _save,
          ),
        ],
      ],
    );
  }
}

/// Fiche article › Dernières réceptions et valeur du stock au prix d'achat (maquette P2B-M-Article).
class ProductReceiptsTile extends ConsumerWidget {
  const ProductReceiptsTile({super.key, required this.productId});

  final String productId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    if (!perms.contains('stats.finance')) return const SizedBox.shrink();
    final d = ref.watch(productCostsProvider(productId)).value;
    if (d == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: MmSpace.s4),
      child: MmTile(
        key: const ValueKey('product-receipts'),
        title: 'Dernières réceptions',
        icon: Icons.history,
        children: [
          if (d.cost != null)
            Text.rich(
              TextSpan(
                children: [
                  const TextSpan(text: 'Valeur au prix d’achat : '),
                  TextSpan(
                    text: fcfaOr(d.onHand * d.cost!),
                    style: const TextStyle(fontWeight: FontWeight.w700, color: MmColors.ink),
                  ),
                ],
              ),
              style: const TextStyle(fontSize: 12.5, color: MmColors.inkMuted),
            ),
          if (d.receipts.isEmpty)
            const Text('Aucune réception enregistrée.', style: TextStyle(color: MmColors.inkMuted))
          else
            for (final r in d.receipts)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(r.supplier ?? 'Sans fournisseur', style: const TextStyle(fontWeight: FontWeight.w700)),
                          Text(_dm(r.at), style: const TextStyle(fontSize: 12, color: MmColors.inkMuted)),
                        ],
                      ),
                    ),
                    Text('+${r.quantity}'),
                    SizedBox(
                      width: 76,
                      child: Text(
                        fcfaOr(r.unitCost),
                        textAlign: TextAlign.right,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}

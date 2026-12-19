import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/tokens.g.dart';
import '../../catalog/domain/shop_models.dart';
import '../../catalog/presentation/shop/shop_providers.dart';
import '../../catalog/presentation/shop/shop_widgets.dart';
import '../../pricing/data/pricing_repository.dart' show fcfa;
import '../../pricing/data/quote_repository.dart' show QuoteLine;
import '../../pricing/presentation/quote_widgets.dart' show QuantityStepper;
import '../data/cart_repository.dart';

/// Résultat de la feuille « Modifier l'article » : nouvelle combinaison et quantité, ou retrait.
sealed class ItemEdit {
  const ItemEdit();
}

class ItemEditLines extends ItemEdit {
  const ItemEditLines(this.lines);
  final List<QuoteLine> lines;
}

class ItemEditRemove extends ItemEdit {
  const ItemEditRemove();
}

/// « Couleur · Taille » d'une ligne (maquettes VC : « Noir · M »).
String colorSizeLabel(CartLine l) =>
    [l.colorName, l.size].whereType<String>().where((s) => s.isNotEmpty).join(' · ').ifEmpty('Article');

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

/// Ouvre la feuille « Modifier l'article » (maquette VC-M-Modifier) pour un article de la boutique à une seule
/// combinaison. Null : feuille fermée sans changement.
Future<ItemEdit?> showItemEditSheet(BuildContext context, CartItem item, ShopProduct product) =>
    showModalBottomSheet<ItemEdit>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: MmColors.tile,
      builder: (_) => ItemEditSheet(item: item, product: product),
    );

/// Changer la couleur, la taille et la quantité d'un article du panier, ou le retirer (maquette VC-M-Modifier).
class ItemEditSheet extends ConsumerStatefulWidget {
  const ItemEditSheet({required this.item, required this.product, super.key});

  final CartItem item;
  final ShopProduct product;

  @override
  ConsumerState<ItemEditSheet> createState() => _ItemEditSheetState();
}

class _ItemEditSheetState extends ConsumerState<ItemEditSheet> {
  late String? _color = widget.item.lines.first.colorName;
  late String? _size = widget.item.lines.first.size;
  late int _qty = widget.item.quantity;

  ShopVariant? get _variant {
    final p = widget.product;
    final colors = p.colors;
    final sizes = p.sizes;
    return p.variantFor(color: colors.isEmpty ? null : _color, size: sizes.isEmpty ? null : _size);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = text.bodySmall?.copyWith(color: MmColors.inkMuted);
    final p = widget.product;
    final now = DateTime.now();
    final display = shopDisplay(ref);
    final available = display.limitToStock ? ref.watch(availableStockProvider(p.id)).value : null;
    // Le panier ne réserve pas de stock : le plafond est le stock disponible de l'article (lot F1).
    final maxQty = display.maxQuantity(available);
    final variant = _variant;
    final usable = variant != null && variant.available;
    final price = variant == null ? null : p.priceOf(variant, now);
    final qty = _qty.clamp(1, maxQty < 1 ? 1 : maxQty);
    final unavailable = [
      for (final s in p.sizes)
        if (!p.isSizeAvailable(s, color: p.colors.isEmpty ? null : _color)) s,
    ];
    return Padding(
      padding: EdgeInsets.fromLTRB(
        MmSizes.pageGutter,
        0,
        MmSizes.pageGutter,
        MediaQuery.viewInsetsOf(context).bottom + 16,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    width: 64,
                    height: 64,
                    child: ColoredBox(
                      color: MmColors.surfaceMuted,
                      child: CatalogImage(
                        path: p.imagesFor(variant?.id).firstOrNull?.path ?? p.thumbPath,
                        decodeWidth: 160,
                        zoomTitle: p.name,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: MmSpace.s3),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(p.name, style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                      if (price != null)
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: fcfa(price.current),
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: price.onPromo ? MmColors.discount : MmColors.ink,
                                ),
                              ),
                              if (price.onPromo)
                                TextSpan(
                                  text: '  ${fcfa(price.regular)}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: MmColors.inkMuted,
                                    decoration: TextDecoration.lineThrough,
                                  ),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                IconButton(tooltip: 'Fermer', icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
              ],
            ),
            if (p.colors.isNotEmpty) ...[
              const SizedBox(height: MmSpace.s3),
              Text.rich(
                TextSpan(
                  children: [
                    const TextSpan(
                      text: 'Couleur',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    TextSpan(text: ' : ${_color ?? ''}'),
                  ],
                ),
              ),
              const SizedBox(height: MmSpace.s2),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  for (final c in p.colors)
                    Semantics(
                      button: true,
                      selected: c.name == _color,
                      label: 'Couleur ${c.name}',
                      excludeSemantics: true,
                      child: InkWell(
                        key: ValueKey('edit-color-${c.name}'),
                        customBorder: const CircleBorder(),
                        onTap: () => setState(() {
                          _color = c.name;
                          // Taille gardée si elle existe dans la nouvelle couleur, sinon la première disponible.
                          if (_size != null && !p.isSizeAvailable(_size!, color: c.name)) {
                            _size = p.sizes.where((s) => p.isSizeAvailable(s, color: c.name)).firstOrNull ?? _size;
                          }
                        }),
                        child: Column(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(3),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: c.name == _color ? MmColors.primary : MmColors.border,
                                  width: c.name == _color ? 2 : 1,
                                ),
                              ),
                              child: ColorDot(hex: c.hex, size: 36),
                            ),
                            const SizedBox(height: 2),
                            Text(c.name, style: const TextStyle(fontSize: 11)),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ],
            if (p.sizes.isNotEmpty) ...[
              const SizedBox(height: MmSpace.s3),
              Text.rich(
                TextSpan(
                  children: [
                    const TextSpan(
                      text: 'Taille',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    TextSpan(text: ' : ${_size ?? ''}'),
                  ],
                ),
              ),
              const SizedBox(height: MmSpace.s2),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final s in p.sizes)
                    _SizeChoice(
                      key: ValueKey('edit-size-$s'),
                      label: s,
                      selected: s == _size,
                      available: !unavailable.contains(s),
                      onTap: () => setState(() => _size = s),
                    ),
                ],
              ),
              if (unavailable.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  '${unavailable.join(', ').replaceFirst(RegExp(r', (?=[^,]*$)'), ' et ')} '
                  'indisponible${unavailable.length > 1 ? 's' : ''}${_color != null ? ' en $_color' : ''}',
                  style: muted,
                ),
              ],
            ],
            const SizedBox(height: MmSpace.s3),
            Row(
              children: [
                const Expanded(
                  child: Text('Quantité', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
                QuantityStepper(
                  key: const ValueKey('edit-qty'),
                  value: qty,
                  max: maxQty < 1 ? 1 : maxQty,
                  onChanged: (q) => setState(() => _qty = q),
                ),
              ],
            ),
            if (maxQty < 999 && qty >= maxQty && available != null) ...[
              const SizedBox(height: 4),
              Text('Plus que $maxQty en stock pour cet article.', style: muted?.copyWith(color: MmColors.discount)),
            ],
            const Divider(height: 24),
            Row(
              children: [
                Expanded(child: Text('Nouveau prix de la ligne', style: muted)),
                Text(
                  price == null ? '—' : fcfa(price.current * qty),
                  key: const ValueKey('edit-line-total'),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ],
            ),
            const SizedBox(height: MmSpace.s3),
            PillButton(
              key: const ValueKey('edit-save'),
              label: 'Enregistrer',
              onPressed: usable && price != null
                  ? () => Navigator.pop(context, ItemEditLines([(variantId: variant.id, quantity: qty)]))
                  : null,
            ),
            if (!usable)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('Cette combinaison n’est pas disponible.', style: muted, textAlign: TextAlign.center),
              ),
            TextButton.icon(
              key: const ValueKey('edit-remove'),
              style: TextButton.styleFrom(foregroundColor: MmColors.error),
              onPressed: () => Navigator.pop(context, const ItemEditRemove()),
              icon: const Icon(Icons.delete_outline),
              label: const Text('Retirer de la commande'),
            ),
          ],
        ),
      ),
    );
  }
}

class _SizeChoice extends StatelessWidget {
  const _SizeChoice({
    required this.label,
    required this.selected,
    required this.available,
    required this.onTap,
    super.key,
  });

  final String label;
  final bool selected;
  final bool available;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    enabled: available,
    label: available ? 'Taille $label' : 'Taille $label, indisponible',
    excludeSemantics: true,
    child: InkWell(
      borderRadius: BorderRadius.circular(MmRadius.md),
      onTap: available ? onTap : null,
      child: Container(
        constraints: const BoxConstraints(minWidth: 52, minHeight: 42),
        padding: const EdgeInsets.symmetric(horizontal: MmSpace.s3),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? MmColors.ink : (available ? MmColors.tile : MmColors.surfaceMuted),
          borderRadius: BorderRadius.circular(MmRadius.md),
          border: Border.all(color: selected ? MmColors.ink : (available ? MmColors.border : MmColors.surfaceMuted)),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? Colors.white : (available ? MmColors.ink : MmColors.disabled),
          ),
        ),
      ),
    ),
  );
}

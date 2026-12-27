import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/tokens.g.dart';
import '../../catalog/domain/shop_models.dart';
import '../../catalog/presentation/shop/choice_picker.dart';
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

/// Libellé des choix d'une ligne (« 512 Go · 12 Go · Noir », « Noir · M ») ; vide pour un article sans option.
String colorSizeLabel(CartLine l) =>
    l.choiceLabel ?? [l.colorName, l.size].whereType<String>().where((s) => s.isNotEmpty).join(' · ');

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
  /// Valeurs de la ligne, reprises de sa combinaison (B72).
  late Map<String, String> _chosen = () {
    final id = widget.item.lines.first.variantId;
    final v = widget.product.variants.where((v) => v.id == id).firstOrNull;
    return v == null ? <String, String>{} : widget.product.selectionOf(v);
  }();
  late int _qty = widget.item.quantity;

  ShopVariant? get _variant {
    final p = widget.product;
    final sel = defaultChoices(p, _chosen);
    return missingChoice(p, sel) == null ? p.variantForChoices(sel) : null;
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
            if (p.choiceList.isNotEmpty) ...[
              const SizedBox(height: MmSpace.s3),
              ChoicePicker(
                product: p,
                selection: defaultChoices(p, _chosen),
                keyPrefix: 'edit',
                swatchNames: true,
                onChanged: (next) => setState(() => _chosen = next),
              ),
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

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/tokens.g.dart';
import '../../cart/data/cart_repository.dart';
import '../../cart/presentation/cart_page.dart' show cartProvider, cartRepositoryProvider;
import '../../cart/presentation/item_edit_sheet.dart';
import '../../catalog/data/catalog_repository.dart';
import '../../catalog/presentation/shop/shop_providers.dart';
import '../../catalog/presentation/shop/shop_widgets.dart' show CatalogImage;
import '../../pricing/data/pricing_repository.dart' show fcfa;
import '../../pricing/presentation/quote_widgets.dart' show QuantityStepper;

/// Articles modifiables sur l'écran « Valider la commande » (maquettes VC, validées le 17/12/2026) : retirer
/// (avec « Annuler »), changer la quantité, la couleur ou la taille. Chaque changement modifie le panier ; les prix
/// viennent du serveur.
class CheckoutItems extends ConsumerStatefulWidget {
  const CheckoutItems({required this.cart, required this.onAddMore, super.key});

  final Cart cart;
  final VoidCallback onAddMore;

  @override
  ConsumerState<CheckoutItems> createState() => _CheckoutItemsState();
}

class _CheckoutItemsState extends ConsumerState<CheckoutItems> {
  bool _busy = false;

  Future<bool> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
      ref.invalidate(cartProvider);
      return true;
    } on CatalogFailure catch (e) {
      if (mounted) MmToast.show(context, e.message, kind: MmBannerKind.error);
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove(CartItem item) async {
    final repo = ref.read(cartRepositoryProvider);
    final lines = [for (final l in item.lines) (variantId: l.variantId, quantity: l.quantity)];
    final shopItem = item.creationVersionId == null && item.templateVersionId == null;
    if (!await _run(() => repo.remove(item.id)) || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('« ${item.productName} » retiré de la commande.'),
          behavior: SnackBarBehavior.floating,
          action: shopItem
              ? SnackBarAction(
                  label: 'Annuler',
                  textColor: MmColors.primary,
                  onPressed: () => _run(() => repo.addArticle(productId: item.productId, lines: lines)),
                )
              : null,
        ),
      );
  }

  Future<void> _edit(CartItem item) async {
    final product = ref.read(shopCatalogProvider).value?.productById(item.productId);
    if (product == null) return;
    final r = await showItemEditSheet(context, item, product);
    if (!mounted) return;
    switch (r) {
      case ItemEditRemove():
        await _remove(item);
      case ItemEditLines(:final lines):
        await _run(() => ref.read(cartRepositoryProvider).update(item.id, lines: lines));
      case null:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.cart.items.fold<int>(0, (n, i) => n + i.quantity);
    final catalog = ref.watch(shopCatalogProvider).value;
    return MmTile(
      title: 'Articles ($count)',
      icon: Icons.shopping_bag_outlined,
      children: [
        for (final item in widget.cart.items)
          _ItemRow(
            key: ValueKey('checkout-item-${item.id}'),
            item: item,
            thumbPath: catalog?.productById(item.productId)?.thumbPath,
            busy: _busy,
            editable: item.creationVersionId == null && item.templateVersionId == null && item.lines.length == 1,
            onRemove: () => _remove(item),
            onEdit: () => _edit(item),
            onQuantity: (q) => _run(
              () => ref
                  .read(cartRepositoryProvider)
                  .update(item.id, lines: [(variantId: item.lines.single.variantId, quantity: q)]),
            ),
          ),
        const Divider(height: 1),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const ValueKey('checkout-add-more'),
            onPressed: widget.onAddMore,
            icon: const Icon(Icons.add),
            label: const Text('Ajouter d’autres articles'),
          ),
        ),
      ],
    );
  }
}

class _ItemRow extends ConsumerWidget {
  const _ItemRow({
    required this.item,
    required this.thumbPath,
    required this.busy,
    required this.editable,
    required this.onRemove,
    required this.onEdit,
    required this.onQuantity,
    super.key,
  });

  final CartItem item;
  final String? thumbPath;
  final bool busy;
  final bool editable;
  final VoidCallback onRemove;
  final VoidCallback onEdit;
  final ValueChanged<int> onQuantity;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final q = item.quote;
    final old = q == null || q.promoSavingsFcfa <= 0 ? null : q.totalFcfa + q.promoSavingsFcfa;
    final display = shopDisplay(ref);
    final available = editable && display.limitToStock ? ref.watch(availableStockProvider(item.productId)).value : null;
    final maxQty = display.maxQuantity(available);
    final atMax = editable && maxQty < 999 && item.quantity >= maxQty;
    final chip = editable
        ? colorSizeLabel(item.lines.single)
        : [for (final l in item.lines) '${colorSizeLabel(l)} × ${l.quantity}'].join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              width: 76,
              height: 76,
              child: ColoredBox(
                color: MmColors.surfaceMuted,
                child: CatalogImage(path: thumbPath, decodeWidth: 200, zoomTitle: item.productName),
              ),
            ),
          ),
          const SizedBox(width: MmSpace.s3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(item.title, style: text.bodyMedium, maxLines: 2, overflow: TextOverflow.ellipsis),
                    ),
                    SizedBox(
                      width: 36,
                      height: 36,
                      child: IconButton(
                        padding: EdgeInsets.zero,
                        tooltip: 'Retirer ${item.productName}',
                        icon: const Icon(Icons.delete_outline, size: 20),
                        onPressed: busy ? null : onRemove,
                      ),
                    ),
                  ],
                ),
                InkWell(
                  key: ValueKey('checkout-edit-${item.id}'),
                  borderRadius: BorderRadius.circular(8),
                  onTap: busy || !editable ? null : onEdit,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                    decoration: BoxDecoration(color: MmColors.surfaceMuted, borderRadius: BorderRadius.circular(8)),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            chip,
                            style: text.bodySmall?.copyWith(color: MmColors.ink, fontWeight: FontWeight.w600),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (editable) const Icon(Icons.expand_more, size: 16, color: MmColors.ink),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: q == null
                          ? Text(
                              item.error ?? 'Prix indisponible',
                              style: text.bodySmall?.copyWith(color: MmColors.error),
                            )
                          : Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(
                                    text: fcfa(q.totalFcfa),
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      color: old != null ? MmColors.discount : MmColors.ink,
                                    ),
                                  ),
                                  if (old != null)
                                    TextSpan(
                                      text: '  ${fcfa(old)}',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: MmColors.inkMuted,
                                        decoration: TextDecoration.lineThrough,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                    ),
                    if (editable)
                      QuantityStepper(
                        key: ValueKey('checkout-qty-${item.id}'),
                        value: item.quantity,
                        max: maxQty < 1 ? 1 : maxQty,
                        onChanged: busy ? null : onQuantity,
                      ),
                  ],
                ),
                if (atMax && available != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'Plus que $maxQty en stock pour cet article.',
                      style: text.bodySmall?.copyWith(color: MmColors.discount),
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

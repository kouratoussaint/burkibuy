import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/tokens.g.dart';
import '../../catalog/data/catalog_repository.dart';
import '../../catalog/domain/shop_models.dart';
import '../../catalog/presentation/shop/shop_providers.dart';
import '../../orders/presentation/checkout_page.dart';
import '../../orders/presentation/my_orders_section.dart';
import '../../pricing/data/pricing_repository.dart' show fcfa;
import '../../pricing/data/quote_repository.dart';
import '../../pricing/presentation/quote_widgets.dart';
import '../data/cart_repository.dart';

final cartRepositoryProvider = Provider<CartRepository>((ref) => CartRepository(ref.watch(supabaseClientProvider)));
final cartProvider = FutureProvider.autoDispose<Cart>((ref) => ref.watch(cartRepositoryProvider).get());

/// Écran Panier (lot 6.3), ouvert après un ajout.
class CartPage extends StatelessWidget {
  const CartPage({super.key});

  static const route = '/panier';

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Panier')),
    body: const CartView(),
  );
}

/// Contenu du panier, aussi affiché dans l'onglet Commandes. Les prix viennent du serveur.
class CartView extends ConsumerStatefulWidget {
  const CartView({super.key, this.title});

  /// Titre de page (onglet Commandes) ; absent sous une barre d'application.
  final String? title;

  @override
  ConsumerState<CartView> createState() => _CartViewState();
}

class _CartViewState extends ConsumerState<CartView> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() action, {String? done}) async {
    setState(() => _busy = true);
    try {
      await action();
      ref.invalidate(cartProvider);
      if (done != null && mounted) MmToast.show(context, done, kind: MmBannerKind.success);
    } on CatalogFailure catch (e) {
      if (mounted) MmToast.show(context, e.message, kind: MmBannerKind.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = text.bodySmall?.copyWith(color: MmColors.inkMuted);
    final cart = ref.watch(cartProvider);
    final repo = ref.read(cartRepositoryProvider);
    return RefreshIndicator(
      color: MmColors.primary,
      onRefresh: () => ref.refresh(cartProvider.future),
      child: ListView(
        padding: const EdgeInsets.all(MmSizes.pageGutter),
        children: [
          if (widget.title != null) ...[
            Text(widget.title!, style: text.headlineMedium),
            const SizedBox(height: MmSpace.s4),
          ],
          switch (cart) {
            AsyncError(:final error) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                MmBanner(
                  kind: MmBannerKind.error,
                  message: error is CatalogFailure ? error.message : 'Chargement du panier impossible.',
                ),
                TextButton(onPressed: () => ref.invalidate(cartProvider), child: const Text('Réessayer')),
              ],
            ),
            AsyncData(:final value) when value.items.isEmpty => MmTile(
              title: 'Panier',
              icon: Icons.shopping_bag_outlined,
              children: [
                const Text('Votre panier est vide.'),
                Text('Ajoutez une création depuis son aperçu, ou un modèle avec « Commander ».', style: muted),
              ],
            ),
            AsyncData(:final value) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final item in value.items) ...[
                  _CartItemTile(
                    key: ValueKey(item.id),
                    item: item,
                    busy: _busy,
                    onRemove: () => _run(() => repo.remove(item.id), done: 'Article retiré du panier.'),
                    onTechnique: (zone, code) => _run(
                      () => repo.update(item.id, lines: _linesOf(item), techniques: {...item.techniques, zone: code}),
                    ),
                    onQuantities: () => _editQuantities(item),
                  ),
                  const SizedBox(height: MmSpace.s3),
                ],
                _CartSummary(cart: value),
              ],
            ),
            _ => const Padding(
              padding: EdgeInsets.all(MmSpace.s6),
              child: Center(child: CircularProgressIndicator(color: MmColors.primary)),
            ),
          },
          if (widget.title != null) ...[const SizedBox(height: MmSpace.s4), const MyOrdersSection()],
        ],
      ),
    );
  }

  static List<QuoteLine> _linesOf(CartItem item) => [
    for (final l in item.lines) (variantId: l.variantId, quantity: l.quantity),
  ];

  Future<void> _editQuantities(CartItem item) async {
    final product = ref.read(shopCatalogProvider).value?.productById(item.productId);
    final lines = await showModalBottomSheet<List<QuoteLine>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: MmColors.tile,
      builder: (_) => _QuantitiesSheet(item: item, product: product),
    );
    if (lines == null) return;
    await _run(() => ref.read(cartRepositoryProvider).update(item.id, lines: lines), done: 'Quantités mises à jour.');
  }
}

class _CartItemTile extends StatelessWidget {
  const _CartItemTile({
    super.key,
    required this.item,
    required this.busy,
    required this.onRemove,
    required this.onTechnique,
    required this.onQuantities,
  });

  final CartItem item;
  final bool busy;
  final VoidCallback onRemove;
  final void Function(String zoneCode, String technique) onTechnique;
  final VoidCallback onQuantities;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = text.bodySmall?.copyWith(color: MmColors.inkMuted);
    return MmTile(
      title: item.title,
      icon: item.creationVersionId != null ? Icons.brush_outlined : Icons.style_outlined,
      trailing: IconButton(
        tooltip: 'Retirer du panier',
        icon: const Icon(Icons.delete_outline),
        onPressed: busy ? null : onRemove,
      ),
      children: [
        Text(
          [
            item.productName,
            if (item.creationVersionId != null)
              'ma création'
            else if (item.templateVersionId != null)
              'modèle tel quel',
          ].join(' · '),
          style: muted,
        ),
        const SizedBox(height: MmSpace.s2),
        Text([for (final l in item.lines) '${l.label} × ${l.quantity}'].join(' · '), style: text.bodyMedium),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            icon: const Icon(Icons.straighten),
            label: const Text('Tailles et quantités'),
            onPressed: busy ? null : onQuantities,
          ),
        ),
        for (final z in item.zones)
          if (z.techniques.length > 1)
            DropdownButtonFormField<String>(
              key: ValueKey('technique-${item.id}-${z.zoneCode}'),
              initialValue: z.techniques.any((t) => t.code == item.techniques[z.zoneCode])
                  ? item.techniques[z.zoneCode]
                  : null,
              isExpanded: true,
              decoration: InputDecoration(labelText: 'Technique · ${z.zoneName}'),
              items: [for (final t in z.techniques) DropdownMenuItem(value: t.code, child: Text(t.name))],
              onChanged: busy
                  ? null
                  : (code) {
                      if (code != null && code != item.techniques[z.zoneCode]) onTechnique(z.zoneCode, code);
                    },
            )
          else if (z.techniques.isNotEmpty)
            Text('Technique · ${z.zoneName} : ${z.techniques.single.name}', style: muted),
        const SizedBox(height: MmSpace.s3),
        if (item.quote case final quote?)
          QuoteBreakdown(quote: quote, showSample: false)
        else
          MmBanner(kind: MmBannerKind.warning, message: item.error ?? 'Prix indisponible pour cette ligne.'),
      ],
    );
  }
}

class _CartSummary extends StatelessWidget {
  const _CartSummary({required this.cart});

  final Cart cart;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = text.bodySmall?.copyWith(color: MmColors.inkMuted);
    return MmTile(
      highlighted: true,
      children: [
        if (cart.isSample) ...[
          const MmBanner(kind: MmBannerKind.warning, message: sampleTariffMessage),
          const SizedBox(height: MmSpace.s3),
        ],
        Row(
          children: [
            Expanded(child: Text('Total du panier', style: text.titleMedium)),
            Text(fcfa(cart.totalFcfa), style: text.titleLarge),
          ],
        ),
        if (!cart.complete) Text('Certaines lignes ne peuvent pas être chiffrées : voir le motif.', style: muted),
        Text('Livraison calculée à la commande.', style: muted),
        const SizedBox(height: MmSpace.s3),
        MmButton(
          label: 'Commander',
          icon: Icons.arrow_forward,
          onPressed: cart.complete ? () => context.push(CheckoutPage.route) : null,
        ),
      ],
    );
  }
}

/// Répartition des quantités entre les variantes disponibles (tailles, M3).
class _QuantitiesSheet extends StatefulWidget {
  const _QuantitiesSheet({required this.item, required this.product});

  final CartItem item;
  final ShopProduct? product;

  @override
  State<_QuantitiesSheet> createState() => _QuantitiesSheetState();
}

class _QuantitiesSheetState extends State<_QuantitiesSheet> {
  late final Map<String, int> _qty = {for (final l in widget.item.lines) l.variantId: l.quantity};

  /// Variantes proposées : celles de la ligne, puis les autres variantes disponibles de la même couleur.
  List<({String id, String label})> get _options {
    final inCart = widget.item.lines;
    final colors = inCart.map((l) => l.colorName).toSet();
    final others =
        (widget.product?.variants ?? const <ShopVariant>[])
            .where((v) => v.available && !inCart.any((l) => l.variantId == v.id) && colors.contains(v.colorName))
            .toList()
          ..sort((a, b) => a.position.compareTo(b.position));
    String label(String? size, String? color) {
      final parts = [size, color].whereType<String>().where((s) => s.isNotEmpty).toList();
      return parts.isEmpty ? 'Article' : parts.join(' · ');
    }

    return [
      for (final l in inCart) (id: l.variantId, label: l.label),
      for (final v in others) (id: v.id, label: label(v.size, v.colorName)),
    ];
  }

  int get _total => _qty.values.fold(0, (n, q) => n + q);

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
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
            Text('Tailles et quantités', style: text.titleLarge),
            Text(
              'Répartissez les articles entre les tailles. Le prix est recalculé par MON MOOD.',
              style: text.bodySmall?.copyWith(color: MmColors.inkMuted),
            ),
            const SizedBox(height: MmSpace.s3),
            for (final o in _options)
              Row(
                children: [
                  Expanded(child: Text(o.label, style: text.bodyLarge)),
                  QuantityStepper(
                    key: ValueKey('qty-${o.id}'),
                    value: _qty[o.id] ?? 0,
                    min: 0,
                    onChanged: (q) => setState(() => _qty[o.id] = q),
                  ),
                ],
              ),
            const SizedBox(height: MmSpace.s3),
            MmButton(
              label: 'Valider ($_total article${_total > 1 ? 's' : ''})',
              onPressed: _total == 0
                  ? null
                  : () => Navigator.pop(context, [
                      for (final o in _options)
                        if ((_qty[o.id] ?? 0) > 0) (variantId: o.id, quantity: _qty[o.id]!),
                    ]),
            ),
          ],
        ),
      ),
    );
  }
}

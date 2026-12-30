import '../../../design_system/components/mm_tone.dart';
import '../data/cart_rules.dart';
import '../../admin/presentation/peek.dart';

import 'package:flutter/services.dart';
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
import '../../catalog/presentation/shop/shop_widgets.dart' show CatalogImage;
import '../../orders/presentation/checkout_page.dart';
import '../../orders/data/order_shop.dart';
import '../../orders/presentation/order_parts.dart';
import '../../orders/presentation/order_tracking_widgets.dart' show friendlyDay;
import '../../profile/data/profile_repository.dart' show Address;
import '../../profile/presentation/profile_providers.dart' show addressesProvider, shoppingPreferencesProvider;
import '../../shops/presentation/public_shop_page.dart' show PublicShopPage;
import '../../pricing/data/quote_repository.dart';
import '../../pricing/presentation/quote_widgets.dart';
import 'item_edit_sheet.dart';
import '../data/cart_repository.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../home/presentation/home_shell_page.dart';

final cartRepositoryProvider = Provider<CartRepository>((ref) => CartRepository(ref.watch(supabaseClientProvider)));
final cartProvider = FutureProvider.autoDispose<Cart>((ref) {
  ref.watch(currentUserIdProvider);
  return ref.watch(cartRepositoryProvider).get();
});

/// Écran Panier (maquette KM-Panier, 27/12/2026) : ouvert par l'icône du haut de chaque écran ou après un ajout.
class CartPage extends ConsumerWidget {
  const CartPage({super.key});

  static const route = '/panier';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = ref.watch(cartProvider).value?.items.length ?? 0;
    return Scaffold(
      backgroundColor: MmColors.surfaceMuted,
      appBar: AppBar(
        title: Text(n == 0 ? 'Panier' : 'Panier ($n)'),
        backgroundColor: MmColors.primary,
        foregroundColor: MmColors.onPrimary,
        surfaceTintColor: Colors.transparent,
        systemOverlayStyle: SystemUiOverlayStyle.light,
      ),
      body: CartView(onBrowse: () => openProducts(context, ref)),
    );
  }
}

/// Icône du panier en haut à droite des écrans principaux, avec le nombre d'articles (design mixte du 27/12/2026).
class CartButton extends ConsumerWidget {
  const CartButton({super.key, this.color = MmColors.onPrimary, this.background});

  final Color color;

  /// Fond de l'icône (pastille claire sur un en-tête blanc).
  final Color? background;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = ref.watch(cartProvider).value?.items.length ?? 0;
    return IconButton(
      key: const ValueKey('cart-button'),
      tooltip: n == 0 ? 'Panier' : 'Panier, $n article${n > 1 ? 's' : ''}',
      style: background == null
          ? null
          : IconButton.styleFrom(
              backgroundColor: background,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
      onPressed: () => context.push(CartPage.route),
      icon: Badge(
        isLabelVisible: n > 0,
        label: Text(n > 99 ? '99+' : '$n', style: const TextStyle(fontWeight: FontWeight.w700)),
        backgroundColor: MmColors.brandYellow,
        textColor: MmColors.ink,
        child: Icon(Icons.shopping_cart_outlined, color: color),
      ),
    );
  }
}

/// Contenu du panier, aussi affiché dans l'onglet Panier. Les prix viennent du serveur.
class CartView extends ConsumerStatefulWidget {
  const CartView({super.key, this.title, this.onBrowse});

  /// Titre de page (onglet Panier) ; absent sous une barre d'application.
  final String? title;

  /// Panier vide : ouvrir la boutique.
  final VoidCallback? onBrowse;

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
    final value = cart.value;
    final catalog = ref.watch(shopCatalogProvider).value;
    final savings = value == null ? 0 : value.items.fold<int>(0, (n, i) => n + (i.quote?.promoSavingsFcfa ?? 0));
    final addresses = ref.watch(addressesProvider).value ?? const <Address>[];
    final city =
        (addresses.where((a) => a.isDefault).firstOrNull ?? addresses.firstOrNull)?.city ??
        ref.watch(shoppingPreferencesProvider).value?.city;
    final articles = value == null ? 0 : value.items.fold<int>(0, (n, i) => n + i.quantity);
    // Design A (D21) : articles sur cartes blanches, économie des promotions, total et « Commander » fixés en bas.
    return ColoredBox(
      color: MmColors.surfaceMuted,
      child: Column(
        children: [
          Expanded(
            child: RefreshIndicator(
              color: MmColors.primary,
              onRefresh: () => ref.refresh(cartProvider.future),
              child: ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  if (widget.title != null) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(2, 0, 2, MmSpace.s3),
                      child: Text(
                        articles > 0 ? '${widget.title} ($articles)' : widget.title!,
                        style: text.headlineSmall,
                      ),
                    ),
                  ],
                  switch (cart) {
                    AsyncError(:final error) => MmErrorState(
                      message: mmErrorMessage(error, 'Chargement du panier impossible.'),
                      offline: mmIsOffline(error),
                      onRetry: () => ref.invalidate(cartProvider),
                    ),
                    AsyncData(:final value) when value.items.isEmpty => MmEmptyState(
                      icon: Icons.shopping_cart_outlined,
                      title: 'Votre panier est vide',
                      message: 'Parcourez les produits et ajoutez vos articles préférés.',
                      actionLabel: widget.onBrowse == null ? null : 'Voir les produits',
                      onAction: widget.onBrowse,
                    ),
                    AsyncData(:final value) => Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (value.isSample) ...[
                          const MmBanner(kind: MmBannerKind.warning, message: sampleTariffMessage),
                          const SizedBox(height: MmSpace.s3),
                        ],
                        if (value.groups.length > 1)
                          Padding(
                            padding: const EdgeInsets.only(bottom: MmSpace.s3),
                            child: Text(
                              '$articles articles chez ${value.groups.length} vendeurs. '
                              'Une seule commande, une livraison par vendeur.',
                              style: muted,
                            ),
                          ),
                        for (final group in value.groups) ...[
                          MmTile(
                            key: ValueKey('cart-${group.shop.id}'),
                            children: [
                              ShopHeader(
                                name: group.shop.name,
                                shopId: group.shop.id,
                                logoPath: group.shop.logoPath,
                                subtitle: group.shop.city,
                                trailing: group.shop.verified && !group.shop.isPlatform
                                    ? const MmStatusPill(label: 'Vérifiée', kind: MmPillKind.ok)
                                    : null,
                              ),
                              _ShopRules(rules: value.rules, group: group, city: city),
                              for (final item in group.items)
                                if (item.creationVersionId == null && item.templateVersionId == null)
                                  _ShopItemCard(
                                    key: ValueKey(item.id),
                                    item: item,
                                    thumbPath: catalog?.productById(item.productId)?.thumbPath,
                                    busy: _busy,
                                    onRemove: () => _run(() => repo.remove(item.id), done: 'Article retiré du panier.'),
                                    onQuantity: (q) => _run(
                                      () => repo.update(
                                        item.id,
                                        lines: [(variantId: item.lines.single.variantId, quantity: q)],
                                      ),
                                    ),
                                    onQuantities: () => _editQuantities(item),
                                  )
                                else
                                  _CartItemTile(
                                    key: ValueKey(item.id),
                                    item: item,
                                    busy: _busy,
                                    onRemove: () => _run(() => repo.remove(item.id), done: 'Article retiré du panier.'),
                                    onTechnique: (zone, code) => _run(
                                      () => repo.update(
                                        item.id,
                                        lines: _linesOf(item),
                                        techniques: {...item.techniques, zone: code},
                                      ),
                                    ),
                                    onQuantities: () => _editQuantities(item),
                                  ),
                              const Divider(height: 1, color: MmColors.border),
                              _DeliveryLine(
                                shop: group.shop,
                                city: city,
                                offered: value.rules.missingFree(city, group.totalFcfa) == 0,
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                        ],
                        if (savings > 0)
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: MmColors.success.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(MmRadius.lg),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.local_offer_outlined, size: 20, color: MmColors.ink),
                                const SizedBox(width: MmSpace.s2),
                                Expanded(
                                  child: Text.rich(
                                    TextSpan(
                                      children: [
                                        const TextSpan(text: 'Vous économisez '),
                                        TextSpan(
                                          text: mmF(savings),
                                          style: const TextStyle(fontWeight: FontWeight.w700),
                                        ),
                                        const TextSpan(text: ' grâce aux promotions.'),
                                      ],
                                    ),
                                    style: text.bodyMedium,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (!value.complete)
                          Padding(
                            padding: const EdgeInsets.only(top: MmSpace.s2),
                            child: Text(
                              'Certaines lignes ne peuvent pas être chiffrées : voir le motif.',
                              style: muted,
                            ),
                          ),
                      ],
                    ),
                    _ => const MmListSkeleton(rows: 3, padding: EdgeInsets.zero),
                  },
                ],
              ),
            ),
          ),
          if (value != null && value.items.isNotEmpty) _CartBar(cart: value, city: city),
        ],
      ),
    );
  }

  static List<QuoteLine> _linesOf(CartItem item) => [
    for (final l in item.lines) (variantId: l.variantId, quantity: l.quantity),
  ];

  Future<void> _editQuantities(CartItem item) async {
    final product = ref.read(shopCatalogProvider).value?.productById(item.productId);
    // Article de la boutique à une combinaison : couleur, taille et quantité (maquette VC-M-Modifier, 17/12/2026).
    if (product != null && item.lines.length == 1 && item.creationVersionId == null && item.templateVersionId == null) {
      final r = await showItemEditSheet(context, item, product);
      if (!mounted) return;
      switch (r) {
        case ItemEditRemove():
          await _run(() => ref.read(cartRepositoryProvider).remove(item.id), done: 'Article retiré du panier.');
        case ItemEditLines(:final lines):
          await _run(() => ref.read(cartRepositoryProvider).update(item.id, lines: lines), done: 'Article modifié.');
        case null:
          break;
      }
      return;
    }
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
        PeekName(
          type: PeekType.product,
          id: item.productId,
          side: PeekSide.client,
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

/// Jour d'arrivée et frais de la livraison d'un vendeur, pour la ville de l'adresse par défaut.
class _DeliveryLine extends ConsumerWidget {
  const _DeliveryLine({required this.shop, required this.city, this.offered = false});

  final bool offered;

  final OrderShop shop;
  final String? city;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = city;
    final lead = ref.watch(deliveryLeadProvider).value;
    final fee = c == null ? null : ref.watch(deliveryFeeProvider(c));
    final unavailable = fee != null && fee.hasError;
    final text = c == null
        ? 'Livraison selon votre ville'
        : unavailable
        ? 'Livraison indisponible à $c'
        : lead == null
        ? 'Livraison à $c'
        : 'Livré ${friendlyDay(estimatedArrival(c, lead.byCity, lead.fallback, shopCity: shop.city))} à $c';
    return Row(
      children: [
        const Icon(Icons.local_shipping_outlined, size: 20, color: MmColors.primary),
        const SizedBox(width: 10),
        Expanded(child: Text(text)),
        if (fee?.value case final v? when !unavailable)
          Text(offered ? 'Offerte' : mmF(v), style: const TextStyle(fontWeight: FontWeight.w700)),
      ],
    );
  }
}

/// Commande minimum, puis livraison offerte d'une boutique (maquette L5-10).
class _ShopRules extends StatelessWidget {
  const _ShopRules({required this.rules, required this.group, required this.city});

  final CartRules rules;
  final CartGroup group;
  final String? city;

  @override
  Widget build(BuildContext context) {
    final missing = rules.missingMin(group.totalFcfa);
    final free = rules.missingFree(city, group.totalFcfa);
    if (missing == 0 && free == null) return const SizedBox.shrink();
    final (tone, icon) = missing > 0
        ? (MmTone.wait, Icons.schedule_rounded)
        : (MmTone.ok, free == 0 ? Icons.check_rounded : Icons.local_shipping_outlined);
    TextSpan bold(int v) => TextSpan(
      text: mmF(v),
      style: const TextStyle(fontWeight: FontWeight.w700),
    );
    return Container(
      key: ValueKey('rules-${group.shop.id}'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: tone.background, borderRadius: BorderRadius.circular(10)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Row(
            spacing: 10,
            children: [
              Icon(icon, size: 20, color: tone.foreground),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    style: TextStyle(color: missing > 0 ? tone.foreground : MmColors.ink),
                    children: missing > 0
                        ? [
                            TextSpan(text: 'Commande minimum : ${mmF(rules.minShop)}. Il manque '),
                            bold(missing),
                            const TextSpan(text: '.'),
                          ]
                        : free == 0
                        ? const [
                            TextSpan(
                              text: 'Livraison offerte',
                              style: TextStyle(fontWeight: FontWeight.w600),
                            ),
                          ]
                        : [
                            const TextSpan(text: 'Encore '),
                            bold(free!),
                            const TextSpan(text: ' et la livraison est offerte.'),
                          ],
                  ),
                ),
              ),
            ],
          ),
          if (missing == 0 && free! > 0)
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: group.totalFcfa / rules.freeMin!,
                minHeight: 8,
                color: MmColors.primary,
                backgroundColor: Colors.white,
              ),
            ),
          if (missing > 0)
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(backgroundColor: Colors.white),
                onPressed: () => context.push(PublicShopPage.routeFor(group.shop.id)),
                child: const Text('Ajouter un article'),
              ),
            ),
        ],
      ),
    );
  }
}

/// Barre verte fixée en bas (maquette V2-C-Panier) : articles, livraisons, total et « Commander » en jaune.
class _CartBar extends ConsumerWidget {
  const _CartBar({required this.cart, required this.city});

  final Cart cart;
  final String? city;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = cart.groups.length;
    final fee = city == null ? null : ref.watch(deliveryFeeProvider(city!));
    final paid = cart.groups.where((g) => cart.rules.missingFree(city, g.totalFcfa) != 0).length;
    final fees = fee == null || fee.hasError || fee.value == null ? null : fee.value! * paid;
    final tooSmall = cart.tooSmall;
    const small = TextStyle(fontSize: 13, color: MmColors.onPrimary);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      color: MmColors.primary,
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Articles ${mmF(cart.totalFcfa)}', style: small),
                      Text(
                        fees == null && paid > 0
                            ? 'Livraison en plus'
                            : '${n > 1 ? '$n livraisons' : 'Livraison'} ${paid == 0 ? 'offerte${n > 1 ? 's' : ''}' : mmF(fees!)}',
                        style: small,
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    const Text('Total', style: small),
                    Text(
                      mmF(cart.totalFcfa + (fees ?? 0)),
                      key: const ValueKey('cart-total'),
                      style: const TextStyle(
                        fontFamily: MmFonts.heading,
                        fontSize: 24,
                        height: 1.2,
                        fontWeight: FontWeight.w700,
                        color: MmColors.highlight,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (tooSmall.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  'Complétez ou retirez ${[for (final g in tooSmall) g.shop.name].join(', ')} pour commander.',
                  key: const ValueKey('cart-too-small'),
                  style: small,
                ),
              ),
            FilledButton(
              key: const ValueKey('cart-order'),
              style: FilledButton.styleFrom(
                backgroundColor: MmColors.brandYellow,
                foregroundColor: MmColors.ink,
                disabledBackgroundColor: MmColors.border,
                disabledForegroundColor: MmColors.inkMuted,
                minimumSize: const Size.fromHeight(52),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(MmRadius.md)),
                textStyle: const TextStyle(fontFamily: MmFonts.heading, fontSize: 16, fontWeight: FontWeight.w600),
              ),
              onPressed: cart.complete && tooSmall.isEmpty ? () => context.push(CheckoutPage.route) : null,
              child: const Text('Commander'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Article de la boutique dans le panier (design A) : photo, nom, variante, prix, quantité, retrait.
class _ShopItemCard extends StatelessWidget {
  const _ShopItemCard({
    super.key,
    required this.item,
    required this.thumbPath,
    required this.busy,
    required this.onRemove,
    required this.onQuantity,
    required this.onQuantities,
  });

  final CartItem item;
  final String? thumbPath;
  final bool busy;
  final VoidCallback onRemove;
  final ValueChanged<int> onQuantity;
  final VoidCallback onQuantities;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final single = item.lines.length == 1;
    final variants = item.lines.every((l) => colorSizeLabel(l).isEmpty)
        ? ''
        : [for (final l in item.lines) single ? colorSizeLabel(l) : '${colorSizeLabel(l)} × ${l.quantity}'].join(' · ');
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            width: 76,
            height: 76,
            child: ColoredBox(
              color: MmColors.surfaceMuted,
              child: CatalogImage(path: thumbPath, decodeWidth: 200, zoomTitle: item.title),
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
                      tooltip: 'Retirer du panier',
                      icon: const Icon(Icons.delete_outline, size: 20),
                      onPressed: busy ? null : onRemove,
                    ),
                  ),
                ],
              ),
              if (variants.isNotEmpty)
                InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: busy ? null : onQuantities,
                  child: Container(
                    margin: const EdgeInsets.only(top: 2),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(color: MmColors.surfaceMuted, borderRadius: BorderRadius.circular(6)),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            variants,
                            style: text.bodySmall?.copyWith(color: MmColors.ink),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const Icon(Icons.expand_more, size: 16, color: MmColors.ink),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: item.quote == null
                        ? Text(
                            item.error ?? 'Prix indisponible',
                            style: text.bodySmall?.copyWith(color: MmColors.error),
                          )
                        : Align(
                            alignment: Alignment.centerLeft,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                mmF(item.quote!.totalFcfa),
                                maxLines: 1,
                                style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                              ),
                            ),
                          ),
                  ),
                  if (single)
                    QuantityStepper(value: item.lines.single.quantity, max: 999, onChanged: busy ? null : onQuantity),
                ],
              ),
            ],
          ),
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
              'Répartissez les articles entre les tailles. Le prix est recalculé par BurkiBuy.',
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

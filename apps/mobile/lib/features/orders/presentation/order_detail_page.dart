import '../../admin/presentation/peek.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format/date_time.dart';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'payments_widgets.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_text_field.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/tokens.g.dart';
import '../../catalog/data/catalog_repository.dart';
import '../../pricing/data/pricing_repository.dart' show fcfa;
import '../../pricing/presentation/quote_widgets.dart' show sampleTariffMessage;
import '../../notifications/presentation/notifications_page.dart' show notificationsRepositoryProvider;
import '../../reviews/data/reviews_repository.dart';
import '../../reviews/presentation/review_photos_widgets.dart';
import '../../reviews/presentation/review_widgets.dart';
import '../data/orders_repository.dart';
import 'checkout_page.dart';
import 'order_group_page.dart';
import 'order_parts.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../cart/presentation/cart_page.dart';
import '../../catalog/presentation/shop/shop_widgets.dart' show CatalogImage;
import 'order_tracking_widgets.dart';
import '../../payments/mobile_money_widgets.dart';
import '../../returns/returns_widgets.dart';
import '../../auth/presentation/guest_widgets.dart' show requireAccount;

final orderDetailProvider = FutureProvider.autoDispose.family<OrderDetail, String>(
  (ref, id) => ref.watch(ordersRepositoryProvider).detail(id),
);

/// Numéro WhatsApp de l'atelier (M11, réglage public `support.whatsapp_e164`).
final supportWhatsappProvider = FutureProvider.autoDispose<String?>(
  (ref) => ref.watch(notificationsRepositoryProvider).supportWhatsapp(),
);

/// Ouverture d'un lien externe (remplaçable dans les tests).
final externalLinkLauncherProvider = Provider<Future<bool> Function(Uri)>(
  (ref) =>
      (uri) => launchUrl(uri, mode: LaunchMode.externalApplication),
);

/// Lien WhatsApp vers l'atelier avec un message prérempli citant la commande.
Uri whatsappLink(String e164, String orderNumber) => Uri.https('wa.me', '/${e164.replaceAll('+', '')}', {
  'text': 'Bonjour BurkiBuy, je vous contacte au sujet de ma commande $orderNumber.',
});

/// Date et heure (correction du 19/12/2026 : l'heure partout).
String _date(DateTime d, {bool time = true}) => time ? mmDateTime(d) : mmDate(d);

/// Suivi d'une commande (lot 6.5) : frise, historique, articles, remise, totaux ;
/// annulation et demande de modification quand le serveur les permet (M6 en réglage).
class OrderDetailPage extends ConsumerStatefulWidget {
  const OrderDetailPage({super.key, required this.orderId});

  static const route = '/commandes/:id';
  static String routeFor(String id) => '/commandes/$id';

  final String orderId;

  @override
  ConsumerState<OrderDetailPage> createState() => _OrderDetailPageState();
}

class _OrderDetailPageState extends ConsumerState<OrderDetailPage> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() action, String done) async {
    setState(() => _busy = true);
    try {
      await action();
      ref
        ..invalidate(orderDetailProvider(widget.orderId))
        ..invalidate(myOrdersProvider);
      if (mounted) MmToast.show(context, done, kind: MmBannerKind.success);
    } on CatalogFailure catch (e) {
      ref.invalidate(orderDetailProvider(widget.orderId));
      if (mounted) MmToast.show(context, e.message, kind: MmBannerKind.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cancel(OrderDetail o) async {
    // Résultat : null = garder la commande ; sinon le motif (vide si aucun).
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => CancelOrderDialog(
        title: 'Annuler la commande ${o.number} ?',
        message: o.parts > 1
            ? 'Les autres vendeurs continuent. Cette action est définitive.'
            : 'La boutique ne la traitera pas. Cette action est définitive.',
      ),
    );
    if (reason == null) return;
    await _run(
      () => ref.read(ordersRepositoryProvider).cancel(o.id, reason: reason.isEmpty ? null : reason),
      'Commande annulée.',
    );
  }

  Future<void> _contact(String e164, String number) async {
    final opened = await ref.read(externalLinkLauncherProvider)(whatsappLink(e164, number));
    if (!opened && mounted) {
      MmToast.show(context, 'WhatsApp n’a pas pu s’ouvrir. Numéro de BurkiBuy : $e164', kind: MmBannerKind.warning);
    }
  }

  Future<void> _requestChange(OrderDetail o) async {
    final sent = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: MmColors.tile,
      builder: (_) => _ChangeRequestSheet(order: o),
    );
    if (sent ?? false) {
      ref
        ..invalidate(orderDetailProvider(widget.orderId))
        ..invalidate(myOrdersProvider);
      if (mounted) MmToast.show(context, 'Demande envoyée à la boutique.', kind: MmBannerKind.success);
    }
  }

  @override
  Widget build(BuildContext context) {
    final detail = ref.watch(orderDetailProvider(widget.orderId));
    final o = detail.value;
    final whatsapp = ref.watch(supportWhatsappProvider).value;
    return Scaffold(
      backgroundColor: MmColors.surfaceMuted,
      appBar: AppBar(title: Text(o == null ? 'Commande' : 'Commande ${o.number}')),
      bottomNavigationBar: o == null || (whatsapp == null && !o.canCancel && !o.canRequestChange)
          ? null
          : MmActionBar(
              children: [
                if (whatsapp != null) ...[
                  // Design A : bouton vert WhatsApp (texte #111827 sur vert, D2).
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: MmColors.success,
                      foregroundColor: MmColors.onPrimary,
                      minimumSize: const Size.fromHeight(48),
                      textStyle: const TextStyle(
                        fontFamily: MmFonts.heading,
                        fontWeight: FontWeight.w600,
                        fontSize: 15,
                      ),
                    ),
                    icon: const Icon(Icons.chat_outlined),
                    label: const Text('Écrire à BurkiBuy'),
                    onPressed: () => _contact(whatsapp, o.number),
                  ),
                  if (o.canRequestChange) const SizedBox(height: MmSpace.s2),
                ],
                if (o.canRequestChange)
                  MmButton(
                    label: 'Demander une modification',
                    icon: Icons.edit_outlined,
                    variant: MmButtonVariant.secondary,
                    onPressed: _busy ? null : () => _requestChange(o),
                  ),
                if (o.canCancel) ...[
                  const SizedBox(height: MmSpace.s2),
                  MmButton(
                    label: o.parts > 1 ? 'Annuler cette partie' : 'Annuler la commande',
                    variant: MmButtonVariant.text,
                    onPressed: _busy ? null : () => _cancel(o),
                  ),
                ],
              ],
            ),
      body: switch (detail) {
        AsyncError(:final error) when o == null => MmErrorState(
          message: mmErrorMessage(error, 'Chargement impossible.'),
          offline: mmIsOffline(error),
          onRetry: () => ref.invalidate(orderDetailProvider(widget.orderId)),
        ),
        _ when o != null => RefreshIndicator(
          color: MmColors.primary,
          onRefresh: () => ref.refresh(orderDetailProvider(widget.orderId).future),
          child: _OrderView(order: o, busy: _busy, run: _run),
        ),
        _ => const MmListSkeleton(rows: 4),
      },
    );
  }
}

class _OrderView extends ConsumerWidget {
  const _OrderView({required this.order, required this.busy, required this.run});

  final OrderDetail order;
  final bool busy;
  final Future<void> Function(Future<void> Function() action, String done) run;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final muted = text.bodySmall?.copyWith(color: MmColors.inkMuted);
    final o = order;
    final step = orderStepIndex(o.status);
    Widget row(String label, String value, {TextStyle? style}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          Text(value, style: style),
        ],
      ),
    );
    final address = o.address;
    return ListView(
      padding: const EdgeInsets.all(MmSizes.pageGutter),
      children: [
        if (partPaymentNotice(o) case final n?) ...[n, const SizedBox(height: MmSpace.s3)],
        if (o.canConfirmReceipt) ...[
          ReceiptConfirmCard(part: o, onConfirmed: () => ref.invalidate(orderDetailProvider(o.id))),
          const SizedBox(height: MmSpace.s3),
        ],
        if (o.estimatedDeliveryAt != null) ...[OrderEtaBanner(order: o), const SizedBox(height: MmSpace.s3)],
        if (!o.shop.isPlatform || o.parts > 1) ...[
          MmTile(
            key: const ValueKey('order-seller'),
            children: [
              ShopHeader(
                name: o.shop.name,
                shopId: o.shop.id,
                logoPath: o.shop.logoPath,
                subtitle: o.parts > 1
                    ? 'Partie ${o.part} sur ${o.parts} de la commande ${o.groupNumber}'
                    : 'Vend et prépare cette commande',
              ),
              if (o.parts > 1)
                OutlinedButton(
                  key: const ValueKey('whole-order'),
                  style: partButtonStyle,
                  onPressed: () => context.push(OrderGroupPage.routeFor(o.id)),
                  child: const Text('Voir toute la commande'),
                ),
            ],
          ),
          const SizedBox(height: MmSpace.s3),
        ],
        MmTile(
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: step == null ? MmColors.border : MmColors.iconTint,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    orderStatusLabel(o.status),
                    style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(width: MmSpace.s2),
                Expanded(child: Text('passée le ${_date(o.createdAt)}', style: muted)),
              ],
            ),
            if (orderStatusHint(o.status, o.fulfillment) case final hint?) Text(hint, style: text.bodyMedium),
            // Message de la boutique pour l'étape en cours, en plus petit sous le statut.
            if (o.currentMessage case final m?) StepMessageNote(key: const ValueKey('current-message'), message: m),
            const SizedBox(height: MmSpace.s2),
            OrderTimeline(order: o),
          ],
        ),
        if (o.courier case final c?) ...[
          const SizedBox(height: MmSpace.s3),
          CourierCard(firstName: c.firstName, phone: c.phone),
        ],
        const SizedBox(height: MmSpace.s3),
        if (o.changeRequests.isNotEmpty) ...[
          MmTile(
            title: 'Demandes de modification',
            icon: Icons.edit_note,
            children: [
              for (final r in o.changeRequests) ...[
                Text(changeRequestStatusLabel(r.status), style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                Text(r.message),
                if (r.proposedVersionNo != null)
                  Text(
                    'Version ${r.proposedVersionNo} proposée'
                    '${r.priceDeltaFcfa == null ? '' : ' · écart de prix : ${_delta(r.priceDeltaFcfa!)}'}',
                    style: muted,
                  ),
                if (r.decisionNote != null) Text('Réponse : ${r.decisionNote}', style: muted),
                Text(_date(r.createdAt, time: true), style: muted),
                if (r.status == 'pending')
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: busy
                          ? null
                          : () => run(
                              () => ref.read(ordersRepositoryProvider).withdrawChangeRequest(r.id),
                              'Demande retirée.',
                            ),
                      child: const Text('Retirer la demande'),
                    ),
                  ),
                const SizedBox(height: MmSpace.s2),
              ],
            ],
          ),
          const SizedBox(height: MmSpace.s3),
        ],
        MmTile(
          title: 'Articles',
          icon: Icons.shopping_bag_outlined,
          children: [
            for (final i in o.items) ...[
              PeekScope(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: SizedBox.square(
                        dimension: 56,
                        child: ColoredBox(
                          color: MmColors.surfaceMuted,
                          child: CatalogImage(path: o.thumbs[i.id], decodeWidth: 160, zoomTitle: i.title),
                        ),
                      ),
                    ),
                    const SizedBox(width: MmSpace.s3),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: PeekName(
                                    i.title,
                                    type: PeekType.product,
                                    id: i.productId,
                                    side: PeekSide.client,
                                    maxLines: 2,
                                    style: text.bodyLarge,
                                  ),
                                ),
                              ),
                              const SizedBox(width: MmSpace.s2),
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 4),
                                child: Text(fcfa(i.totalFcfa), style: text.bodyLarge),
                              ),
                            ],
                          ),
                          if ('${i.productName}${i.originLabel}' != i.title)
                            Text('${i.productName}${i.originLabel}', style: muted),
                          Text(i.lines.join(' · '), style: text.bodyMedium),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (i.review case final review?) ...[
                const SizedBox(height: MmSpace.s1),
                Row(
                  children: [
                    Text('Mon avis : ', style: muted),
                    RatingStars(rating: review.rating.toDouble(), size: 14),
                    const Spacer(),
                    TextButton(onPressed: busy ? null : () => _review(context, ref, i), child: const Text('Modifier')),
                  ],
                ),
                if (review.comment != null) Text('« ${review.comment} »', style: muted),
                if (review.hiddenReason != null)
                  MmBanner(kind: MmBannerKind.info, message: 'Avis masqué par BurkiBuy : ${review.hiddenReason}'),
              ] else if (i.canReview)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    icon: const Icon(Icons.star_outline, color: reviewStarColor),
                    label: const Text('Donner mon avis'),
                    onPressed: busy
                        ? null
                        : () async {
                            if (await requireAccount(context, ref, 'Créez un compte pour publier un avis.')) {
                              if (context.mounted) await _review(context, ref, i);
                            }
                          },
                  ),
                ),
              const SizedBox(height: MmSpace.s2),
            ],
          ],
        ),
        const SizedBox(height: MmSpace.s3),
        MmTile(
          title: o.fulfillment.label,
          icon: o.fulfillment == Fulfillment.delivery ? Icons.local_shipping_outlined : Icons.storefront_outlined,
          children: [
            if (address != null) ...[
              Text('${address['label'] ?? ''} · ${address['city'] ?? ''}'.trim(), style: text.bodyMedium),
              Text(
                [address['district'], address['sector'], address['landmark']].whereType<String>().join(' · '),
                style: muted,
              ),
            ] else
              Text(o.pickupPlace ?? 'Lieu de retrait communiqué par la boutique.', style: text.bodyMedium),
            if (o.contactPhone != null) Text('Contact : ${o.contactPhone}', style: muted),
            if (o.note != null) Text('Note : ${o.note}', style: muted),
          ],
        ),
        const SizedBox(height: MmSpace.s3),
        MmTile(
          title: 'Montant',
          icon: Icons.receipt_long_outlined,
          children: [
            if (o.isSamplePricing) ...[
              const MmBanner(kind: MmBannerKind.warning, message: sampleTariffMessage),
              const SizedBox(height: MmSpace.s3),
            ],
            row('Articles', fcfa(o.itemsTotalFcfa)),
            if (o.fulfillment == Fulfillment.delivery)
              row(o.offeredFcfa > 0 ? o.deliveryLabel : 'Livraison', fcfa(o.deliveryFeeFcfa)),
            if (o.discountFcfa - o.loyaltyDiscountFcfa > 0)
              row(
                o.promoCode != null ? 'Remise (code ${o.promoCode})' : 'Remise',
                '−${fcfa(o.discountFcfa - o.loyaltyDiscountFcfa)}',
              ),
            if (o.loyaltyPointsUsed > 0) row('Points (${o.loyaltyPointsUsed})', '−${fcfa(o.loyaltyDiscountFcfa)}'),
            const Divider(height: MmSpace.s4),
            row('Total', fcfa(o.totalFcfa), style: text.titleMedium),
            if (o.loyaltyEarned case final e?)
              Text(
                e >= 0 ? '+$e points de fidélité gagnés' : '$e points de fidélité',
                key: const ValueKey('loyalty-earned'),
                style: const TextStyle(color: Color(0xFF5B21B6), fontWeight: FontWeight.w600),
              )
            else if (o.loyaltyPending case final p? when p > 0)
              Text(
                '+$p points de fidélité en attente',
                key: const ValueKey('loyalty-pending'),
                style: const TextStyle(color: Color(0xFF5B21B6), fontWeight: FontWeight.w600),
              ),
            if (!o.awaitingPayment && (o.balanceFcfa ?? o.dueFcfa) > 0)
              Text(o.shop.cod ? 'Paiement à la réception.' : 'Paiement à la commande.', style: muted),
            if (o.courierFeeFcfa > 0 && partIsOpen(o.status))
              Text('La livraison se paie en espèces au livreur, à la réception.', style: muted),
          ],
        ),
        if (o.payments.isNotEmpty) ...[const SizedBox(height: MmSpace.s3), PaymentsTile(order: o)],
        const SizedBox(height: MmSpace.s3),
        PaymentProofsList(orderId: o.id),
        const SizedBox(height: MmSpace.s3),
        OrderReturnsSection(order: o),
        // Paiement de cette partie seule (capture rattachée à la partie, 29/12/2026).
        if (o.status != 'cancelled' && (o.balanceFcfa ?? o.dueFcfa) > 0 && o.partProofFcfa == null) ...[
          const SizedBox(height: MmSpace.s3),
          MobileMoneyPayment(
            orderId: o.id,
            amountFcfa: o.balanceFcfa ?? o.dueFcfa,
            courierFcfa: o.courierFeeFcfa,
            orderNumber: o.number,
            title: o.awaitingPayment ? 'Payer ${o.shop.name}' : null,
            subtitle: o.awaitingPayment
                ? 'BurkiBuy vérifie la capture, puis envoie la commande à ${o.shop.name}.'
                : null,
          ),
        ],
        if (const {'delivered', 'collected', 'closed', 'cancelled'}.contains(o.status) &&
            o.items.any((i) => i.productId != null)) ...[
          const SizedBox(height: MmSpace.s3),
          OutlinedButton.icon(
            key: const ValueKey('reorder'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              foregroundColor: MmColors.ink,
              side: const BorderSide(color: MmColors.primary, width: 1.5),
            ),
            icon: const Icon(Icons.replay),
            label: const Text('Racheter', style: TextStyle(fontWeight: FontWeight.w700)),
            onPressed: busy ? null : () => _reorder(context, ref),
          ),
        ],
        const SizedBox(height: MmSpace.s3),
        MmTile(
          title: 'Historique',
          icon: Icons.history,
          children: [
            for (final e in o.events.reversed)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(e.comment ?? orderStatusLabel(e.toStatus), style: text.bodyMedium),
                    Text(_date(e.at, time: true), style: muted),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }

  Future<void> _reorder(BuildContext context, WidgetRef ref) async {
    try {
      final r = await ref.read(ordersRepositoryProvider).reorder(order.id);
      ref.invalidate(cartProvider);
      if (!context.mounted) return;
      if (r.added == 0) {
        MmToast.show(context, 'Ces articles ne sont plus disponibles.', kind: MmBannerKind.warning);
        return;
      }
      MmToast.show(
        context,
        r.skipped == 0
            ? 'Articles ajoutés au panier.'
            : '${r.added} article${r.added > 1 ? 's' : ''} ajouté${r.added > 1 ? 's' : ''} ; '
                  '${r.skipped} indisponible${r.skipped > 1 ? 's' : ''}.',
        kind: MmBannerKind.success,
      );
      context.push(CartPage.route);
    } on CatalogFailure catch (e) {
      if (context.mounted) MmToast.show(context, e.message, kind: MmBannerKind.error);
    }
  }

  Future<void> _review(BuildContext context, WidgetRef ref, OrderItemDetail item) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: MmColors.tile,
      builder: (_) => ReviewSheet(item: item),
    );
    if (saved ?? false) {
      ref
        ..invalidate(orderDetailProvider(order.id))
        ..invalidate(ratingSummariesProvider);
      if (item.productId != null) ref.invalidate(productReviewsProvider(item.productId!));
      if (context.mounted) MmToast.show(context, 'Merci pour votre avis.', kind: MmBannerKind.success);
    }
  }

  static String _delta(int v) => v == 0 ? 'aucun' : (v > 0 ? '+${fcfa(v)}' : '−${fcfa(-v)}');
}

/// Demande de modification : message, article concerné, proposition de la dernière version.
class _ChangeRequestSheet extends ConsumerStatefulWidget {
  const _ChangeRequestSheet({required this.order});

  final OrderDetail order;

  @override
  ConsumerState<_ChangeRequestSheet> createState() => _ChangeRequestSheetState();
}

class _ChangeRequestSheetState extends ConsumerState<_ChangeRequestSheet> {
  final _message = TextEditingController();
  late String? _itemId = widget.order.items.length == 1 ? widget.order.items.single.id : null;
  bool _propose = false;
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  OrderItemDetail? get _item => widget.order.items.where((i) => i.id == _itemId).firstOrNull;

  Future<void> _send() async {
    if (_message.text.trim().length < 3) {
      setState(() => _error = 'Décrivez la modification souhaitée.');
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await ref
          .read(ordersRepositoryProvider)
          .requestChange(
            widget.order.id,
            message: _message.text.trim(),
            orderItemId: _itemId,
            proposeLatestVersion: _propose && _item?.newerVersionNo != null,
          );
      if (mounted) Navigator.pop(context, true);
    } on CatalogFailure catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = text.bodySmall?.copyWith(color: MmColors.inkMuted);
    final newer = _item?.newerVersionNo;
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
            Text('Demander une modification', style: text.titleLarge),
            Text('La boutique vous répond avant de poursuivre la commande.', style: muted),
            const SizedBox(height: MmSpace.s3),
            if (_error != null) ...[
              MmBanner(kind: MmBannerKind.error, message: _error!),
              const SizedBox(height: MmSpace.s3),
            ],
            if (widget.order.items.length > 1) ...[
              DropdownButtonFormField<String?>(
                initialValue: _itemId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Article concerné'),
                items: [
                  const DropdownMenuItem<String?>(child: Text('Toute la commande')),
                  for (final i in widget.order.items) DropdownMenuItem<String?>(value: i.id, child: Text(i.title)),
                ],
                onChanged: (v) => setState(() {
                  _itemId = v;
                  _propose = false;
                }),
              ),
              const SizedBox(height: MmSpace.s3),
            ],
            MmTextField(
              label: 'Modification souhaitée',
              hint: 'Ex. écrire le prénom plus grand',
              controller: _message,
              maxLines: 4,
            ),
            if (newer != null)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('Proposer ma version $newer'),
                subtitle: const Text('La dernière version enregistrée de la création, chiffrée par BurkiBuy.'),
                value: _propose,
                onChanged: (v) => setState(() => _propose = v),
              )
            else if (_item?.isCreation ?? false)
              Text(
                'Pour proposer une nouvelle version, modifiez la création dans Mes créations puis enregistrez une version.',
                style: muted,
              ),
            const SizedBox(height: MmSpace.s3),
            MmButton(label: 'Envoyer la demande', loading: _sending, onPressed: _sending ? null : _send),
          ],
        ),
      ),
    );
  }
}

/// Annulation par le client ; renvoie le motif (vide s'il n'y en a pas), ou rien s'il garde la commande.
class CancelOrderDialog extends StatefulWidget {
  const CancelOrderDialog({super.key, required this.title, required this.message});

  final String title;
  final String message;

  @override
  State<CancelOrderDialog> createState() => _CancelOrderDialogState();
}

class _CancelOrderDialogState extends State<CancelOrderDialog> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(widget.message),
        const SizedBox(height: MmSpace.s3),
        MmTextField(label: 'Motif (facultatif)', controller: _reason),
      ],
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Garder la commande')),
      TextButton(
        onPressed: () => Navigator.pop(context, _reason.text.trim()),
        child: const Text('Annuler la commande'),
      ),
    ],
  );
}

/// Avis sur un article reçu : note de 1 à 5 et commentaire facultatif ; modification ou retrait.
class ReviewSheet extends ConsumerStatefulWidget {
  const ReviewSheet({super.key, required this.item});

  final OrderItemDetail item;

  @override
  ConsumerState<ReviewSheet> createState() => _ReviewSheetState();
}

class _ReviewSheetState extends ConsumerState<ReviewSheet> {
  late int _rating = widget.item.review?.rating ?? 0;
  late final _comment = TextEditingController(text: widget.item.review?.comment);
  late bool _anonymous = widget.item.review?.anonymous ?? false;
  bool _saving = false;
  String? _error;

  /// Photos (R2) : celles déjà publiées (sauf celles retirées ici) puis les nouvelles, 8 au plus.
  List<ReviewPhoto> _existing = const [];
  final _removed = <String>{};
  final _added = <PickedReviewPhoto>[];
  bool _photosLoaded = false;

  int get _photoCount => _existing.where((p) => !_removed.contains(p.path)).length + _added.length;

  @override
  void initState() {
    super.initState();
    final id = widget.item.review?.id;
    if (id == null) {
      _photosLoaded = true;
      return;
    }
    ref
        .read(reviewsRepositoryProvider)
        .myPhotos(id)
        .then((v) {
          if (mounted) setState(() => _existing = v);
        })
        .catchError((Object _) {})
        .whenComplete(() {
          if (mounted) setState(() => _photosLoaded = true);
        });
  }

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Future<void> _addPhoto() async {
    final camera = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      backgroundColor: MmColors.tile,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              key: const ValueKey('review-photo-camera'),
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Prendre une photo'),
              onTap: () => Navigator.pop(c, true),
            ),
            ListTile(
              key: const ValueKey('review-photo-gallery'),
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choisir dans la galerie'),
              onTap: () => Navigator.pop(c, false),
            ),
          ],
        ),
      ),
    );
    if (camera == null || !mounted) return;
    final picked = await ref.read(reviewPhotoPickerProvider)(camera: camera);
    if (picked == null || !mounted) return;
    if (picked.bytes.lengthInBytes > 15 * 1024 * 1024) {
      setState(() => _error = 'Photo trop lourde (15 Mo au plus).');
      return;
    }
    setState(() {
      _error = null;
      if (_photoCount < maxReviewPhotos) _added.add(picked);
    });
  }

  /// Publie l'avis, puis envoie les nouvelles photos et la liste complète (ordre gardé).
  Future<void> _publish() async {
    final repo = ref.read(reviewsRepositoryProvider);
    final id = await repo.submit(
      widget.item.id,
      rating: _rating,
      comment: _comment.text.trim().isEmpty ? null : _comment.text.trim(),
      anonymous: _anonymous,
    );
    if (_added.isEmpty && _removed.isEmpty) return;
    final paths = [
      for (final p in _existing)
        if (!_removed.contains(p.path)) p.path,
    ];
    for (final a in _added) {
      paths.add(await repo.uploadPhoto(a.bytes, extension: a.extension));
    }
    await repo.setPhotos(id, paths);
  }

  Widget _photos(TextTheme text) {
    final kept = [
      for (final p in _existing)
        if (!_removed.contains(p.path)) p,
    ];
    final hiddenReasons = [
      for (final p in kept)
        if (p.hidden && p.hiddenReason != null) p.hiddenReason!,
    ];
    Widget remove(VoidCallback onTap, String label) => Positioned(
      top: -6,
      right: -6,
      child: Semantics(
        button: true,
        label: label,
        child: InkWell(
          onTap: _saving ? null : onTap,
          customBorder: const CircleBorder(),
          child: Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: MmColors.ink,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 2),
            ),
            child: const Icon(Icons.close, size: 14, color: Colors.white),
          ),
        ),
      ),
    );
    return Column(
      key: const ValueKey('review-photos'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: MmSpace.s2,
      children: [
        Row(
          children: [
            Expanded(child: Text('Photos (facultatif)', style: text.labelLarge)),
            Text('$_photoCount sur $maxReviewPhotos', style: text.bodySmall?.copyWith(color: MmColors.inkMuted)),
          ],
        ),
        LayoutBuilder(
          builder: (context, c) {
            final size = (c.maxWidth - 3 * 10) / 4;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final (i, p) in kept.indexed)
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      ReviewPhotoThumb(
                        key: ValueKey('review-photo-existing-$i'),
                        path: p.path,
                        size: size,
                        hidden: p.hidden,
                      ),
                      remove(() => setState(() => _removed.add(p.path)), 'Retirer la photo ${i + 1}'),
                    ],
                  ),
                for (final (i, a) in _added.indexed)
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      ClipRRect(
                        key: ValueKey('review-photo-new-$i'),
                        borderRadius: BorderRadius.circular(10),
                        child: Image.memory(
                          a.bytes,
                          width: size,
                          height: size,
                          fit: BoxFit.cover,
                          cacheWidth: (size * 3).round(),
                          semanticLabel: 'Nouvelle photo ${i + 1}',
                        ),
                      ),
                      remove(() => setState(() => _added.removeAt(i)), 'Retirer la nouvelle photo ${i + 1}'),
                    ],
                  ),
                if (_photoCount < maxReviewPhotos && _photosLoaded)
                  SizedBox.square(
                    dimension: size,
                    child: OutlinedButton(
                      key: const ValueKey('review-photo-add'),
                      onPressed: _saving ? null : _addPhoto,
                      style: OutlinedButton.styleFrom(
                        padding: EdgeInsets.zero,
                        backgroundColor: const Color(0xFFFFF7ED),
                        foregroundColor: MmColors.discount,
                        side: const BorderSide(color: MmColors.primary, width: 1.5),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      child: const Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        spacing: 2,
                        children: [
                          Icon(Icons.photo_camera_outlined, size: 24),
                          Text('Ajouter', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        for (final r in hiddenReasons)
          Text('Photo masquée par BurkiBuy : $r', style: text.bodySmall?.copyWith(color: MmColors.discount)),
        Text(
          'Jusqu’à $maxReviewPhotos photos, prises ou choisies dans la galerie. Montrez l’article reçu ; évitez les '
          'visages et les informations personnelles.',
          style: text.bodySmall?.copyWith(color: MmColors.inkMuted),
        ),
      ],
    );
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await action();
      if (mounted) Navigator.pop(context, true);
    } on CatalogFailure catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final repo = ref.read(reviewsRepositoryProvider);
    final existing = widget.item.review;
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
            Text(existing == null ? 'Donner mon avis' : 'Modifier mon avis', style: text.titleLarge),
            Text(widget.item.title, style: text.bodyMedium),
            const SizedBox(height: MmSpace.s3),
            if (_error != null) ...[
              MmBanner(kind: MmBannerKind.error, message: _error!),
              const SizedBox(height: MmSpace.s3),
            ],
            StarPicker(value: _rating, onChanged: (v) => setState(() => _rating = v)),
            const SizedBox(height: MmSpace.s3),
            MmTextField(
              label: 'Commentaire (facultatif)',
              hint: 'Qualité, taille, couleurs…',
              controller: _comment,
              maxLines: 4,
            ),
            const SizedBox(height: MmSpace.s3),
            _photos(text),
            const SizedBox(height: MmSpace.s3),
            CheckboxListTile(
              key: const ValueKey('review-anonymous'),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              activeColor: MmColors.primary,
              value: _anonymous,
              onChanged: _saving ? null : (v) => setState(() => _anonymous = v ?? false),
              title: const Text('Avis anonyme'),
              subtitle: Text(
                _anonymous
                    ? 'Vos initiales remplacent votre photo et votre nom est masqué : « A*i Z***o ».'
                    : 'Votre photo, votre prénom et l’initiale de votre nom s’affichent avec l’avis.',
                style: text.bodySmall?.copyWith(color: MmColors.inkMuted),
              ),
            ),
            const SizedBox(height: MmSpace.s3),
            MmButton(
              label: 'Publier mon avis',
              loading: _saving,
              onPressed: _saving || _rating == 0 ? null : () => _run(_publish),
            ),
            if (existing != null)
              MmButton(
                label: 'Retirer mon avis',
                variant: MmButtonVariant.text,
                onPressed: _saving ? null : () => _run(() => repo.delete(existing.id)),
              ),
          ],
        ),
      ),
    );
  }
}

/// Phrase d'explication du statut pour le client (parcours de la boutique, lot 7.4).
String? orderStatusHint(String status, Fulfillment f) => switch (status) {
  'received' => 'La boutique va confirmer votre commande.',
  'approved' => 'La boutique a confirmé votre commande et réservé vos articles.',
  'production_preparation' => 'La boutique prépare vos articles. Vous serez prévenu dès qu’ils sont prêts.',
  'ready_for_pickup' => 'Votre commande vous attend à la boutique.',
  'out_for_delivery' => 'Votre commande est en route.',
  'delivered' || 'collected' || 'closed' => 'Merci pour votre achat ! Vous pouvez donner votre avis sur vos articles.',
  _ => null,
};

/// Frise horizontale du design A : étapes passées en vert, étape en cours en orange, à venir en gris.
class OrderProgress extends StatelessWidget {
  const OrderProgress({super.key, required this.steps, required this.current});

  final List<String> steps;
  final int current;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < steps.length; i++)
          Expanded(
            child: Semantics(
              label:
                  '${steps[i]} : ${i < current
                      ? 'étape passée'
                      : i == current
                      ? 'étape en cours'
                      : 'étape à venir'}',
              excludeSemantics: true,
              child: Column(
                children: [
                  SizedBox(
                    height: 30,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Container(
                                height: 3,
                                color: i == 0
                                    ? Colors.transparent
                                    : (i <= current ? MmColors.success : MmColors.border),
                              ),
                            ),
                            Expanded(
                              child: Container(
                                height: 3,
                                color: i == steps.length - 1
                                    ? Colors.transparent
                                    : (i < current ? MmColors.success : MmColors.border),
                              ),
                            ),
                          ],
                        ),
                        Container(
                          width: i == current ? 28 : 24,
                          height: i == current ? 28 : 24,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: i < current ? MmColors.success : (i == current ? MmColors.primary : MmColors.border),
                            border: i == current ? Border.all(color: MmColors.iconTint, width: 4) : null,
                          ),
                          child: i < current ? const Icon(Icons.check, size: 16, color: MmColors.ink) : null,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    steps[i],
                    textAlign: TextAlign.center,
                    style: text.labelSmall?.copyWith(
                      color: i <= current ? MmColors.ink : MmColors.inkMuted,
                      fontWeight: i == current ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

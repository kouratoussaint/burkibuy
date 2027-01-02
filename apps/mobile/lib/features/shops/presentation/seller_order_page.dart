import '../../admin/presentation/peek.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../payments/payment_logos.dart' show MobileMoneyLogo;

import '../../../core/format/date_time.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../../design_system/tokens.g.dart';
import '../../catalog/data/catalog_repository.dart' show CatalogFailure;
import '../../orders/data/orders_repository.dart' show Fulfillment;
import '../../orders/presentation/order_detail_page.dart' show externalLinkLauncherProvider;
import '../../orders/presentation/order_group_page.dart' show partButtonStyle;
import '../../orders/presentation/order_parts.dart';
import '../../orders/presentation/order_tracking_widgets.dart' show friendlyDay;
import '../admin/market_widgets.dart' show MarketLine, MarketThumb, askReason;
import '../seller_orders.dart';
import '../shops.dart';
import 'shop_widgets.dart' show ShopNote;
import '../../places/place.dart';
import '../../places/place_widgets.dart';

/// Une commande de ma boutique (maquettes V2-V-Commande et V2-V-Livraison). Les boutons suivent ce que la base permet.
class SellerOrderPage extends ConsumerStatefulWidget {
  const SellerOrderPage({super.key, required this.orderId});

  static const route = '/ma-boutique/commandes/:id';
  static String routeFor(String id) => '/ma-boutique/commandes/$id';

  final String orderId;

  @override
  ConsumerState<SellerOrderPage> createState() => _SellerOrderPageState();
}

class _SellerOrderPageState extends ConsumerState<SellerOrderPage> {
  bool _busy = false;
  String? _payment;

  Future<void> _step(SellerOrder o, String action, String done, {String? reason, String? payment}) async {
    setState(() => _busy = true);
    try {
      await ref.read(shopsRepositoryProvider).orderStep(o.id, action, reason: reason, payment: payment);
      if (mounted) MmToast.show(context, done, kind: MmBannerKind.success);
    } on CatalogFailure catch (e) {
      if (mounted) MmToast.show(context, e.message, kind: MmBannerKind.error);
    } finally {
      ref
        ..invalidate(sellerOrderProvider(widget.orderId))
        ..invalidate(sellerOrdersProvider);
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _refuse(SellerOrder o) async {
    final before = o.status == 'received';
    final reason = await askReason(
      context,
      title: before ? 'Refuser la commande ?' : 'Annuler la commande ?',
      message: 'Le client reçoit ce motif. S’il a déjà payé, BurkiBuy le rembourse.',
      confirm: before ? 'Refuser' : 'Annuler la commande',
      hint: 'Ex. Plus en stock.',
    );
    if (reason != null) await _step(o, 'refuse', before ? 'Commande refusée.' : 'Commande annulée.', reason: reason);
  }

  Future<void> _absent(SellerOrder o) async {
    final reason = await askReason(
      context,
      title: 'Le client est absent ?',
      message: 'La commande reste à livrer. Vous pourrez repartir quand vous voulez.',
      confirm: 'Enregistrer',
      hint: 'Ex. Ne répond pas au téléphone.',
    );
    if (reason != null) await _step(o, 'absent', 'Noté. Convenez d’une nouvelle livraison.', reason: reason);
  }

  Future<void> _launch(Uri uri, String phone) async {
    final ok = await ref.read(externalLinkLauncherProvider)(uri);
    if (!ok && mounted) MmToast.show(context, 'Numéro du client : $phone', kind: MmBannerKind.warning);
  }

  @override
  Widget build(BuildContext context) {
    final order = ref.watch(sellerOrderProvider(widget.orderId));
    final o = order.value;
    return Scaffold(
      appBar: AppBar(title: Text(o?.number ?? 'Commande')),
      bottomNavigationBar: o == null ? null : _actions(o),
      body: switch (order) {
        _ when o != null => RefreshIndicator(
          color: MmColors.primary,
          onRefresh: () => ref.refresh(sellerOrderProvider(widget.orderId).future).then((_) {}, onError: (_) {}),
          child: ListView(
            padding: const EdgeInsets.all(MmSizes.pageGutter),
            children: [
              for (final (i, w) in _content(o).indexed) ...[if (i > 0) const SizedBox(height: 12), w],
            ],
          ),
        ),
        AsyncError(:final error) => MmErrorState(
          message: mmErrorMessage(error, 'Chargement impossible.'),
          offline: mmIsOffline(error),
          onRetry: () => ref.invalidate(sellerOrderProvider(widget.orderId)),
        ),
        _ => const MmListSkeleton(rows: 4),
      },
    );
  }

  /// Remise au client : le vendeur est sur place, l'argent d'abord.
  static bool _handing(SellerOrder o) => o.can('deliver');

  List<Widget> _content(SellerOrder o) {
    final pickup = o.fulfillment == Fulfillment.pickup;
    final steps = MmTile(
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                o.items.map((i) => i.name).join(', '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(width: 8),
            MmStatusPill(label: partStatusLabel(o.status), kind: partStatusKind(o.status)),
          ],
        ),
        PartSteps(status: o.status, pickup: pickup, times: o.steps),
      ],
    );
    if (_handing(o)) {
      return [
        steps,
        _client(o),
        _cashCard(o),
        if (o.balanceFcfa > 0) _paymentTile(o),
        if (o.can('absent'))
          OutlinedButton(
            key: const ValueKey('absent'),
            style: partButtonStyle.copyWith(backgroundColor: const WidgetStatePropertyAll(MmColors.tile)),
            onPressed: _busy ? null : () => _absent(o),
            child: const Text('Le client est absent'),
          ),
      ];
    }
    return [
      if (o.status == 'received') _deadline(o) else if (o.status != 'cancelled') steps,
      if (o.status == 'cancelled')
        PartNotice(
          icon: Icons.info_outline,
          text: '${o.cancelReason ?? 'Commande annulée'}. Ne la préparez pas.',
          kind: MmPillKind.bad,
        ),
      _items(o),
      if (o.status != 'cancelled') ...[
        _client(o),
        _delivery(o),
        _money(o),
        if (o.deliveryFeeFcfa > 0 || o.offeredFcfa > 0) _fee(o),
      ],
    ];
  }

  Widget _deadline(SellerOrder o) {
    final before = o.confirmBefore;
    final late = before != null && before.isBefore(DateTime.now());
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: MmColors.primary, borderRadius: BorderRadius.circular(MmRadius.tile)),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  before == null
                      ? 'À confirmer'
                      : late
                      ? 'En retard : à confirmer'
                      : 'À confirmer avant ${partMoment(before)}',
                  style: const TextStyle(
                    fontFamily: MmFonts.heading,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: MmColors.highlight,
                  ),
                ),
                Text(
                  'Reçue le ${mmDateTime(o.createdAt)}${late ? '. BurkiBuy est prévenu.' : ''}',
                  style: const TextStyle(fontSize: 13, color: MmColors.onPrimary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          const Icon(Icons.schedule, color: MmColors.highlight, size: 28),
        ],
      ),
    );
  }

  Widget _items(SellerOrder o) => MmTile(
    title: o.status == 'cancelled' ? 'Articles' : 'Articles à préparer',
    icon: Icons.inventory_2_outlined,
    children: [
      for (final i in o.items)
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                MarketThumb(path: i.thumb, size: 64),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(i.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text(i.detail, style: const TextStyle(fontSize: 13, color: MmColors.inkMuted)),
                      const SizedBox(height: 2),
                      Text(mmF(i.totalFcfa), style: const TextStyle(fontWeight: FontWeight.w700)),
                    ],
                  ),
                ),
              ],
            ),
            if (o.status == 'received' && i.available != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: i.available! >= i.quantity
                    ? Text(
                        'Stock après cette vente : ${i.available! - i.quantity}',
                        style: const TextStyle(fontSize: 13, color: MmColors.inkMuted),
                      )
                    : Text(
                        'Stock insuffisant : il en reste ${i.available! < 0 ? 0 : i.available}.',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: MmColors.discount),
                      ),
              ),
          ],
        ),
      if (o.note case final n?) MarketLine('Note du client', n),
    ],
  );

  Widget _client(SellerOrder o) {
    final a = o.address;
    final phone = o.phone;
    return MmTile(
      title: 'Client',
      icon: Icons.person_outline,
      children: [
        PeekScope(
          child: PeekName(
            o.customer,
            type: PeekType.customer,
            id: o.id,
            side: PeekSide.shop,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
        if (a.isNotEmpty) MarketLine('Adresse', [a['district'], a['sector'], a['city']].whereType<String>().join(', ')),
        if (a['landmark'] case final String l) MarketLine('Repère', l),
        if (!Place.fromJson(a).isEmpty) PlaceCard(address: a),
        if (phone != null) ...[
          Row(
            spacing: 10,
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  key: const ValueKey('call-client'),
                  style: partButtonStyle,
                  onPressed: () => _launch(Uri(scheme: 'tel', path: phone), phone),
                  icon: const Icon(Icons.call_outlined, size: 20),
                  label: const Text('Appeler'),
                ),
              ),
              Expanded(
                child: OutlinedButton.icon(
                  key: const ValueKey('write-client'),
                  style: partButtonStyle,
                  onPressed: () => _launch(
                    Uri.https('wa.me', '/${phone.replaceAll('+', '')}', {
                      'text': 'Bonjour, je vous écris au sujet de votre commande ${o.number} sur BurkiBuy.',
                    }),
                    phone,
                  ),
                  icon: const Icon(Icons.chat_bubble_outline, size: 20),
                  label: const Text('WhatsApp'),
                ),
              ),
            ],
          ),
          const ShopNote(icon: Icons.lock_outline, text: 'Ce numéro sert seulement à cette commande.'),
        ],
      ],
    );
  }

  Widget _delivery(SellerOrder o) {
    final eta = o.estimatedAt;
    final when = eta == null
        ? null
        : DateUtils.isSameDay(eta, DateTime.now())
        ? 'avant ${mmTime(eta)}'
        : '${friendlyDay(eta)} au plus tard';
    final (icon, text) = o.fulfillment == Fulfillment.pickup
        ? (Icons.storefront_outlined, 'Le client vient chercher sa commande chez vous.')
        : o.sellerDelivers
        ? (Icons.local_shipping_outlined, 'Vous livrez : arrivée ${when ?? 'dès que possible'}.')
        : (Icons.local_shipping_outlined, 'BurkiBuy livre : préparez l’article, un livreur passe le prendre.');
    return MmTile(
      title: o.fulfillment == Fulfillment.pickup ? 'Retrait et paiement' : 'Livraison et paiement',
      icon: Icons.local_shipping_outlined,
      children: [
        if (partIsOpen(o.status)) PartNotice(icon: icon, text: text),
        MarketLine('Paiement', _paid(o)),
      ],
    );
  }

  static String _paid(SellerOrder o) => o.balanceFcfa == 0
      ? 'Déjà payé'
      : o.proofPending
      ? 'Mobile money, en vérification${o.proofFcfa == null ? '' : ' : ${mmF(o.proofFcfa!)} pour votre commande'}'
      : o.balanceFcfa < o.dueFcfa
      ? 'Reste ${mmF(o.balanceFcfa)} à la réception'
      : partIsDone(o.status)
      ? 'Par mobile money : capture attendue du client'
      : 'À la réception, ${mmF(o.balanceFcfa)}';

  Widget _money(SellerOrder o) => MmTile(
    title: 'Votre argent',
    icon: Icons.account_balance_wallet_outlined,
    children: [
      AmountLine(o.items.length > 1 || o.items.first.quantity > 1 ? 'Articles' : 'Article', o.itemsFcfa + o.codeFcfa),
      if (o.codeFcfa > 0) AmountLine('Votre code de réduction', -o.codeFcfa),
      AmountLine('Commission BurkiBuy, ${rateLabel(o.commissionRate)}', -o.commissionFcfa),
      if (o.offeredByShop) AmountLine('Livraison offerte, à votre charge', -o.offeredFcfa),
      const Divider(height: 1, color: MmColors.border),
      AmountLine('Vous gagnez', o.earningsFcfa, strong: true, valueKey: const ValueKey('earnings')),
      if (o.discountFcfa > o.codeFcfa)
        Text(
          'La remise de ${mmF(o.discountFcfa)} faite au client est à la charge de BurkiBuy.',
          style: const TextStyle(fontSize: 13, color: MmColors.inkMuted),
        ),
      ..._whenAvailable(o),
    ],
  );

  /// Livraison : pour le livreur, jamais dans l'argent de la boutique (B87).
  Widget _fee(SellerOrder o) => MmTile(
    key: const ValueKey('delivery-fee'),
    title: o.offeredFcfa > 0 ? 'Livraison offerte' : 'Livraison',
    icon: Icons.local_shipping_outlined,
    trailing: Align(
      alignment: Alignment.centerRight,
      child: Text(
        mmF(o.offeredFcfa > 0 ? o.offeredFcfa : o.deliveryFeeFcfa),
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ),
    children: [
      Text(
        o.offeredFcfa == 0
            ? 'Pour le livreur, payée en espèces par le client. Ne compte pas dans votre argent.'
            : o.offeredByShop
            ? 'Le client ne paie pas la livraison : ${o.sellerDelivers ? 'vous payez le livreur' : 'BurkiBuy retient ce montant pour le livreur'}.'
            : o.sellerDelivers
            ? 'Payée par BurkiBuy : ajoutée à votre argent, pour votre livreur.'
            : 'Payée au livreur par BurkiBuy.',
        style: const TextStyle(fontSize: 13, color: MmColors.inkMuted),
      ),
    ],
  );

  /// Quand l'argent de cette commande est disponible (maquette P-V-Livree, 29/12/2026).
  static List<Widget> _whenAvailable(SellerOrder o) {
    if (!partIsDone(o.status) || o.status == 'cancelled') return const [];
    final until = o.handedAt?.add(Duration(days: o.returnDays));
    final confirmed = o.receivedConfirmedAt != null;
    return [
      const Divider(height: 1, color: MmColors.border),
      if (confirmed)
        PartNotice(
          icon: Icons.check_circle_outline,
          text: 'Le client a confirmé la réception le ${mmDateTime(o.receivedConfirmedAt!)}.',
        )
      else
        const PartNotice(icon: Icons.schedule, text: 'En attente de la confirmation du client.', kind: MmPillKind.warn),
      if (o.status != 'closed')
        const Text(
          'Votre argent est compté dès que le paiement est vérifié par BurkiBuy.',
          style: TextStyle(fontSize: 13, color: MmColors.inkMuted),
        )
      else if (o.releaseOnConfirm && !confirmed)
        Text(
          until == null || o.returnDays == 0
              ? 'Disponible dès que le client confirme la réception.'
              : 'Disponible dès que le client confirme la réception. Sans confirmation : le ${mmDateTime(until)}, à la fin du délai de retour.',
          style: const TextStyle(fontSize: 13, color: MmColors.inkMuted),
        )
      else if (!confirmed && until != null && o.returnDays > 0)
        Text(
          'Disponible le ${mmDateTime(until)}, à la fin du délai de retour.',
          style: const TextStyle(fontSize: 13, color: MmColors.inkMuted),
        ),
    ];
  }

  Widget _cashCard(SellerOrder o) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    decoration: BoxDecoration(color: MmColors.primary, borderRadius: BorderRadius.circular(MmRadius.tile)),
    child: Column(
      children: [
        Text(
          o.balanceFcfa > 0 ? 'À encaisser pour votre commande' : 'Rien à encaisser',
          style: const TextStyle(color: MmColors.onPrimary),
        ),
        Text(
          o.balanceFcfa > 0 ? mmF(o.balanceFcfa) : 'Déjà payé',
          key: const ValueKey('to-collect'),
          style: const TextStyle(
            fontFamily: MmFonts.heading,
            fontSize: 30,
            height: 1.25,
            fontWeight: FontWeight.w700,
            color: MmColors.highlight,
          ),
        ),
        if (o.deliveryFeeFcfa > 0)
          Text(
            'Livraison en plus : ${mmF(o.deliveryFeeFcfa)} en espèces, pour le livreur',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 13, color: MmColors.onPrimary),
          ),
      ],
    ),
  );

  Widget _paymentTile(SellerOrder o) => MmTile(
    title: 'Comment le client a payé',
    icon: Icons.account_balance_wallet_outlined,
    children: [
      if (o.proofPending)
        PartNotice(
          icon: Icons.schedule,
          text: o.proofFcfa == null
              ? 'Le client a envoyé une capture de paiement. BurkiBuy la vérifie.'
              : 'Le client a envoyé une capture de ${mmF(o.proofFcfa!)} pour votre commande. BurkiBuy la vérifie.',
          kind: MmPillKind.info,
        ),
      RadioGroup<String>(
        groupValue: _paymentOf(o),
        onChanged: (v) => setState(() => _payment = v),
        child: Column(
          children: [
            RadioListTile<String>(
              key: const ValueKey('paid-cash'),
              value: 'cash',
              contentPadding: EdgeInsets.zero,
              activeColor: MmColors.primary,
              title: const Text('En espèces, à vous'),
              subtitle: Text(
                'Le client confirme le montant dans son application.'
                '${o.commissionFcfa > 0 ? ' La commission de ${mmF(o.commissionFcfa)} est retenue sur votre prochain retrait.' : ''}',
              ),
            ),
            const RadioListTile<String>(
              key: ValueKey('paid-mobile'),
              value: 'mobile',
              contentPadding: EdgeInsets.zero,
              activeColor: MmColors.primary,
              title: Row(
                spacing: 8,
                children: [
                  MobileMoneyLogo(code: 'orange_money', size: 24),
                  MobileMoneyLogo(code: 'moov_money', size: 24),
                  Flexible(child: Text('Par mobile money, à BurkiBuy')),
                ],
              ),
              subtitle: Text('Le client envoie sa capture depuis son application ; BurkiBuy la vérifie.'),
            ),
          ],
        ),
      ),
    ],
  );

  String _paymentOf(SellerOrder o) => _payment ?? (o.proofPending ? 'mobile' : 'cash');

  Widget? _actions(SellerOrder o) {
    if (o.actions.isEmpty) return null;
    Widget primary(String key, String label, VoidCallback onPressed) =>
        MmButton(key: ValueKey(key), label: label, loading: _busy, onPressed: onPressed);
    final main = o.can('confirm')
        ? primary('confirm', 'Confirmer', () => _step(o, 'confirm', 'Commande confirmée. Le client est prévenu.'))
        : o.can('ready')
        ? primary('ready', 'La commande est prête', () => _step(o, 'ready', 'Commande prête.'))
        : o.can('depart')
        ? primary('depart', 'Je pars livrer', () => _step(o, 'depart', 'Le client est prévenu de votre départ.'))
        : primary(
            'deliver',
            o.fulfillment == Fulfillment.pickup ? 'Retirée' : 'Livrée',
            () => _step(o, 'deliver', 'Commande terminée. Merci !', payment: o.balanceFcfa > 0 ? _paymentOf(o) : null),
          );
    final refuse = MmButton(
      key: const ValueKey('refuse'),
      label: o.status == 'received' ? 'Refuser' : 'Annuler',
      variant: MmButtonVariant.danger,
      onPressed: _busy ? null : () => _refuse(o),
    );
    return MmActionBar(
      children: [
        if (o.can('refuse') && !_handing(o))
          Row(
            spacing: 10,
            children: [
              Expanded(flex: 2, child: refuse),
              Expanded(flex: o.can('ready') ? 4 : 3, child: main),
            ],
          )
        else ...[
          main,
          if (o.can('refuse')) ...[const SizedBox(height: 8), refuse],
        ],
      ],
    );
  }
}

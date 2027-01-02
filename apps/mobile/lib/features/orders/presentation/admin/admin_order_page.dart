import '../../../admin/presentation/peek.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/format/date_time.dart';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../payments_widgets.dart';
import '../../../../design_system/components/mm_banner.dart';
import '../../../../design_system/components/mm_tone.dart';
import '../../../../design_system/components/mm_button.dart';
import '../../../../design_system/components/mm_text_field.dart';
import '../../../../design_system/components/mm_tile.dart';
import '../../../../design_system/components/mm_toast.dart';
import '../../../../design_system/tokens.g.dart';
import '../../../../core/supabase/providers.dart';
import '../../../catalog/data/catalog_repository.dart';
import '../../../customers/presentation/admin_customer_page.dart';
import '../../../pricing/data/pricing_repository.dart' show fcfa;
import '../../../pricing/presentation/quote_widgets.dart' show sampleTariffMessage;
import '../../data/admin_orders_repository.dart';
import '../../data/orders_repository.dart';
import '../order_detail_page.dart' show externalLinkLauncherProvider;
import '../order_parts.dart' show ShopHeader;
import 'admin_order_edit_page.dart';
import 'admin_order_group_page.dart';
import 'print_pages.dart';
import 'admin_orders_page.dart';
import 'console_v3_widgets.dart';
import 'order_message_widgets.dart';
import '../../../catalog/presentation/shop/shop_widgets.dart' show CatalogImage;
import '../../../places/place_widgets.dart';

final adminOrderProvider = FutureProvider.autoDispose.family<AdminOrderDetail, String>(
  (ref, id) => ref.watch(adminOrdersRepositoryProvider).detail(id),
);

String _date(DateTime d) => mmDateTime(d);

/// Fiche commande de l'équipe (lot 6.7) : client, demandes, articles, remise, montant,
/// historique complet, notes internes ; actions selon les permissions, contrôlées par le serveur.
class AdminOrderPage extends ConsumerStatefulWidget {
  const AdminOrderPage({super.key, required this.orderId});

  static const route = '/admin/commandes/:id';
  static String routeFor(String id) => '/admin/commandes/$id';

  final String orderId;

  @override
  ConsumerState<AdminOrderPage> createState() => _AdminOrderPageState();
}

class _AdminOrderPageState extends ConsumerState<AdminOrderPage> {
  bool _busy = false;
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action, String done) async {
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) MmToast.show(context, done, kind: MmBannerKind.success);
    } on CatalogFailure catch (e) {
      if (mounted) MmToast.show(context, e.message, kind: MmBannerKind.error);
    } finally {
      ref.invalidate(adminOrderProvider(widget.orderId));
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _transition(AdminOrderDetail d, OrderTransition t) async {
    String? comment;
    if (t.requiresComment || t.toStatus == 'cancelled') {
      comment = await showDialog<String>(
        context: context,
        builder: (_) => _ReasonDialog(
          title: transitionActionLabel(t.toStatus),
          hint: t.toStatus == 'cancelled'
              ? 'Le motif est communiqué au client.'
              : 'Le motif est visible par le client dans son suivi.',
          confirm: 'Confirmer',
        ),
      );
      if (comment == null) return;
    }
    if (comment == null) {
      if (!mounted) return;
      // Changement d'étape : message facultatif pour le client (maquette ADM5-Etape-message).
      final r = await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        backgroundColor: MmColors.tile,
        builder: (_) => StepMessageSheet(
          title: transitionActionLabel(t.toStatus),
          subtitle: '${d.order.number} · ${d.customerName ?? 'Client'}',
          statusLabel: orderStatusLabel(t.toStatus),
          quickMessages: d.quickMessages,
        ),
      );
      if (r == null) return;
      comment = r.isEmpty ? null : r;
    }
    await _run(
      () => ref
          .read(adminOrdersRepositoryProvider)
          .transition(d.order.id, from: d.order.status, to: t.toStatus, comment: comment),
      comment == null
          ? 'Commande : ${staffStatusLabel(t.toStatus)}.'
          : 'Commande : ${staffStatusLabel(t.toStatus)} ; client prévenu.',
    );
  }

  /// Lot C1 : une commande qui attend le paiement du client n'a que l'annulation comme étape.
  List<OrderTransition> _actions(AdminOrderDetail d) => d.order.awaitingPayment
      ? [
          for (final t in d.transitions)
            if (t.toStatus == 'cancelled') t,
        ]
      : d.transitions;

  Future<void> _remind(String id) =>
      _run(() => ref.read(adminOrdersRepositoryProvider).remindPayment(id), 'Rappel envoyé au client.');

  Future<void> _decide(String requestId, {required bool accept}) async {
    String? note;
    if (!accept) {
      note = await showDialog<String>(
        context: context,
        builder: (_) => const _ReasonDialog(
          title: 'Refuser la demande',
          hint: 'Le motif est communiqué au client.',
          confirm: 'Refuser',
        ),
      );
      if (note == null) return;
    }
    await _run(
      () => ref.read(adminOrdersRepositoryProvider).decideChange(requestId, accept: accept, note: note),
      accept ? 'Demande acceptée.' : 'Demande refusée.',
    );
  }

  Future<void> _addNote(String orderId) async {
    final body = _note.text.trim();
    if (body.isEmpty) return;
    await _run(() => ref.read(adminOrdersRepositoryProvider).addNote(orderId, body), 'Note ajoutée.');
    _note.clear();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    final muted = text.bodySmall?.copyWith(color: MmColors.inkMuted);
    final detail = ref.watch(adminOrderProvider(widget.orderId));
    final d = detail.value;
    final o = d?.order;
    Widget row(String label, String value, {TextStyle? style}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          Text(value, style: style),
        ],
      ),
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(o?.number ?? 'Commande'),
        actions: [
          if (o != null)
            IconButton(
              key: const ValueKey('order-print'),
              tooltip: 'Imprimer',
              icon: const Icon(Icons.print_outlined),
              onPressed: () => showPrintSheet(context, orderId: o.id, number: o.number),
            ),
        ],
      ),
      bottomNavigationBar: d == null || _actions(d).isEmpty
          ? null
          : MmActionBar(
              children: [
                for (final (i, t) in _actions(d).indexed) ...[
                  if (i > 0) const SizedBox(height: MmSpace.s2),
                  MmButton(
                    label: transitionActionLabel(t.toStatus),
                    icon: t.toStatus == 'cancelled' ? MmIcons.cancel : null,
                    variant: t.toStatus == 'cancelled'
                        ? MmButtonVariant.text
                        : (i == 0 ? MmButtonVariant.primary : MmButtonVariant.secondary),
                    onPressed: _busy || t.blockedReason != null ? null : () => _transition(d, t),
                  ),
                  if (t.blockedReason != null) Text(t.blockedReason!, style: muted, textAlign: TextAlign.center),
                ],
              ],
            ),
      body: switch (detail) {
        AsyncError(:final error) when d == null => Padding(
          padding: const EdgeInsets.all(MmSizes.pageGutter),
          child: MmBanner(
            kind: MmBannerKind.error,
            message: error is CatalogFailure ? error.message : 'Chargement impossible.',
          ),
        ),
        _ when d == null || o == null => const Center(child: CircularProgressIndicator(color: MmColors.primary)),
        _ => RefreshIndicator(
          color: MmColors.primary,
          onRefresh: () => ref.refresh(adminOrderProvider(widget.orderId).future),
          child: ListView(
            padding: const EdgeInsets.only(bottom: MmSpace.s6),
            children: [
              OrderHeroV3(order: o, createdLabel: _date(o.createdAt)),
              if (o.awaitingPayment) _AwaitingPayment(detail: d, busy: _busy, onRemind: () => _remind(o.id)),
              if (o.isSamplePricing)
                const Padding(
                  padding: EdgeInsets.fromLTRB(12, 8, 12, 0),
                  child: MmBanner(kind: MmBannerKind.warning, message: sampleTariffMessage),
                ),
              if (!o.shop.isPlatform || o.parts > 1)
                ConsoleCard(
                  title: 'Vendeur',
                  icon: Icons.storefront_outlined,
                  // Lot C1 : rien à relancer tant que le client n'a pas payé (la boutique ne voit pas la commande).
                  trailing: o.awaitingPayment && o.parts == 1
                      ? null
                      : TextButton(
                          key: const ValueKey('order-sellers'),
                          onPressed: () => context.pushReplacement(AdminOrderGroupPage.routeFor(o.id)),
                          child: Text(o.parts > 1 ? 'Toute la commande' : 'Relancer'),
                        ),
                  children: [
                    ShopHeader(
                      name: o.shop.name,
                      shopId: o.shop.id,
                      side: PeekSide.team,
                      logoPath: o.shop.logoPath,
                      subtitle: [
                        if (o.parts > 1) 'Partie ${o.part} sur ${o.parts}',
                        o.fulfillment == Fulfillment.pickup && o.sellerDelivers
                            ? 'Retrait chez le vendeur'
                            : 'Livré par ${o.sellerDelivers ? 'le vendeur' : 'BurkiBuy'}',
                      ].join(', '),
                    ),
                  ],
                ),
              ConsoleCard(
                title: 'Client',
                icon: Icons.person_outline,
                trailing: d.customerId != null && perms.contains('customers.read')
                    ? TextButton(
                        key: const ValueKey('order-customer-link'),
                        onPressed: () => context.push(AdminCustomerPage.routeFor(d.customerId!)),
                        child: const Text('Fiche client'),
                      )
                    : null,
                children: [
                  Row(
                    children: [
                      InitialsAvatar(name: d.customerName ?? '?'),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            PeekName(
                              d.customerName ?? 'Client sans nom',
                              type: PeekType.customer,
                              id: d.customerId,
                              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                            ),
                            Text(
                              o.contactPhone ?? 'Compte supprimé : commande gardée sans données personnelles.',
                              style: muted,
                            ),
                            if (d.channel != 'app')
                              Text(
                                'Saisie par la boutique (${orderChannels[d.channel] ?? d.channel})'
                                '${d.createdByName != null ? ' · ${d.createdByName}' : ''}',
                                style: muted,
                              ),
                          ],
                        ),
                      ),
                      if (o.contactPhone != null) ...[
                        RoundAction(
                          tooltip: 'Appeler',
                          icon: Icons.call,
                          color: MmColors.iconTint,
                          onTap: () => ref.read(externalLinkLauncherProvider)(Uri(scheme: 'tel', path: o.contactPhone)),
                        ),
                        const SizedBox(width: 8),
                        RoundAction(
                          tooltip: 'Écrire sur WhatsApp',
                          icon: Icons.chat,
                          color: const Color(0xFF25D366),
                          iconColor: Colors.white,
                          onTap: () => ref.read(externalLinkLauncherProvider)(
                            Uri.https('wa.me', '/${o.contactPhone!.replaceAll('+', '')}', {
                              'text': 'Bonjour, ici la boutique BurkiBuy au sujet de votre commande ${o.number}.',
                            }),
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (d.customerNotes case final cn?) ...[
                    const SizedBox(height: 10),
                    CustomerNoteReminder(
                      notes: cn,
                      onOpen: d.customerId != null && perms.contains('customers.read')
                          ? () => context.push(AdminCustomerPage.routeFor(d.customerId!))
                          : null,
                    ),
                  ],
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: MmColors.surfaceMuted, borderRadius: BorderRadius.circular(10)),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          o.fulfillment == Fulfillment.delivery ? Icons.location_on : Icons.storefront,
                          color: MmColors.primary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (o.address case final a?) ...[
                                Text(
                                  [a['district'], a['city']].whereType<String>().join(', '),
                                  style: const TextStyle(fontWeight: FontWeight.w700),
                                ),
                                Text(
                                  [a['sector'], a['landmark'], a['phone']].whereType<String>().join(' · '),
                                  style: muted,
                                ),
                                Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: PlaceCard(address: a),
                                ),
                              ] else
                                Text(
                                  o.pickupPlace ?? 'Retrait à la boutique',
                                  style: const TextStyle(fontWeight: FontWeight.w700),
                                ),
                              if (o.note != null) Text('Note du client : ${o.note}', style: muted),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (o.changeRequests.isNotEmpty)
                ConsoleCard(
                  title: 'Demandes de modification',
                  icon: Icons.edit_note,
                  children: [
                    for (final r in o.changeRequests) ...[
                      Text(
                        changeRequestStatusLabel(r.status),
                        style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                      ),
                      Text(r.message),
                      if (r.proposedVersionNo != null)
                        Text(
                          'Version ${r.proposedVersionNo} proposée · écart : '
                          '${(r.priceDeltaFcfa ?? 0) >= 0 ? '+' : '−'}${fcfa((r.priceDeltaFcfa ?? 0).abs())}',
                          style: muted,
                        ),
                      if (r.decisionNote != null) Text('Réponse : ${r.decisionNote}', style: muted),
                      if (r.status == 'pending' && d.canDecideChanges)
                        Row(
                          children: [
                            TextButton(
                              onPressed: _busy ? null : () => _decide(r.id, accept: true),
                              child: const Text('Accepter'),
                            ),
                            TextButton(
                              onPressed: _busy ? null : () => _decide(r.id, accept: false),
                              child: const Text('Refuser'),
                            ),
                          ],
                        ),
                      const SizedBox(height: MmSpace.s2),
                    ],
                  ],
                ),
              ConsoleCard(
                title: 'Articles',
                icon: Icons.shopping_bag_outlined,
                trailing: Text(
                  '${o.items.fold<int>(0, (n, i) => n + i.quantity)} pièce${o.items.fold<int>(0, (n, i) => n + i.quantity) > 1 ? 's' : ''}',
                  style: muted,
                ),
                children: [
                  for (final (k, i) in o.items.indexed) ...[
                    if (k > 0) const Divider(height: 16, color: MmColors.surfaceMuted),
                    Row(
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
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              PeekName(
                                i.title,
                                type: PeekType.product,
                                id: i.productId,
                                maxLines: 2,
                                style: const TextStyle(fontWeight: FontWeight.w700),
                              ),
                              Text(i.lines.join(' · '), style: muted),
                              if (i.techniques.isNotEmpty)
                                Text(i.techniques.entries.map((e) => '${e.key} : ${e.value}').join(', '), style: muted),
                            ],
                          ),
                        ),
                        Text(fcfa(i.totalFcfa), style: const TextStyle(fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ],
                  const Divider(height: 20),
                  row('Articles', fcfa(o.itemsTotalFcfa)),
                  if (o.fulfillment == Fulfillment.delivery)
                    row(
                      o.offeredFcfa > 0
                          ? 'Livraison offerte, payée par ${o.offeredByShop ? 'la boutique' : 'BurkiBuy'} au livreur'
                          : o.deliveryLabel,
                      fcfa(o.offeredFcfa > 0 ? o.offeredFcfa : o.deliveryFeeFcfa),
                    ),
                  if (o.discountFcfa - o.loyaltyDiscountFcfa > 0)
                    row(
                      o.promoCode != null ? 'Remise (code ${o.promoCode})' : 'Remise',
                      '−${fcfa(o.discountFcfa - o.loyaltyDiscountFcfa)}',
                    ),
                  if (o.loyaltyPointsUsed > 0)
                    row('Points (${o.loyaltyPointsUsed})', '−${fcfa(o.loyaltyDiscountFcfa)}'),
                  row('Total', fcfa(o.totalFcfa), style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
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
                  if (d.canEdit)
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        key: const ValueKey('edit-order'),
                        onPressed: () async {
                          final saved = await context.push<bool>(AdminOrderEditPage.routeFor(widget.orderId));
                          if (saved ?? false) ref.invalidate(adminOrderProvider(widget.orderId));
                        },
                        icon: const Icon(Icons.edit_outlined),
                        label: const Text('Modifier la commande'),
                      ),
                    ),
                ],
              ),
              if (d.proofs.isNotEmpty)
                OrderProofsCard(detail: d, onChanged: () => ref.invalidate(adminOrderProvider(widget.orderId))),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: PaymentsTile(
                  order: o,
                  staff: true,
                  onChanged: () => ref.invalidate(adminOrderProvider(widget.orderId)),
                ),
              ),
              ConsoleCard(
                title: 'Notes internes',
                icon: Icons.sticky_note_2_outlined,
                children: [
                  for (final n in d.notes) ...[
                    Text(n.body),
                    Text('${n.author ?? 'Équipe'} · ${_date(n.at)}', style: muted),
                    const SizedBox(height: MmSpace.s2),
                  ],
                  MmTextField(label: 'Ajouter une note (non visible du client)', controller: _note, maxLines: 2),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: _busy ? null : () => _addNote(o.id),
                      child: const Text('Ajouter la note'),
                    ),
                  ),
                ],
              ),
              ConsoleCard(
                title: 'Historique',
                icon: Icons.history,
                children: [
                  for (final (k, e) in o.events.reversed.indexed)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 10,
                            height: 10,
                            margin: const EdgeInsets.only(top: 5, right: 10),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: k == 0 ? MmColors.primary : MmColors.border,
                            ),
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(staffStatusLabel(e.toStatus), style: const TextStyle(fontWeight: FontWeight.w600)),
                                Text(_date(e.at), style: muted),
                                if (e.comment case final c?)
                                  if (o.stepMessages.any((m) => m.toStatus == e.toStatus && m.message == c))
                                    ClientMessageBox(message: c, key: ValueKey('seen-${e.at.microsecondsSinceEpoch}'))
                                  else
                                    Text(c, style: muted),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      },
    );
  }
}

/// Saisie d'un motif obligatoire ; renvoie le texte, ou null si abandon.
class _ReasonDialog extends StatefulWidget {
  const _ReasonDialog({required this.title, required this.hint, required this.confirm});

  final String title;
  final String hint;
  final String confirm;

  @override
  State<_ReasonDialog> createState() => _ReasonDialogState();
}

class _ReasonDialogState extends State<_ReasonDialog> {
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
        Text(widget.hint),
        const SizedBox(height: MmSpace.s3),
        MmTextField(label: 'Motif', controller: _reason, maxLines: 2, onChanged: (_) => setState(() {})),
      ],
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Retour')),
      TextButton(
        onPressed: _reason.text.trim().isEmpty ? null : () => Navigator.pop(context, _reason.text.trim()),
        child: Text(widget.confirm),
      ),
    ],
  );
}

/// Rappel de la note de l'équipe dans la fiche commande (P2-A, maquette P2A-M-Commande).
class CustomerNoteReminder extends StatelessWidget {
  const CustomerNoteReminder({super.key, required this.notes, this.onOpen});

  final ({int count, String body, DateTime at, String? author}) notes;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    const amber = Color(0xFF92400E);
    final l = notes.at.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    final count = '${notes.count} note${notes.count > 1 ? 's' : ''}';
    return InkWell(
      key: const ValueKey('order-customer-notes'),
      borderRadius: BorderRadius.circular(12),
      onTap: onOpen,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(color: const Color(0xFFFEF3C7), borderRadius: BorderRadius.circular(12)),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.sticky_note_2_outlined, size: 18, color: amber),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Note de l’équipe',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: amber),
                  ),
                  const SizedBox(height: 2),
                  Text('« ${notes.body} »', style: const TextStyle(fontSize: 13)),
                  const SizedBox(height: 2),
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: '${notes.author ?? 'Équipe'} · ${two(l.day)}/${two(l.month)} · '),
                        TextSpan(
                          text: count,
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: onOpen == null ? MmColors.inkMuted : const Color(0xFF1D4ED8),
                          ),
                        ),
                      ],
                    ),
                    style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Commande payée à la commande et pas encore payée (lot C1, maquette C1-5) : la boutique ne la voit pas encore ;
/// l'équipe peut rappeler au client de payer, une fois par heure au plus.
class _AwaitingPayment extends StatelessWidget {
  const _AwaitingPayment({required this.detail, required this.busy, required this.onRemind});

  final AdminOrderDetail detail;
  final bool busy;
  final VoidCallback onRemind;

  @override
  Widget build(BuildContext context) {
    final at = detail.paymentRemindedAt;
    final hasProof = detail.proofs.any((p) => p.status == 'pending');
    return Padding(
      key: const ValueKey('awaiting-payment'),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: MmTone.wait.background, borderRadius: BorderRadius.circular(12)),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(MmIcons.toCollect, size: 20, color: MmTone.wait.foreground),
                const SizedBox(width: 10),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      style: TextStyle(color: MmTone.wait.foreground, fontSize: 13.5),
                      children: const [
                        TextSpan(
                          text: 'En attente du paiement du client. ',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        TextSpan(text: 'La boutique ne voit pas encore cette commande et n\'a rien à confirmer.'),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: MmColors.tile, borderRadius: BorderRadius.circular(16)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton.icon(
                  key: const ValueKey('remind-payment'),
                  style: FilledButton.styleFrom(
                    backgroundColor: MmColors.primary,
                    foregroundColor: MmColors.onPrimary,
                    minimumSize: const Size(0, 48),
                  ),
                  onPressed: busy || !detail.canRemindPayment ? null : onRemind,
                  icon: const Icon(MmIcons.remind, size: 20),
                  label: const Text('Rappeler au client de payer', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
                const SizedBox(height: 6),
                Text(
                  detail.canRemindPayment
                      ? 'Le client reçoit une notification avec le montant et le bouton « Payer ».'
                      : at != null
                      ? 'Rappel envoyé à ${mmTime(at)} ; un autre est possible une heure après.'
                      : 'Rappel indisponible.',
                  style: const TextStyle(fontSize: 12.5, color: MmColors.inkMuted),
                ),
                if (!hasProof) ...[
                  const Divider(height: 24),
                  const Row(
                    children: [
                      MmToneIcon(MmIcons.proofs, tone: MmTone.mute),
                      SizedBox(width: 12),
                      Expanded(child: Text('Aucune capture reçue')),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

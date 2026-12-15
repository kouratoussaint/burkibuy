import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../payments_widgets.dart';
import '../../../../design_system/components/mm_banner.dart';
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
import 'admin_orders_page.dart';

final adminOrderProvider = FutureProvider.autoDispose.family<AdminOrderDetail, String>(
  (ref, id) => ref.watch(adminOrdersRepositoryProvider).detail(id),
);

String _date(DateTime d) {
  final l = d.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(l.day)}/${two(l.month)}/${l.year} à ${two(l.hour)} h ${two(l.minute)}';
}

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
    await _run(
      () => ref
          .read(adminOrdersRepositoryProvider)
          .transition(d.order.id, from: d.order.status, to: t.toStatus, comment: comment),
      'Commande : ${staffStatusLabel(t.toStatus)}.',
    );
  }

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
      appBar: AppBar(title: Text(o?.number ?? 'Commande')),
      bottomNavigationBar: d == null || d.transitions.isEmpty
          ? null
          : MmActionBar(
              children: [
                for (final (i, t) in d.transitions.indexed) ...[
                  if (i > 0) const SizedBox(height: MmSpace.s2),
                  MmButton(
                    label: transitionActionLabel(t.toStatus),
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
            padding: const EdgeInsets.all(MmSizes.pageGutter),
            children: [
              MmTile(
                highlighted: true,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text('Passée le ${_date(o.createdAt)}', style: muted)),
                      StaffStatusBadge(status: o.status),
                    ],
                  ),
                  if (o.isSamplePricing) ...[
                    const SizedBox(height: MmSpace.s3),
                    const MmBanner(kind: MmBannerKind.warning, message: sampleTariffMessage),
                  ],
                ],
              ),
              const SizedBox(height: MmSpace.s3),
              MmTile(
                title: 'Client',
                icon: Icons.person_outline,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(d.customerName ?? 'Client sans nom', style: text.bodyLarge)),
                      if (d.customerId != null && perms.contains('customers.read'))
                        TextButton(
                          key: const ValueKey('order-customer-link'),
                          onPressed: () => context.push(AdminCustomerPage.routeFor(d.customerId!)),
                          child: const Text('Fiche client'),
                        ),
                    ],
                  ),
                  if (d.customerEmail != null) Text(d.customerEmail!, style: muted),
                  Text(
                    o.contactPhone == null
                        ? 'Compte supprimé : commande gardée sans données personnelles.'
                        : 'Contact de la commande : ${o.contactPhone}',
                    style: muted,
                  ),
                  if (o.contactPhone != null)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        icon: const Icon(Icons.chat_outlined),
                        label: const Text('Écrire sur WhatsApp'),
                        onPressed: () => ref.read(externalLinkLauncherProvider)(
                          Uri.https('wa.me', '/${o.contactPhone!.replaceAll('+', '')}', {
                            'text': 'Bonjour, ici la boutique MON MOOD. au sujet de votre commande ${o.number}.',
                          }),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: MmSpace.s3),
              if (o.changeRequests.isNotEmpty) ...[
                MmTile(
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
                const SizedBox(height: MmSpace.s3),
              ],
              MmTile(
                title: 'Articles',
                icon: Icons.checkroom_outlined,
                children: [
                  for (final i in o.items) ...[
                    row(i.title, fcfa(i.totalFcfa), style: text.bodyLarge),
                    Text(
                      '${i.productName}${i.originLabel}'
                      '${i.techniques.isEmpty ? '' : ' · ${i.techniques.entries.map((e) => '${e.key} : ${e.value}').join(', ')}'}',
                      style: muted,
                    ),
                    Text(i.lines.join(' · ')),
                    const SizedBox(height: MmSpace.s2),
                  ],
                ],
              ),
              const SizedBox(height: MmSpace.s3),
              MmTile(
                title: o.fulfillment.label,
                icon: o.fulfillment == Fulfillment.delivery ? Icons.local_shipping_outlined : Icons.storefront_outlined,
                children: [
                  if (o.address case final a?) ...[
                    Text('${a['label'] ?? ''} · ${a['city'] ?? ''}', style: text.bodyMedium),
                    Text([a['district'], a['sector'], a['landmark']].whereType<String>().join(' · '), style: muted),
                  ] else
                    Text(o.pickupPlace ?? 'Retrait à la boutique', style: text.bodyMedium),
                  if (o.note != null) Text('Note du client : ${o.note}', style: muted),
                ],
              ),
              const SizedBox(height: MmSpace.s3),
              MmTile(
                title: 'Montant',
                icon: Icons.receipt_long_outlined,
                children: [
                  row('Articles', fcfa(o.itemsTotalFcfa)),
                  if (o.fulfillment == Fulfillment.delivery) row('Livraison', fcfa(o.deliveryFeeFcfa)),
                  const Divider(height: MmSpace.s4),
                  row('Total', fcfa(o.totalFcfa), style: text.titleMedium),
                  Text('Paiement à la réception.', style: muted),
                ],
              ),
              const SizedBox(height: MmSpace.s3),
              PaymentsTile(order: o, staff: true, onChanged: () => ref.invalidate(adminOrderProvider(widget.orderId))),
              const SizedBox(height: MmSpace.s3),
              MmTile(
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
                          Text(e.comment ?? staffStatusLabel(e.toStatus)),
                          Text('${staffStatusLabel(e.toStatus)} · ${_date(e.at)}', style: muted),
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

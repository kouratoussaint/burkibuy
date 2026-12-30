import '../../admin/presentation/peek.dart';
import '../../admin/data/client_email_repository.dart' show customerEmailsProvider;
import '../../../core/format/date_time.dart';
import 'customer_emails_tile.dart';
import 'customer_notes_tile.dart';
import '../data/customer_notes_repository.dart' show customerNotesProvider;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../loyalty/data/loyalty_repository.dart' show customerLoyaltyProvider;
import '../../loyalty/presentation/admin_loyalty.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/tokens.g.dart';
import '../../catalog/data/catalog_repository.dart';
import '../../orders/presentation/admin/admin_order_page.dart';
import '../../orders/presentation/order_detail_page.dart' show externalLinkLauncherProvider;
import '../../orders/presentation/order_parts.dart' show mmF;
import '../../pricing/data/pricing_repository.dart' show fcfa;
import '../data/customers_repository.dart';
import 'admin_customers_page.dart';
import '../../../design_system/components/mm_tabs.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../orders/data/orders_repository.dart' show PaymentMethod;
import '../../orders/presentation/admin/admin_orders_page.dart' show StaffStatusBadge;
import '../../orders/presentation/admin/console_v3_widgets.dart' show InitialsAvatar;

final customerProvider = FutureProvider.autoDispose.family<CustomerDetail, String>(
  (ref, id) => ref.watch(customersRepositoryProvider).detail(id),
);

/// Fiche client (lot 3, maquette L3-13) : actions et chiffres en tête, puis Résumé, Commandes, Avis, Points, Notes,
/// E-mails.
class AdminCustomerPage extends ConsumerWidget {
  const AdminCustomerPage({required this.customerId, super.key});

  final String customerId;

  static const route = '/admin/clients/:id';
  static String routeFor(String id) => '/admin/clients/$id';

  Future<void> _toggle(BuildContext context, WidgetRef ref, CustomerDetail d) async {
    final suspend = !d.row.suspended;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(suspend ? 'Suspendre ce compte ?' : 'Réactiver ce compte ?'),
        content: Text(
          suspend
              ? '${d.row.displayName} ne pourra plus passer de commande ni publier d’avis. '
                    'Ses commandes en cours ne sont pas modifiées.'
              : '${d.row.displayName} pourra de nouveau commander.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Retour')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: Text(suspend ? 'Suspendre' : 'Réactiver')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(customersRepositoryProvider).setSuspended(d.row.id, suspended: suspend);
      ref.invalidate(customerProvider(customerId));
      if (context.mounted) {
        MmToast.show(context, suspend ? 'Compte suspendu.' : 'Compte réactivé.', kind: MmBannerKind.success);
      }
    } on CatalogFailure catch (e) {
      if (context.mounted) MmToast.show(context, e.message, kind: MmBannerKind.error);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = ref.watch(customerProvider(customerId));
    final d = detail.value;
    if (d == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Client')),
        body: detail.hasError
            ? Padding(
                padding: const EdgeInsets.all(MmSizes.pageGutter),
                child: MmBanner(
                  kind: MmBannerKind.error,
                  message: detail.error is CatalogFailure
                      ? (detail.error! as CatalogFailure).message
                      : 'Chargement impossible.',
                ),
              )
            : const Center(child: CircularProgressIndicator(color: MmColors.primary)),
      );
    }
    String n(String label, int count) => count > 0 ? '$label $count' : label;
    final latest = d.orders.take(3).toList();
    return MmTabbedPage(
      title: 'Client',
      header: _Header(d: d, open: ref.read(externalLinkLauncherProvider), onStatus: () => _toggle(context, ref, d)),
      onRefresh: () {
        ref
          ..invalidate(customerLoyaltyProvider(customerId))
          ..invalidate(customerEmailsProvider(customerId))
          ..invalidate(customerNotesProvider(customerId));
        return ref.refresh(customerProvider(customerId).future);
      },
      tabs: [
        (
          label: 'Résumé',
          child: MmTabList(
            children: [
              MmPanel(
                title: 'Dernières commandes',
                children: [
                  for (final o in latest) _OrderRow(o),
                  if (latest.isEmpty) const Text('Aucune commande.', style: _muted),
                ],
              ),
              _ContactCard(d: d),
              _ProfileCard(d: d),
            ],
          ),
        ),
        (
          label: n('Commandes', d.orders.length),
          child: MmTabList(
            children: [
              MmPanel(
                children: [
                  for (final (i, o) in d.orders.indexed) _OrderRow(o, divider: i > 0),
                  if (d.orders.isEmpty) const Text('Aucune commande.', style: _muted),
                ],
              ),
            ],
          ),
        ),
        (
          label: n('Avis', d.reviewsCount),
          child: MmTabList(
            children: [
              if (d.reviews.isEmpty)
                const MmPanel(children: [Text('Aucun avis.', style: _muted)])
              else
                _ReviewsCard(d: d),
            ],
          ),
        ),
        (label: 'Points', child: MmTabList(children: [CustomerLoyaltyTile(userId: customerId)])),
        (
          label: n('Notes', d.notesCount),
          child: MmTabList(
            children: [CustomerNotesTile(userId: customerId, customerName: d.row.displayName)],
          ),
        ),
        (label: 'E-mails', child: MmTabList(children: [CustomerEmailsTile(userId: customerId)])),
      ],
    );
  }
}

const _muted = TextStyle(fontSize: 12, color: MmColors.inkMuted);

/// Avatar, nom, téléphone, actions et chiffres (maquette L3-13).
class _Header extends StatelessWidget {
  const _Header({required this.d, required this.open, required this.onStatus});

  final CustomerDetail d;
  final void Function(Uri) open;
  final VoidCallback onStatus;

  @override
  Widget build(BuildContext context) {
    final r = d.row;
    final wa = r.whatsapp;
    final s = r.stats;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            InitialsAvatar(name: r.displayName, size: 58),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    r.displayName,
                    style: const TextStyle(fontFamily: MmFonts.heading, fontWeight: FontWeight.w700, fontSize: 18),
                  ),
                  Text(
                    [?wa, ?r.genderLabel, 'depuis le ${shortDate(r.createdAt)}'].join(', '),
                    style: const TextStyle(fontSize: 13, color: MmColors.inkMuted),
                  ),
                  if (r.suspended || d.insights.loyal || d.isStaff || d.isGuest)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          if (r.suspended) const SuspendedBadge(),
                          if (d.insights.loyal) const MmStatusPill(label: 'Fidèle', kind: MmPillKind.ok),
                          if (d.isStaff) const MmStatusPill(label: 'Équipe', kind: MmPillKind.info),
                          if (d.isGuest) const MmStatusPill(label: 'Sans compte', kind: MmPillKind.mute),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            MmTileAction(
              icon: Icons.chat_outlined,
              label: 'Écrire',
              color: MmColors.primary,
              onTap: wa == null ? null : () => open(Uri.https('wa.me', '/${wa.replaceAll('+', '')}')),
            ),
            MmTileAction(
              icon: Icons.call_outlined,
              label: 'Appeler',
              onTap: wa == null ? null : () => open(Uri(scheme: 'tel', path: wa)),
            ),
            if (d.canManage)
              MmTileAction(
                key: const ValueKey('customer-status'),
                icon: r.suspended ? Icons.lock_open : Icons.lock_outline,
                label: r.suspended ? 'Réactiver' : 'Suspendre',
                color: r.suspended ? MmColors.primary : MmColors.error,
                onTap: onStatus,
              ),
          ],
        ),
        const SizedBox(height: 14),
        MmFigures([
          (
            label: s.cancelledCount > 0
                ? 'commandes, dont ${s.cancelledCount} annulée${s.cancelledCount > 1 ? 's' : ''}'
                : 'commandes',
            value: '${s.ordersCount}',
          ),
          (label: 'commandé', value: mmF(s.orderedFcfa)),
          (label: 'encaissé', value: mmF(s.paidFcfa)),
          (label: 'reste à payer', value: mmF(s.balanceFcfa)),
        ]),
        const SizedBox(height: 6),
      ],
    );
  }
}

class _OrderRow extends StatelessWidget {
  const _OrderRow(this.o, {this.divider = true});

  final CustomerOrder o;
  final bool divider;

  @override
  Widget build(BuildContext context) {
    final rest = o.dueFcfa - o.paidFcfa;
    return PeekScope(
      child: MmPanelRow(
        divider: divider,
        title: PeekName(
          o.title ?? '${o.articles} article${o.articles > 1 ? 's' : ''}',
          type: PeekType.order,
          id: o.id,
          maxLines: 2,
        ),
        subtitle: [
          o.number,
          mmDateTimeShort(o.createdAt),
          if (o.status != 'cancelled' && rest > 0) 'reste ${mmF(rest)}',
        ].join(', '),
        trailing: Text(mmF(o.totalFcfa), style: const TextStyle(fontWeight: FontWeight.w700)),
        pill: StaffStatusBadge(status: o.status),
        onTap: () => context.push(AdminOrderPage.routeFor(o.id)),
      ),
    );
  }
}

class _ContactCard extends StatelessWidget {
  const _ContactCard({required this.d});

  final CustomerDetail d;

  @override
  Widget build(BuildContext context) => MmPanel(
    title: 'Coordonnées',
    children: [
      for (final a in d.addresses)
        MmPanelInfo(
          Icons.place_outlined,
          [a.city, ?a.district, if (a.sector != null) 'secteur ${a.sector}'].join(', '),
          hint: [?a.label, ?a.landmark, ?a.phone, if (a.isDefault) 'par défaut'].join(', '),
        ),
      if (d.addresses.isEmpty) const MmPanelInfo(Icons.place_outlined, 'Aucune adresse enregistrée'),
      if (d.row.email case final email?) MmPanelInfo(Icons.mail_outline, email, hint: 'E-mail du compte'),
    ],
  );
}

class _ProfileCard extends StatelessWidget {
  const _ProfileCard({required this.d});

  final CustomerDetail d;

  @override
  Widget build(BuildContext context) {
    final i = d.insights;
    final s = d.row.stats;
    final pay = PaymentMethod.values.where((m) => m.code == i.preferredPayment).firstOrNull;
    Widget kv(String a, String b) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(a, style: const TextStyle(color: MmColors.inkMuted)),
          ),
          Flexible(
            child: Text(
              b,
              textAlign: TextAlign.right,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
    return MmPanel(
      title: 'Profil',
      children: [
        kv('Client depuis', longDate(d.row.createdAt)),
        if (s.lastOrderAt != null) kv('Dernière commande', relativeDay(s.lastOrderAt!)),
        if (d.lastSeenAt != null) kv('Dernière connexion', relativeDay(d.lastSeenAt!)),
        if (i.avgBasketFcfa != null) kv('Panier moyen', fcfa(i.avgBasketFcfa!)),
        if (pay != null) kv('Paiement préféré', pay.label),
        if (i.sizes.isNotEmpty) kv('Tailles achetées', i.sizes.join(', ')),
        if (i.topCategory != null) kv('Catégorie préférée', i.topCategory!),
        kv('Profil', d.profileCompleted ? 'complet' : 'profil incomplet'),
      ],
    );
  }
}

class _ReviewsCard extends StatelessWidget {
  const _ReviewsCard({required this.d});

  final CustomerDetail d;

  @override
  Widget build(BuildContext context) {
    final avg = d.reviews.fold<int>(0, (n, r) => n + r.rating) / d.reviews.length;
    return MmPanel(
      title: 'Avis publiés',
      trailing: Text('${d.reviewsCount} · moyenne ${avg.toStringAsFixed(1).replaceAll('.', ',')}', style: _muted),
      children: [
        for (final r in d.reviews)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    for (var k = 1; k <= 5; k++)
                      Icon(
                        k <= r.rating ? Icons.star_rounded : Icons.star_outline_rounded,
                        size: 15,
                        color: MmColors.rating,
                      ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        r.productName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                      ),
                    ),
                    if (r.hidden) const MmStatusPill(label: 'Masqué', kind: MmPillKind.mute),
                  ],
                ),
                if (r.comment != null) Text('« ${r.comment} »', style: _muted),
              ],
            ),
          ),
      ],
    );
  }
}

/// « 12 mars 2026 ».
String longDate(DateTime d) {
  const m = [
    'janvier',
    'février',
    'mars',
    'avril',
    'mai',
    'juin',
    'juillet',
    'août',
    'septembre',
    'octobre',
    'novembre',
    'décembre',
  ];
  return '${d.day} ${m[d.month - 1]} ${d.year}';
}

/// « aujourd'hui », « hier », « il y a 4 jours », sinon la date.
String relativeDay(DateTime d, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final days = DateTime(n.year, n.month, n.day).difference(DateTime(d.year, d.month, d.day)).inDays;
  return switch (days) {
    <= 0 => 'aujourd’hui',
    1 => 'hier',
    < 30 => 'il y a $days jours',
    _ => shortDate(d),
  };
}

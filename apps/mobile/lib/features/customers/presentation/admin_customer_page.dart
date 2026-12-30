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
import '../../pricing/data/pricing_repository.dart' show fcfa;
import '../data/customers_repository.dart';
import 'admin_customers_page.dart';
import '../../../design_system/components/mm_tone.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../catalog/presentation/shop/shop_widgets.dart' show CatalogImage;
import '../../orders/data/orders_repository.dart' show PaymentMethod;
import '../../orders/presentation/admin/admin_orders_page.dart' show StaffStatusBadge;
import '../../orders/presentation/admin/console_v3_widgets.dart' show ConsoleCard, KpiCard, initialsOf;

final customerProvider = FutureProvider.autoDispose.family<CustomerDetail, String>(
  (ref, id) => ref.watch(customersRepositoryProvider).detail(id),
);

/// Fiche client (lot 8.4, maquette ADM4-Fiche-client) : bandeau et actions, chiffres, commandes, profil calculé,
/// adresses, avis, suspension.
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
    final open = ref.read(externalLinkLauncherProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Fiche client')),
      body: switch (detail) {
        AsyncError(:final error) => Padding(
          padding: const EdgeInsets.all(MmSizes.pageGutter),
          child: MmBanner(
            kind: MmBannerKind.error,
            message: error is CatalogFailure ? error.message : 'Chargement impossible.',
          ),
        ),
        AsyncData(value: final d) => RefreshIndicator(
          color: MmColors.primary,
          onRefresh: () {
            ref.invalidate(customerLoyaltyProvider(customerId));
            ref.invalidate(customerEmailsProvider(customerId));
            ref.invalidate(customerNotesProvider(customerId));
            return ref.refresh(customerProvider(customerId).future);
          },
          child: ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              _Hero(d: d, open: open),
              _Kpis(d: d),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                child: CustomerNotesTile(userId: customerId, customerName: d.row.displayName),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                child: CustomerLoyaltyTile(userId: customerId),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                child: CustomerEmailsTile(userId: customerId),
              ),
              _OrdersCard(d: d),
              _ProfileCard(d: d),
              _AddressesCard(d: d),
              if (d.reviews.isNotEmpty) _ReviewsCard(d: d),
              if (d.canManage)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 14, 12, 0),
                  child: OutlinedButton.icon(
                    key: const ValueKey('customer-status'),
                    style: d.row.suspended
                        ? null
                        : OutlinedButton.styleFrom(
                            foregroundColor: MmColors.error,
                            side: const BorderSide(color: MmColors.error),
                            minimumSize: const Size.fromHeight(46),
                          ),
                    icon: Icon(d.row.suspended ? Icons.lock_open : Icons.block),
                    label: Text(d.row.suspended ? 'Réactiver le compte' : 'Suspendre le compte'),
                    onPressed: () => _toggle(context, ref, d),
                  ),
                ),
            ],
          ),
        ),
        _ => const Center(child: CircularProgressIndicator(color: MmColors.primary)),
      },
    );
  }
}

const _muted = TextStyle(fontSize: 12, color: MmColors.inkMuted);

/// Bandeau sombre : avatar, contact, pastilles (fidèle, compte ou invité, statut), actions rapides.
class _Hero extends StatelessWidget {
  const _Hero({required this.d, required this.open});

  final CustomerDetail d;
  final void Function(Uri) open;

  @override
  Widget build(BuildContext context) {
    final r = d.row;
    Widget action(String label, IconData icon, Color bg, Color fg, VoidCallback? onTap) => Expanded(
      child: Material(
        color: onTap == null ? bg.withValues(alpha: .4) : bg,
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: onTap,
          child: SizedBox(
            height: 40,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 16, color: fg),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: 13),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return Container(
      color: mmConsoleDark,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 28,
                backgroundColor: MmColors.primary,
                child: Text(
                  initialsOf(r.displayName),
                  style: const TextStyle(color: MmColors.onPrimary, fontWeight: FontWeight.w700, fontSize: 20),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      r.displayName,
                      style: const TextStyle(
                        color: Colors.white,
                        fontFamily: MmFonts.heading,
                        fontWeight: FontWeight.w700,
                        fontSize: 19,
                      ),
                    ),
                    Text(
                      [?r.whatsapp, if (r.name != null) ?r.email].join(' · '),
                      style: const TextStyle(color: Color(0xFFD1D5DB), fontSize: 13),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        if (d.insights.loyal) const MmStatusPill(label: 'Fidèle', kind: MmPillKind.orange),
                        MmStatusPill(label: d.isGuest ? 'Invité' : 'Compte', kind: MmPillKind.info),
                        if (d.isStaff) const MmStatusPill(label: 'Équipe', kind: MmPillKind.mute),
                        if (d.notesCount > 0)
                          MmStatusPill(
                            label: '${d.notesCount} note${d.notesCount > 1 ? 's' : ''}',
                            kind: MmPillKind.warn,
                          ),
                        r.suspended ? const SuspendedBadge() : const MmStatusPill(label: 'Actif', kind: MmPillKind.ok),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              action(
                'Appeler',
                Icons.call,
                const Color(0x1FFFFFFF),
                Colors.white,
                r.whatsapp == null ? null : () => open(Uri(scheme: 'tel', path: r.whatsapp)),
              ),
              const SizedBox(width: 8),
              action(
                'WhatsApp',
                Icons.chat,
                const Color(0xFF25D366),
                Colors.white,
                r.whatsapp == null ? null : () => open(Uri.https('wa.me', '/${r.whatsapp!.replaceAll('+', '')}')),
              ),
              const SizedBox(width: 8),
              action(
                'E-mail',
                Icons.mail_outline,
                const Color(0x1FFFFFFF),
                Colors.white,
                r.email == null ? null : () => open(Uri(scheme: 'mailto', path: r.email)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Kpis extends StatelessWidget {
  const _Kpis({required this.d});

  final CustomerDetail d;

  @override
  Widget build(BuildContext context) {
    final s = d.row.stats;
    Widget k(String label, String value, IconData icon, Color color, {Key? key, Color bg = MmColors.tile}) => Expanded(
      child: KpiCard(
        label: label,
        icon: icon,
        color: color,
        child: Container(
          color: bg == MmColors.tile ? null : bg,
          child: Text(
            value,
            key: key,
            style: const TextStyle(fontFamily: MmFonts.heading, fontWeight: FontWeight.w700, fontSize: 17),
          ),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      child: Column(
        children: [
          Row(
            children: [
              k(
                'Commandes',
                '${s.ordersCount}${s.cancelledCount > 0 ? ' (dont ${s.cancelledCount} annulée${s.cancelledCount > 1 ? 's' : ''})' : ''}',
                Icons.inventory_2_outlined,
                const Color(0xFF1D4ED8),
              ),
              const SizedBox(width: 8),
              k(
                'Commandé',
                fcfa(s.orderedFcfa),
                Icons.shopping_bag_outlined,
                MmColors.primary,
                key: const ValueKey('customer-ordered'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              k('Encaissé', fcfa(s.paidFcfa), Icons.payments_outlined, const Color(0xFF047857)),
              const SizedBox(width: 8),
              k('Reste à payer', fcfa(s.balanceFcfa), Icons.schedule, const Color(0xFF9A3412)),
            ],
          ),
        ],
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.title, required this.icon, required this.children, this.trailing});

  final String title;
  final IconData icon;
  final List<Widget> children;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => ConsoleCard(title: title, icon: icon, trailing: trailing, children: children);
}

class _OrdersCard extends StatelessWidget {
  const _OrdersCard({required this.d});

  final CustomerDetail d;

  @override
  Widget build(BuildContext context) => _Card(
    title: 'Commandes',
    icon: Icons.inventory_2_outlined,
    trailing: d.orders.isEmpty ? null : Text('${d.orders.length}', style: _muted),
    children: [
      if (d.orders.isEmpty) const Text('Aucune commande.', style: _muted),
      for (final (i, o) in d.orders.indexed)
        InkWell(
          onTap: () => context.push(AdminOrderPage.routeFor(o.id)),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(
              border: i == 0 ? null : const Border(top: BorderSide(color: MmColors.background)),
            ),
            child: PeekScope(
              child: Row(
                children: [
                  for (final t in o.thumbs.take(2))
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: SizedBox.square(
                          dimension: 36,
                          child: ColoredBox(
                            color: MmColors.background,
                            child: CatalogImage(path: t, decodeWidth: 120),
                          ),
                        ),
                      ),
                    ),
                  if (o.thumbs.isEmpty)
                    Container(
                      width: 36,
                      height: 36,
                      margin: const EdgeInsets.only(right: 4),
                      decoration: BoxDecoration(color: MmColors.iconTint, borderRadius: BorderRadius.circular(8)),
                      child: const Icon(Icons.receipt_long_outlined, size: 18),
                    ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        PeekName(
                          '${o.number} · ${fcfa(o.totalFcfa)}',
                          type: PeekType.order,
                          id: o.id,
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                        ),
                        Text(
                          [
                            mmDateTime(o.createdAt),
                            '${o.articles} article${o.articles > 1 ? 's' : ''}',
                            if (o.status != 'cancelled' && o.paidFcfa < o.dueFcfa)
                              'reste ${fcfa(o.dueFcfa - o.paidFcfa)}',
                          ].join(' · '),
                          style: _muted,
                        ),
                      ],
                    ),
                  ),
                  StaffStatusBadge(status: o.status),
                ],
              ),
            ),
          ),
        ),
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
    return _Card(
      title: 'Profil',
      icon: Icons.person_outline,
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

class _AddressesCard extends StatelessWidget {
  const _AddressesCard({required this.d});

  final CustomerDetail d;

  @override
  Widget build(BuildContext context) => _Card(
    title: 'Adresses',
    icon: Icons.place_outlined,
    trailing: d.addresses.isEmpty ? null : Text('${d.addresses.length}', style: _muted),
    children: [
      if (d.addresses.isEmpty) const Text('Aucune adresse enregistrée.', style: _muted),
      for (final (i, a) in d.addresses.indexed)
        Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            border: i == 0 ? null : const Border(top: BorderSide(color: MmColors.background)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(color: MmColors.iconTint, borderRadius: BorderRadius.circular(10)),
                child: const Icon(Icons.location_on, size: 18, color: MmColors.primary),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            [?a.label, a.city].join(' · '),
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        if (a.isDefault) ...[
                          const SizedBox(width: 6),
                          const MmStatusPill(label: 'Par défaut', kind: MmPillKind.mute),
                        ],
                      ],
                    ),
                    Text(
                      [?a.district, if (a.sector != null) 'secteur ${a.sector}', ?a.landmark, ?a.phone].join(' · '),
                      style: _muted,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
    ],
  );
}

class _ReviewsCard extends StatelessWidget {
  const _ReviewsCard({required this.d});

  final CustomerDetail d;

  @override
  Widget build(BuildContext context) {
    final avg = d.reviews.fold<int>(0, (n, r) => n + r.rating) / d.reviews.length;
    return _Card(
      title: 'Avis publiés',
      icon: Icons.star_outline_rounded,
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

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_tone.dart';
import '../../../design_system/tokens.g.dart';
import '../data/notifications_repository.dart';
import 'admin_notifications_page.dart';
import '../../../design_system/components/mm_v2.dart';
import 'notification_preferences_page.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../orders/presentation/checkout_page.dart' show ordersRepositoryProvider;
import 'blocked_notice.dart';
import '../../daily/daily.dart';

final notificationsRepositoryProvider = Provider<NotificationsRepository>(
  (ref) => NotificationsRepository(ref.watch(supabaseClientProvider)),
);

/// Notifications de l'utilisateur, en direct ; les plus récentes d'abord.
final notificationsProvider = StreamProvider.autoDispose<List<AppNotification>>(
  (ref) => (ref..watch(currentUserIdProvider))
      .watch(notificationsRepositoryProvider)
      .watch()
      .map((l) => [...l]..sort((a, b) => b.createdAt.compareTo(a.createdAt))),
);

final unreadNotificationsProvider = Provider.autoDispose<int>(
  (ref) => (ref.watch(notificationsProvider).value ?? const <AppNotification>[]).where((n) => n.unread).length,
);

/// Cloche de l'accueil, avec le nombre de notifications non lues.
class NotificationBell extends ConsumerWidget {
  const NotificationBell({super.key, this.color = MmColors.ink});

  final Color color;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unread = ref.watch(unreadNotificationsProvider);
    return IconButton(
      tooltip: unread == 0 ? 'Notifications' : 'Notifications, $unread non lue${unread > 1 ? 's' : ''}',
      icon: Badge(
        isLabelVisible: unread > 0,
        backgroundColor: MmColors.brandYellow,
        textColor: MmColors.ink,
        label: Text(unread > 99 ? '99+' : '$unread'),
        child: Icon(Icons.notifications_none, color: color),
      ),
      onPressed: () => context.push(NotificationsPage.route),
    );
  }
}

/// Centre de notifications (v2, lot 10.2) : Toutes / Commandes / Promotions / Compte, groupes par jour,
/// point orange tant qu'une notification n'est pas lue ; un appui ouvre l'écran concerné.
class NotificationsPage extends ConsumerStatefulWidget {
  const NotificationsPage({super.key, this.now});

  static const route = '/notifications';

  /// Horloge injectable (tests).
  final DateTime Function()? now;

  @override
  ConsumerState<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends ConsumerState<NotificationsPage> {
  String? _category;

  Future<void> _open(AppNotification n) async {
    if (n.unread) await ref.read(notificationsRepositoryProvider).markRead([n.id]);
    if (n.route == null || !mounted) return;
    // L'accueil ne s'empile pas sur lui-même (annonce qui l'ouvre).
    final (:route, :sendId) = splitDailyRoute(n.route!);
    if (sendId != null) ref.read(dailyRepositoryProvider).opened(sendId);
    route == '/accueil' ? context.go(route) : await context.push(route);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    final notifications = ref.watch(notificationsProvider);
    final all = notifications.value ?? const <AppNotification>[];
    // Argent : retraits, règlements, paiements, relevés. « Compte » : le reste du compte et du système.
    bool inCategory(AppNotification n) => switch (_category) {
      null => true,
      'unread' => n.unread,
      'money' => n.isMoney,
      'orders' => n.category == 'orders' && !n.isMoney,
      'account' => (n.category == 'account' || n.category == 'system') && !n.isMoney,
      final c => n.category == c,
    };
    final list = all.where(inCategory).toList();
    final now = (widget.now ?? DateTime.now)();
    final unread = all.where((n) => n.unread).length;

    final groups = <String, List<AppNotification>>{};
    for (final n in list) {
      groups.putIfAbsent(_dayLabel(n.createdAt, now), () => []).add(n);
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        actions: [
          IconButton(
            tooltip: 'Tout marquer comme lu',
            icon: const Icon(Icons.done_all_rounded),
            color: MmColors.primary,
            onPressed: unread == 0 ? null : () => ref.read(notificationsRepositoryProvider).markRead(),
          ),
          IconButton(
            tooltip: 'Préférences de notification',
            icon: const Icon(Icons.tune, color: MmColors.ink),
            onPressed: () => context.push(NotificationPreferencesPage.route),
          ),
          if (perms.contains('notifications.manage'))
            IconButton(
              tooltip: 'Canaux et modèles',
              icon: const Icon(Icons.settings_outlined, color: MmColors.primary),
              onPressed: () => context.push(AdminNotificationsPage.route),
            ),
        ],
      ),
      body: switch (notifications) {
        AsyncError(:final error) when notifications.value == null => MmErrorState(
          message: 'Chargement des notifications impossible.',
          offline: mmIsOffline(error),
          onRetry: () => ref.invalidate(notificationsProvider),
        ),
        _ when notifications.value == null => const MmListSkeleton(),
        _ => ListView(
          padding: const EdgeInsets.all(MmSizes.pageGutter),
          children: [
            const BlockedNotice(margin: EdgeInsets.only(bottom: MmSpace.s4)),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              child: Row(
                spacing: MmSpace.s2,
                children: [
                  for (final (code, label) in [
                    (null, 'Toutes'),
                    ('unread', unread > 0 ? 'Non lues $unread' : 'Non lues'),
                    ('orders', 'Commandes'),
                    if (all.any((n) => n.isMoney)) ('money', 'Argent'),
                    ('promotions', 'Promotions'),
                    ('account', 'Compte'),
                  ])
                    ChoiceChip(
                      label: Text(label),
                      selected: _category == code,
                      onSelected: (_) => setState(() => _category = code),
                    ),
                ],
              ),
            ),
            const SizedBox(height: MmSpace.s2),
            if (list.isEmpty)
              MmEmptyState(
                icon: Icons.notifications_none_rounded,
                title: _category == 'unread' ? 'Tout est lu' : 'Aucune notification',
                message: 'Vous serez prévenu ici à chaque étape de vos commandes.',
              ),
            for (final entry in groups.entries) ...[
              Text(entry.key, style: text.titleMedium),
              const SizedBox(height: MmSpace.s2),
              Material(
                color: MmColors.tile,
                borderRadius: BorderRadius.circular(14),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (i, n) in entry.value.indexed) ...[
                      if (i > 0) const Divider(height: 1, color: MmColors.border),
                      _NotificationRow(notification: n, now: now, onTap: () => _open(n)),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: MmSpace.s4),
            ],
          ],
        ),
      },
    );
  }

  static String _dayLabel(DateTime at, DateTime now) {
    final d = DateTime(at.toLocal().year, at.toLocal().month, at.toLocal().day);
    final today = DateTime(now.year, now.month, now.day);
    final diff = today.difference(d).inDays;
    if (diff <= 0) return 'Aujourd’hui';
    if (diff == 1) return 'Hier';
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)}/${d.year}';
  }
}

/// « Il y a 12 min », « Il y a 1 h », « Hier à 17:24 », « 12/12/2026 à 09:05 ».
String relativeTime(DateTime at, DateTime now) {
  final l = at.toLocal();
  final diff = now.difference(l);
  String two(int v) => v.toString().padLeft(2, '0');
  final hm = '${two(l.hour)}:${two(l.minute)}';
  if (diff.inMinutes < 1) return 'À l’instant';
  if (diff.inMinutes < 60) return 'Il y a ${diff.inMinutes} min';
  final sameDay = l.year == now.year && l.month == now.month && l.day == now.day;
  if (sameDay) return 'Il y a ${diff.inHours} h';
  final yesterday = now.subtract(const Duration(days: 1));
  if (l.year == yesterday.year && l.month == yesterday.month && l.day == yesterday.day) return 'Hier à $hm';
  return '${two(l.day)}/${two(l.month)}/${l.year} à $hm';
}

class _NotificationRow extends StatelessWidget {
  const _NotificationRow({required this.notification, required this.now, required this.onTap});

  final AppNotification notification;
  final DateTime now;
  final VoidCallback onTap;

  /// Une icône et une couleur par sujet (mêmes sens que les consoles) : ambre = à faire ou en attente, vert = argent
  /// et terminé, bleu = en cours, rouge = problème, violet = annonce.
  static (IconData, MmTone) _look(AppNotification n) => switch (n.templateCode ?? '') {
    'order.receipt_reminder' => (Icons.inventory_2_outlined, MmTone.wait),
    'team.order.late' || 'shop.order_reminder' => (MmIcons.late, MmTone.wait),
    'shop.debt_warning' || 'shop.debt_blocked' => (Icons.warning_amber_rounded, MmTone.bad),
    'shop.suspended' ||
    'shop.product_withdrawn' ||
    'shop.banner_removed' ||
    'review.photo_hidden' => (Icons.lock_outline, MmTone.bad),
    'shop.reopened' || 'shop.badge_approved' => (MmIcons.shops, MmTone.ok),
    'shop.badge_rejected' => (Icons.verified_outlined, MmTone.bad),
    'shop.statement_ready' => (Icons.description_outlined, MmTone.ok),
    'alert.back_in_stock' => (MmIcons.lowStock, MmTone.ok),
    'alert.price_drop' => (Icons.trending_down, MmTone.bad),
    'promo.announcement' => (Icons.notifications_none_rounded, MmTone.note),
    'team.customer.created' || 'team.invitation' => (Icons.person_outline, MmTone.info),
    'order.correction_requested' || 'order.delivery_failed' => (Icons.warning_amber_rounded, MmTone.wait),
    final c when c.contains('stock') => (MmIcons.lowStock, MmTone.bad),
    final c when c.contains('cancelled') || c.contains('rejected') || c.contains('refused') => (
      Icons.close_rounded,
      MmTone.bad,
    ),
    final c when c.contains('return') => (Icons.assignment_return_outlined, MmTone.wait),
    final c when c.startsWith('loyalty.') || c.startsWith('review.') => (Icons.star_outline_rounded, MmTone.wait),
    final c when c.contains('proof') => (MmIcons.proofs, MmTone.wait),
    _ when n.isMoney => (MmIcons.cashedSellers, MmTone.ok),
    'order.out_for_delivery' || 'team.delivery.assigned' => (MmIcons.codUpcoming, MmTone.info),
    'order.approved' ||
    'order.delivered' ||
    'order.collected' ||
    'order.ready' ||
    'order.ready_for_pickup' ||
    'order.receipt_confirmed' => (Icons.check_rounded, MmTone.ok),
    'order.received' || 'team.order.received' || 'shop.order_received' => (MmIcons.orders, MmTone.wait),
    final c when c.contains('order') => (MmIcons.orders, MmTone.info),
    _ => (Icons.notifications_none_rounded, MmTone.mute),
  };

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final n = notification;
    final (icon, tone) = _look(n);
    return Semantics(
      button: true,
      label: n.unread ? 'Non lue' : null,
      child: InkWell(
        onTap: onTap,
        child: Ink(
          color: n.unread ? MmColors.iconTint : null,
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MmToneIcon(icon, tone: tone, size: 42),
              const SizedBox(width: MmSpace.s3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      n.title,
                      style: text.bodyLarge?.copyWith(fontWeight: n.unread ? FontWeight.w700 : FontWeight.w500),
                    ),
                    Text(n.body, style: text.bodyMedium),
                    Text(relativeTime(n.createdAt, now), style: text.bodySmall?.copyWith(color: MmColors.inkMuted)),
                    // Lot C3 : « J'ai bien reçu » directement depuis le rappel.
                    if (n.templateCode == 'order.receipt_reminder' && receiptOrderId(n.route) != null)
                      _ReceiptActions(notification: n, orderId: receiptOrderId(n.route)!),
                  ],
                ),
              ),
              if (n.unread)
                Container(
                  key: ValueKey('unread-${n.id}'),
                  margin: const EdgeInsets.only(left: MmSpace.s2, top: 6),
                  width: 10,
                  height: 10,
                  decoration: const BoxDecoration(color: MmColors.primary, shape: BoxShape.circle),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Commande d'un rappel « J'ai bien reçu » : « /commandes/id-de-la-commande ».
String? receiptOrderId(String? route) {
  final m = RegExp(r'^/commandes/([0-9a-f-]{36})$').firstMatch(route ?? '');
  return m?.group(1);
}

class _ReceiptActions extends ConsumerStatefulWidget {
  const _ReceiptActions({required this.notification, required this.orderId});

  final AppNotification notification;
  final String orderId;

  @override
  ConsumerState<_ReceiptActions> createState() => _ReceiptActionsState();
}

class _ReceiptActionsState extends ConsumerState<_ReceiptActions> {
  bool _busy = false;
  bool _done = false;

  Future<void> _confirm() async {
    setState(() => _busy = true);
    try {
      await ref.read(ordersRepositoryProvider).confirmReceived(widget.orderId);
      if (widget.notification.unread) {
        await ref.read(notificationsRepositoryProvider).markRead([widget.notification.id]);
      }
      if (!mounted) return;
      setState(() => _done = true);
      MmToast.show(context, 'Merci, c’est confirmé.', kind: MmBannerKind.success);
    } catch (e) {
      if (mounted) {
        MmToast.show(context, mmErrorMessage(e, 'Confirmation impossible. Réessayez.'), kind: MmBannerKind.error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_done) {
      return const Padding(
        padding: EdgeInsets.only(top: MmSpace.s2),
        child: Text(
          'Réception confirmée.',
          style: TextStyle(color: MmColors.success, fontWeight: FontWeight.w600),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: MmSpace.s2),
      child: Wrap(
        spacing: MmSpace.s2,
        runSpacing: MmSpace.s2,
        children: [
          FilledButton.icon(
            key: ValueKey('receipt-ok-${widget.orderId}'),
            onPressed: _busy ? null : _confirm,
            icon: const Icon(Icons.check, size: 18),
            label: const Text('J’ai bien reçu'),
          ),
          OutlinedButton.icon(
            key: ValueKey('receipt-problem-${widget.orderId}'),
            onPressed: _busy ? null : () => context.push('/commandes/${widget.orderId}'),
            icon: const Icon(Icons.warning_amber_rounded, size: 18),
            label: const Text('Un problème'),
          ),
        ],
      ),
    );
  }
}

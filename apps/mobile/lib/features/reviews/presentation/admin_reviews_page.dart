import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/components/mm_v2.dart';
import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_text_field.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/tokens.g.dart';
import '../../catalog/data/catalog_repository.dart';
import '../data/reviews_repository.dart';
import 'review_widgets.dart';

import 'package:go_router/go_router.dart';

import '../../catalog/presentation/shop/shop_widgets.dart' show CatalogImage;
import '../../customers/presentation/admin_customer_page.dart';
import '../../customers/presentation/admin_customers_page.dart' show shortDate;
import '../../orders/data/orders_repository.dart' show PaymentMethod;
import '../../orders/presentation/admin/admin_order_page.dart';
import '../../orders/presentation/admin/admin_orders_page.dart' show StaffStatusBadge;
import '../../orders/presentation/admin/console_v3_widgets.dart' show InitialsAvatar;
import '../../orders/presentation/order_detail_page.dart' show externalLinkLauncherProvider;
import '../../pricing/data/pricing_repository.dart' show fcfa;

final adminReviewsProvider = FutureProvider.autoDispose.family<List<AdminReview>, String?>(
  (ref, status) => ref.watch(reviewsRepositoryProvider).adminList(status: status),
);

final adminReviewStatsProvider = FutureProvider.autoDispose<ReviewStats>(
  (ref) => ref.watch(reviewsRepositoryProvider).adminStats(),
);

/// Zone ouverte sous un avis : le client ou la commande (une seule à la fois).
enum _Panel { customer, order }

/// Modération des avis (lot 7.3, catalog.manage ; maquette ADM4-Avis) : statistiques, filtres, masquer avec un motif
/// communiqué au client ou remettre en ligne ; le nom du client et le numéro de commande ouvrent une zone de résumé.
class AdminReviewsPage extends ConsumerStatefulWidget {
  const AdminReviewsPage({super.key});

  static const route = '/admin/avis';

  @override
  ConsumerState<AdminReviewsPage> createState() => _AdminReviewsPageState();
}

class _AdminReviewsPageState extends ConsumerState<AdminReviewsPage> {
  String? _status;
  bool _lowOnly = false;
  bool _busy = false;
  (String, _Panel)? _open;

  void _toggle(String id, _Panel p) => setState(() => _open = _open == (id, p) ? null : (id, p));

  Future<void> _set(AdminReview r, {required bool visible}) async {
    String? reason;
    if (!visible) {
      reason = await showDialog<String>(context: context, builder: (_) => const _HideDialog());
      if (reason == null) return;
    }
    setState(() => _busy = true);
    try {
      await ref.read(reviewsRepositoryProvider).setVisibility(r.id, visible: visible, reason: reason);
      ref
        ..invalidate(adminReviewsProvider)
        ..invalidate(adminReviewStatsProvider)
        ..invalidate(ratingSummariesProvider);
      if (mounted) MmToast.show(context, visible ? 'Avis remis en ligne.' : 'Avis masqué.', kind: MmBannerKind.success);
    } on CatalogFailure catch (e) {
      if (mounted) MmToast.show(context, e.message, kind: MmBannerKind.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    if (!perms.contains('catalog.manage')) {
      return Scaffold(
        appBar: AppBar(title: const Text('Avis clients')),
        body: const Padding(
          padding: EdgeInsets.all(MmSizes.pageGutter),
          child: MmBanner(kind: MmBannerKind.info, message: 'La modération des avis demande la permission catalogue.'),
        ),
      );
    }
    final reviews = ref.watch(adminReviewsProvider(_status));
    final stats = ref.watch(adminReviewStatsProvider).value;
    return Scaffold(
      appBar: AppBar(title: const Text('Avis clients')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
        children: [
          if (stats != null && stats.total > 0) _StatsCard(stats: stats),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final (code, label, n) in [
                  (null, 'Tous', stats?.total),
                  ('unanswered', 'Sans réponse', null),
                  ('answered', 'Avec réponse', null),
                  ('visible', 'En ligne', stats?.visible),
                  ('hidden', 'Masqués', stats?.hidden),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(n == null ? label : '$label $n'),
                      selected: _status == code && !_lowOnly,
                      showCheckmark: false,
                      selectedColor: MmColors.ink,
                      labelStyle: TextStyle(
                        color: _status == code && !_lowOnly ? Colors.white : MmColors.ink,
                        fontWeight: FontWeight.w600,
                      ),
                      onSelected: (_) => setState(() {
                        _status = code;
                        _lowOnly = false;
                      }),
                    ),
                  ),
                ChoiceChip(
                  label: Text('1-2 ★${stats == null ? '' : ' ${stats.low}'}'),
                  selected: _lowOnly,
                  showCheckmark: false,
                  selectedColor: MmColors.ink,
                  labelStyle: TextStyle(color: _lowOnly ? Colors.white : MmColors.ink, fontWeight: FontWeight.w600),
                  onSelected: (_) => setState(() {
                    _status = null;
                    _lowOnly = !_lowOnly;
                  }),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          switch (reviews) {
            AsyncError(:final error) => MmBanner(
              kind: MmBannerKind.error,
              message: error is CatalogFailure ? error.message : 'Chargement impossible.',
            ),
            AsyncData(:final value) when value.where((r) => !_lowOnly || r.rating <= 2).isEmpty => const MmEmptyState(
              icon: Icons.star_outline_rounded,
              title: 'Aucun avis.',
            ),
            AsyncData(:final value) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final r in value.where((r) => !_lowOnly || r.rating <= 2))
                  _ReviewCard(
                    key: ValueKey('review-${r.id}'),
                    review: r,
                    busy: _busy,
                    open: _open?.$1 == r.id ? _open!.$2 : null,
                    canCustomer: perms.contains('customers.read'),
                    canOrder: perms.contains('orders.read'),
                    onToggle: (p) => _toggle(r.id, p),
                    onVisibility: () => _set(r, visible: r.hidden),
                  ),
              ],
            ),
            _ => const MmListSkeleton(),
          },
        ],
      ),
    );
  }
}

class _StatsCard extends StatelessWidget {
  const _StatsCard({required this.stats});

  final ReviewStats stats;

  @override
  Widget build(BuildContext context) {
    final max = stats.byRating.values.fold<int>(1, (a, b) => b > a ? b : a);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: MmColors.tile, borderRadius: BorderRadius.circular(14)),
      child: Column(
        children: [
          Row(
            children: [
              Column(
                children: [
                  Text(
                    stats.average.toStringAsFixed(1).replaceAll('.', ','),
                    key: const ValueKey('reviews-average'),
                    style: const TextStyle(fontFamily: MmFonts.heading, fontSize: 36, fontWeight: FontWeight.w700),
                  ),
                  RatingStars(rating: stats.average, size: 14),
                  Text('${stats.total} avis', style: const TextStyle(fontSize: 12, color: MmColors.inkMuted)),
                ],
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  children: [
                    for (var k = 5; k >= 1; k--)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Row(
                          children: [
                            SizedBox(width: 12, child: Text('$k', style: const TextStyle(fontSize: 12))),
                            const Icon(Icons.star_rounded, size: 13, color: MmColors.rating),
                            const SizedBox(width: 6),
                            Expanded(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(3),
                                child: LinearProgressIndicator(
                                  value: (stats.byRating[k] ?? 0) / max,
                                  minHeight: 6,
                                  color: MmColors.rating,
                                  backgroundColor: MmColors.background,
                                ),
                              ),
                            ),
                            SizedBox(
                              width: 26,
                              child: Text(
                                '${stats.byRating[k] ?? 0}',
                                textAlign: TextAlign.right,
                                style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              for (final (l, v, ic, c) in [
                ('En ligne', stats.visible, Icons.check, const Color(0xFF047857)),
                ('Masqués', stats.hidden, Icons.visibility_off_outlined, MmColors.error),
                ('Cette semaine', stats.week, Icons.schedule, const Color(0xFF1D4ED8)),
              ]) ...[
                if (l != 'En ligne') const SizedBox(width: 6),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(color: MmColors.background, borderRadius: BorderRadius.circular(10)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(ic, size: 13, color: c),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                l,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 11, color: MmColors.inkMuted),
                              ),
                            ),
                          ],
                        ),
                        Text(
                          '$v',
                          style: const TextStyle(
                            fontFamily: MmFonts.heading,
                            fontWeight: FontWeight.w700,
                            fontSize: 16,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _ReviewCard extends ConsumerWidget {
  const _ReviewCard({
    super.key,
    required this.review,
    required this.busy,
    required this.open,
    required this.canCustomer,
    required this.canOrder,
    required this.onToggle,
    required this.onVisibility,
  });

  final AdminReview review;
  final bool busy;
  final _Panel? open;
  final bool canCustomer;
  final bool canOrder;
  final ValueChanged<_Panel> onToggle;
  final VoidCallback onVisibility;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = review;
    const muted = TextStyle(fontSize: 12, color: MmColors.inkMuted);
    Widget link(String label, IconData icon, _Panel p, Key key) => InkWell(
      key: key,
      borderRadius: BorderRadius.circular(8),
      onTap: () => onToggle(p),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: MmColors.inkMuted),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF1D4ED8),
                decoration: TextDecoration.underline,
                decorationColor: const Color(0xFF1D4ED8),
                backgroundColor: open == p ? const Color(0xFFE8F0FE) : null,
              ),
            ),
          ],
        ),
      ),
    );
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: MmColors.tile, borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: SizedBox.square(
                  dimension: 44,
                  child: ColoredBox(
                    color: MmColors.background,
                    child: CatalogImage(path: r.thumb, decodeWidth: 140),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(r.productName, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                    Row(
                      children: [
                        RatingStars(rating: r.rating.toDouble(), size: 14),
                        const SizedBox(width: 6),
                        Text(shortDate(r.createdAt.toLocal()), style: muted),
                      ],
                    ),
                  ],
                ),
              ),
              MmStatusPill(label: r.hidden ? 'Masqué' : 'En ligne', kind: r.hidden ? MmPillKind.mute : MmPillKind.ok),
            ],
          ),
          if (r.comment != null) ...[const SizedBox(height: 8), Text(r.comment!, style: const TextStyle(fontSize: 14))],
          if (r.hidden) Text('Masqué : ${r.hiddenReason}', style: muted),
          ReviewReplyArea(key: ValueKey('reply-${r.id}-${r.reply}'), review: r),
          const SizedBox(height: 4),
          Row(
            children: [
              Flexible(child: link(r.author, Icons.person_outline, _Panel.customer, ValueKey('review-author-${r.id}'))),
              const SizedBox(width: 10),
              link(r.orderNumber, Icons.inventory_2_outlined, _Panel.order, ValueKey('review-order-${r.id}')),
              const Spacer(),
              TextButton(
                onPressed: busy ? null : onVisibility,
                child: Text(r.hidden ? 'Remettre en ligne' : 'Masquer'),
              ),
            ],
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            alignment: Alignment.topCenter,
            child: switch (open) {
              _Panel.customer => _CustomerPanel(r: r, canOpen: canCustomer, onClose: () => onToggle(_Panel.customer)),
              _Panel.order => _OrderPanel(r: r, canOpen: canOrder, onClose: () => onToggle(_Panel.order)),
              null => const SizedBox(width: double.infinity),
            },
          ),
        ],
      ),
    );
  }
}

/// Réponse publique de la boutique sous un avis (P2-A, C11 ; maquette P2A-M-Avis) : une réponse par avis,
/// 500 caractères, modifiable ou supprimable ; le client est prévenu à la première réponse.
class ReviewReplyArea extends ConsumerStatefulWidget {
  const ReviewReplyArea({super.key, required this.review});

  final AdminReview review;

  @override
  ConsumerState<ReviewReplyArea> createState() => _ReviewReplyAreaState();
}

class _ReviewReplyAreaState extends ConsumerState<ReviewReplyArea> {
  TextEditingController? _ctrl;
  bool _busy = false;

  @override
  void dispose() {
    _ctrl?.dispose();
    super.dispose();
  }

  Future<void> _save(String text) async {
    setState(() => _busy = true);
    try {
      await ref.read(reviewsRepositoryProvider).reply(widget.review.id, text);
      if (!mounted) return;
      MmToast.show(
        context,
        text.trim().isEmpty ? 'Réponse supprimée.' : 'Réponse publiée sous l’avis.',
        kind: MmBannerKind.success,
      );
      setState(() {
        _ctrl?.dispose();
        _ctrl = null;
      });
      ref.invalidate(adminReviewsProvider);
    } on CatalogFailure catch (e) {
      if (mounted) MmToast.show(context, e.message, kind: MmBannerKind.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Supprimer la réponse ?'),
        content: const Text('La réponse de la boutique disparaîtra sous l’avis.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Supprimer')),
        ],
      ),
    );
    if (ok ?? false) await _save('');
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.review;
    const link = TextStyle(fontSize: 13, fontWeight: FontWeight.w700);
    final ctrl = _ctrl;
    if (ctrl != null) {
      final first = r.reply == null;
      final name = r.author.split(' ').first;
      return Container(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          border: Border.all(color: MmColors.primary, width: 2),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Répondre publiquement', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            TextField(
              key: ValueKey('reply-field-${r.id}'),
              controller: ctrl,
              autofocus: true,
              minLines: 2,
              maxLines: 6,
              maxLength: 500,
              buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
              decoration: const InputDecoration(border: InputBorder.none, isDense: true, hintText: 'Votre réponse…'),
              onChanged: (_) => setState(() {}),
            ),
            Text(
              '${ctrl.text.length} / 500${first ? ' · $name est prévenu' : ''}',
              style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: MmButton(
                    label: 'Annuler',
                    variant: MmButtonVariant.secondary,
                    onPressed: _busy
                        ? null
                        : () => setState(() {
                            _ctrl?.dispose();
                            _ctrl = null;
                          }),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: MmButton(
                    key: ValueKey('reply-publish-${r.id}'),
                    label: 'Publier',
                    loading: _busy,
                    onPressed: ctrl.text.trim().isEmpty || _busy ? null : () => _save(ctrl.text),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }
    if (r.reply == null) {
      return Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: ValueKey('reply-open-${r.id}'),
          onPressed: () => setState(() => _ctrl = TextEditingController()),
          icon: const Icon(Icons.reply_rounded, size: 16, color: MmColors.discount),
          label: const Text(
            'Répondre',
            style: TextStyle(color: MmColors.discount, fontWeight: FontWeight.w700),
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
          decoration: const BoxDecoration(
            color: Color(0xFFFFF7ED),
            border: Border(left: BorderSide(color: MmColors.primary, width: 3)),
            borderRadius: BorderRadius.horizontal(right: Radius.circular(10)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text.rich(
                TextSpan(
                  children: [
                    const TextSpan(
                      text: 'Réponse de MON MOOD.',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    if (r.repliedAt != null)
                      TextSpan(
                        text: ' · le ${shortDate(r.repliedAt!.toLocal())}',
                        style: const TextStyle(color: MmColors.inkMuted),
                      ),
                  ],
                ),
                style: const TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 2),
              Text(r.reply!, style: const TextStyle(fontSize: 13.5)),
            ],
          ),
        ),
        Row(
          children: [
            TextButton(
              key: ValueKey('reply-edit-${r.id}'),
              onPressed: _busy ? null : () => setState(() => _ctrl = TextEditingController(text: r.reply)),
              child: const Text('Modifier la réponse', style: link),
            ),
            TextButton(
              key: ValueKey('reply-delete-${r.id}'),
              onPressed: _busy ? null : _delete,
              child: const Text('Supprimer', style: TextStyle(fontSize: 13, color: MmColors.inkMuted)),
            ),
          ],
        ),
      ],
    );
  }
}

Widget _mini(String label, String value) => Expanded(
  child: Container(
    padding: const EdgeInsets.all(8),
    decoration: BoxDecoration(color: MmColors.tile, borderRadius: BorderRadius.circular(10)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 11, color: MmColors.inkMuted)),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: const TextStyle(fontFamily: MmFonts.heading, fontWeight: FontWeight.w700, fontSize: 15),
          ),
        ),
      ],
    ),
  ),
);

Widget _panelButton(
  String label,
  IconData icon,
  VoidCallback onTap, {
  Color bg = MmColors.tile,
  Color fg = MmColors.ink,
}) => Expanded(
  child: Material(
    color: bg,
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
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: fg),
            ),
          ],
        ),
      ),
    ),
  ),
);

class _CustomerPanel extends ConsumerWidget {
  const _CustomerPanel({required this.r, required this.canOpen, required this.onClose});

  final AdminReview r;
  final bool canOpen;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = r.customer;
    final stats = (c['stats'] as Map?) ?? const {};
    final name = c['name'] as String? ?? r.author;
    final since = DateTime.tryParse(c['since'] as String? ?? '');
    final wa = c['whatsapp'] as String?;
    return Container(
      key: const ValueKey('panel-customer'),
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: const Color(0xFFE8F0FE), borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              InitialsAvatar(name: name),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text(
                      [
                        ?c['city'] as String?,
                        if (since != null) 'client depuis ${shortDate(since.toLocal())}',
                      ].join(' · '),
                      style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
                    ),
                  ],
                ),
              ),
              IconButton(tooltip: 'Fermer', onPressed: onClose, icon: const Icon(Icons.close, size: 20)),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _mini('Commandes', '${stats['orders_count'] ?? 0}'),
              const SizedBox(width: 6),
              _mini('Commandé', fcfa((stats['ordered_fcfa'] as num? ?? 0).toInt())),
              const SizedBox(width: 6),
              _mini('Avis', '${c['reviews_count'] ?? 1}'),
            ],
          ),
          if (wa != null || canOpen) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                if (wa != null)
                  _panelButton(
                    'WhatsApp',
                    Icons.chat,
                    () => ref.read(externalLinkLauncherProvider)(Uri.https('wa.me', '/${wa.replaceAll('+', '')}')),
                    bg: const Color(0xFF25D366),
                    fg: Colors.white,
                  ),
                if (wa != null && canOpen) const SizedBox(width: 8),
                if (canOpen && c['id'] != null)
                  _panelButton(
                    'Fiche client',
                    Icons.person_outline,
                    () => context.push(AdminCustomerPage.routeFor(c['id'] as String)),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _OrderPanel extends StatelessWidget {
  const _OrderPanel({required this.r, required this.canOpen, required this.onClose});

  final AdminReview r;
  final bool canOpen;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final o = r.order;
    final created = DateTime.tryParse(o['created_at'] as String? ?? '');
    final total = (o['total_fcfa'] as num? ?? 0).toInt();
    final paid = (o['paid_fcfa'] as num? ?? 0).toInt();
    final method = PaymentMethod.values.where((m) => m.code == o['pay_method']).firstOrNull;
    final thumbs = [for (final t in (o['thumbs'] as List? ?? const [])) t as String];
    final articles = (o['articles'] as num? ?? 0).toInt();
    return Container(
      key: const ValueKey('panel-order'),
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: const Color(0xFFFFF7ED), borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('Commande ${r.orderNumber}', style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
              if (o['status'] != null) StaffStatusBadge(status: o['status'] as String),
              IconButton(tooltip: 'Fermer', onPressed: onClose, icon: const Icon(Icons.close, size: 20)),
            ],
          ),
          Text(
            [
              if (created != null) 'Passée le ${shortDate(created.toLocal())}',
              o['fulfillment'] == 'pickup'
                  ? 'retrait boutique'
                  : 'livraison${o['city'] == null ? '' : ' · ${o['city']}'}',
              if (paid >= total && total > 0)
                'payée${method == null ? '' : ' ${method.label}'}'
              else
                'reste ${fcfa(total - paid)}',
            ].join(' · '),
            style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              for (final t in thumbs)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox.square(
                      dimension: 40,
                      child: ColoredBox(
                        color: MmColors.tile,
                        child: CatalogImage(path: t, decodeWidth: 120),
                      ),
                    ),
                  ),
                ),
              Expanded(
                child: Text(
                  '$articles article${articles > 1 ? 's' : ''}',
                  style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
                ),
              ),
              Text(fcfa(total), style: const TextStyle(fontWeight: FontWeight.w700)),
            ],
          ),
          if (canOpen && o['id'] != null) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                _panelButton(
                  'Ouvrir la commande',
                  Icons.inventory_2_outlined,
                  () => context.push(AdminOrderPage.routeFor(o['id'] as String)),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _HideDialog extends StatefulWidget {
  const _HideDialog();

  @override
  State<_HideDialog> createState() => _HideDialogState();
}

class _HideDialogState extends State<_HideDialog> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Masquer l’avis'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Le motif est communiqué au client.'),
        const SizedBox(height: MmSpace.s3),
        MmTextField(label: 'Motif', controller: _reason, onChanged: (_) => setState(() {})),
      ],
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Retour')),
      TextButton(
        onPressed: _reason.text.trim().isEmpty ? null : () => Navigator.pop(context, _reason.text.trim()),
        child: const Text('Masquer'),
      ),
    ],
  );
}

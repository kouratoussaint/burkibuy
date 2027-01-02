import '../../admin/presentation/peek.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format/date_time.dart';

import 'package:material_ui/material_ui.dart';

import '../../../design_system/components/mm_v2.dart';
import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_lists.dart';
import '../../../design_system/components/mm_text_field.dart';
import '../../exports/export_document.dart';
import '../../exports/export_widgets.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/tokens.g.dart';
import '../../catalog/data/catalog_repository.dart';
import '../data/reviews_repository.dart';
import 'review_photos_widgets.dart';
import 'review_widgets.dart';
import '../../admin/presentation/peek_panels.dart';

import '../../catalog/presentation/shop/shop_widgets.dart' show CatalogImage;
import '../../questions/questions_page.dart' show QuestionsInbox;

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
  const AdminReviewsPage({super.key, this.questions = false});

  /// Ouvre la liste des questions (lien d'une notification).
  final bool questions;

  static const route = '/admin/avis';

  @override
  ConsumerState<AdminReviewsPage> createState() => _AdminReviewsPageState();
}

class _AdminReviewsPageState extends ConsumerState<AdminReviewsPage> {
  late bool _questions = widget.questions;
  String? _status;
  bool _lowOnly = false;
  bool _busy = false;
  (String, _Panel)? _open;

  void _toggle(String id, _Panel p) => setState(() => _open = _open == (id, p) ? null : (id, p));

  /// Lot 2 : regroupés par boutique ; tri au choix.
  MmOrganized _organized = const {};
  String get _group => _organized.one('group', 'shop');

  List<AdminReview> _rows(List<AdminReview> all) {
    final rows = [
      for (final r in all)
        if (!_lowOnly || r.rating <= 2) r,
    ];
    return switch (_organized.one('sort', 'recent')) {
      'worst' => rows..sort((a, b) => a.rating.compareTo(b.rating)),
      'best' => rows..sort((a, b) => b.rating.compareTo(a.rating)),
      _ => rows,
    };
  }

  Widget _card(AdminReview r, Set<String> perms) => _ReviewCard(
    key: ValueKey('review-${r.id}'),
    review: r,
    busy: _busy,
    open: _open?.$1 == r.id ? _open!.$2 : null,
    canCustomer: perms.contains('customers.read'),
    canOrder: perms.contains('orders.read'),
    onToggle: (p) => _toggle(r.id, p),
    onVisibility: () => _set(r, visible: r.hidden),
    onPhoto: (ph, i) => _setPhoto(r, ph, i),
  );

  Future<void> _organize() async {
    final v = await showMmOrganize(
      context,
      sections: const [
        MmOrganizeSection('group', 'Regrouper par', [
          ('shop', 'Boutique'),
          ('product', 'Article'),
          ('rating', 'Note'),
          ('none', 'Aucun'),
        ]),
        MmOrganizeSection('sort', 'Trier', [
          ('recent', 'Plus récents'),
          ('worst', 'Notes les plus basses'),
          ('best', 'Notes les plus hautes'),
        ]),
      ],
      value: {
        'group': {'shop'},
        'sort': {'recent'},
        ..._organized,
      },
      result: (_) => 'Voir la liste',
    );
    if (v != null && mounted) setState(() => _organized = v);
  }

  static ExportSpec<AdminReview> _spec(List<AdminReview> rows) => ExportSpec(
    title: 'Avis clients',
    filename: exportName('avis'),
    rows: rows,
    columns: [
      ExportColumn('Date', (r) => mmDateTime(r.createdAt), width: 17),
      ExportColumn('Boutique', (r) => r.shopName, width: 18),
      ExportColumn('Article', (r) => r.productName, width: 26),
      ExportColumn('Note sur 5', (r) => r.rating, width: 10),
      ExportColumn('Client', (r) => r.author, width: 20),
      ExportColumn('Avis', (r) => r.comment ?? '', width: 40),
      ExportColumn('Réponse', (r) => r.reply ?? '', width: 30),
      ExportColumn('État', (r) => r.hidden ? 'Masqué' : 'En ligne', width: 11),
    ],
  );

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

  /// Masque (motif communiqué au client) ou remet une seule photo (R2, Q3).
  Future<void> _setPhoto(AdminReview r, ReviewPhoto ph, int index) async {
    String? reason;
    if (!ph.hidden) {
      reason = await showDialog<String>(
        context: context,
        builder: (_) => _HideDialog(title: 'Masquer la photo ${index + 1}'),
      );
      if (reason == null) return;
    }
    setState(() => _busy = true);
    try {
      await ref.read(reviewsRepositoryProvider).setPhotoVisibility(ph.id, visible: ph.hidden, reason: reason);
      ref
        ..invalidate(adminReviewsProvider)
        ..invalidate(adminReviewStatsProvider);
      if (mounted) {
        MmToast.show(
          context,
          ph.hidden ? 'Photo remise en ligne.' : 'Photo masquée ; le client est prévenu.',
          kind: MmBannerKind.success,
        );
      }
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
    final tabs = Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: SegmentedButton<bool>(
        segments: const [
          ButtonSegment(value: false, label: Text('Avis')),
          ButtonSegment(value: true, label: Text('Questions')),
        ],
        selected: {_questions},
        onSelectionChanged: (s) => setState(() => _questions = s.first),
      ),
    );
    if (_questions) {
      return Scaffold(
        appBar: AppBar(title: const Text('Avis et questions')),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            tabs,
            const Expanded(child: QuestionsInbox(team: true)),
          ],
        ),
      );
    }
    final reviews = ref.watch(adminReviewsProvider(_status));
    final stats = ref.watch(adminReviewStatsProvider).value;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Avis et questions'),
        actions: [
          IconButton(
            key: const ValueKey('organize'),
            tooltip: 'Regrouper, trier',
            icon: const Icon(Icons.filter_list),
            onPressed: _organize,
          ),
          if (reviews.value case final v?) ExportAction<AdminReview>(load: () async => _spec(_rows(v))),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
        children: [
          tabs,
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
                  ('photos', 'Avec photos', stats?.withPhotos),
                  ('visible', 'En ligne', stats?.visible),
                  ('hidden', 'Masqués', stats?.hidden),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(n == null ? label : '$label $n'),
                      selected: _status == code && !_lowOnly,
                      onSelected: (_) => setState(() {
                        _status = code;
                        _lowOnly = false;
                      }),
                    ),
                  ),
                ChoiceChip(
                  label: Text('1-2 ★${stats == null ? '' : ' ${stats.low}'}'),
                  selected: _lowOnly,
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
                if (_group == 'none')
                  for (final r in _rows(value)) _card(r, perms)
                else
                  MmGroupedList<AdminReview>(
                    groups: mmGroupRows(_rows(value), switch (_group) {
                      'product' => (r) => (id: r.productId ?? r.productName, label: r.productName),
                      'rating' => (r) => (id: '${r.rating}', label: '${r.rating} sur 5'),
                      _ => (r) => (id: r.shopName, label: r.shopName),
                    }),
                    detail: (g) =>
                        '${g.rows.length} avis, '
                        '${(g.rows.fold(0, (a, r) => a + r.rating) / g.rows.length).toStringAsFixed(1).replaceAll('.', ',')} sur 5',
                    row: (r) => _card(r, perms),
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
    required this.onPhoto,
  });

  final AdminReview review;
  final bool busy;
  final _Panel? open;
  final bool canCustomer;
  final bool canOrder;
  final ValueChanged<_Panel> onToggle;
  final VoidCallback onVisibility;
  final void Function(ReviewPhoto photo, int index) onPhoto;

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
                    PeekName(
                      r.productName,
                      type: PeekType.product,
                      id: r.productId,
                      maxLines: 2,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                    ),
                    if (r.anonymous)
                      const Text(
                        'Avis anonyme pour les clients',
                        style: TextStyle(fontSize: 12, color: MmColors.inkMuted),
                      ),
                    Row(
                      children: [
                        RatingStars(rating: r.rating.toDouble(), size: 14),
                        const SizedBox(width: 6),
                        Text(mmDateTime(r.createdAt), style: muted),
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
          if (r.photos.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              key: ValueKey('review-photos-${r.id}'),
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final (i, ph) in r.photos.indexed)
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 4,
                    children: [
                      ReviewPhotoThumb(
                        path: ph.path,
                        size: 92,
                        hidden: ph.hidden,
                        label: 'Photo ${i + 1}',
                        onTap: () => showReviewPhotosViewer(context, [
                          for (final x in r.photos)
                            (
                              photo: x,
                              review: ReviewItem(
                                id: r.id,
                                rating: r.rating,
                                author: r.author,
                                createdAt: r.createdAt,
                                comment: r.comment,
                              ),
                            ),
                        ], initial: i),
                      ),
                      SizedBox(
                        height: 32,
                        child: OutlinedButton(
                          key: ValueKey('review-photo-toggle-${ph.id}'),
                          onPressed: busy ? null : () => onPhoto(ph, i),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            side: const BorderSide(color: MmColors.border),
                            foregroundColor: MmColors.ink,
                          ),
                          child: Text(
                            ph.hidden ? 'Remettre' : 'Masquer',
                            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
            for (final (i, ph) in r.photos.indexed)
              if (ph.hidden) Text('Photo ${i + 1} masquée : ${ph.hiddenReason ?? ''}', style: muted),
          ],
          ReviewReplyArea(key: ValueKey('reply-${r.id}-${r.reply}'), review: r),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 10,
                  children: [
                    link(r.author, Icons.person_outline, _Panel.customer, ValueKey('review-author-${r.id}')),
                    link(r.orderNumber, Icons.inventory_2_outlined, _Panel.order, ValueKey('review-order-${r.id}')),
                  ],
                ),
              ),
              IconButton(
                tooltip: r.hidden ? 'Remettre en ligne' : 'Masquer',
                color: r.hidden ? MmColors.primary : mmAmber,
                onPressed: busy ? null : onVisibility,
                icon: Icon(r.hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined),
              ),
            ],
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            alignment: Alignment.topCenter,
            child: switch (open) {
              _Panel.customer => CustomerPeekPanel(
                c: r.customer,
                fallbackName: r.author,
                canOpen: canCustomer,
                onClose: () => onToggle(_Panel.customer),
              ),
              _Panel.order => OrderPeekPanel(
                o: r.order,
                number: r.orderNumber,
                canOpen: canOrder,
                onClose: () => onToggle(_Panel.order),
              ),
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
              minLines: 5,
              maxLines: 8,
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
          icon: const Icon(Icons.reply_rounded, size: 16, color: MmColors.primary),
          label: const Text(
            'Répondre',
            style: TextStyle(color: MmColors.primary, fontWeight: FontWeight.w700),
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
            color: MmColors.iconTint,
            border: Border(left: BorderSide(color: MmColors.primary, width: 3)),
            borderRadius: BorderRadius.horizontal(right: Radius.circular(10)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: replyTitle(r.replyBy),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    if (r.repliedAt != null)
                      TextSpan(
                        text: ' · le ${mmDateTime(r.repliedAt!)}',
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

class _HideDialog extends StatefulWidget {
  const _HideDialog({this.title = 'Masquer l’avis'});

  final String title;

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
    title: Text(widget.title),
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

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format/date_time.dart';

import 'package:material_ui/material_ui.dart';

import '../../../design_system/components/mm_logo.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/tokens.g.dart';
import '../data/reviews_repository.dart';
import 'review_photos_widgets.dart';
import 'review_widgets.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_banner.dart';

/// Avis clients sur la fiche article (lot 7.3) : moyenne, répartition des notes, derniers avis.
class ProductReviewsSection extends ConsumerStatefulWidget {
  const ProductReviewsSection({super.key, required this.productId, this.canReply = false});

  final String productId;

  /// Le vendeur de l'article répond aux avis (réglage « Les vendeurs répondent aux avis »).
  final bool canReply;

  @override
  ConsumerState<ProductReviewsSection> createState() => _ProductReviewsSectionState();
}

class _ProductReviewsSectionState extends ConsumerState<ProductReviewsSection> {
  /// Filtre par note (lot 10.4) : null = tous les avis.
  int? _star;

  /// Filtre « Avec photos » (R2).
  bool _withPhotos = false;

  bool _keep(ReviewItem r) => (_star == null || r.rating == _star) && (!_withPhotos || r.photos.isNotEmpty);

  Future<void> _reply(ReviewItem r) async {
    final sent = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: MmColors.tile,
      builder: (_) => _SellerReplySheet(review: r),
    );
    if (sent == null || !mounted) return;
    ref.invalidate(productReviewsProvider(widget.productId));
    MmToast.show(context, sent ? 'Réponse envoyée.' : 'Réponse supprimée.', kind: MmBannerKind.success);
  }

  @override
  Widget build(BuildContext context) {
    final productId = widget.productId;
    final text = Theme.of(context).textTheme;
    final muted = text.bodySmall?.copyWith(color: MmColors.inkMuted);
    final async = ref.watch(productReviewsProvider(productId));
    final reviews = async.value;
    return MmTile(
      key: const ValueKey('product-reviews'),
      title: 'Avis clients',
      icon: Icons.reviews_outlined,
      children: [
        if (reviews == null)
          Text(async.hasError ? 'Avis indisponibles pour le moment.' : 'Chargement des avis…', style: muted)
        else if (reviews.count == 0)
          Text('Aucun avis pour le moment. Les clients notent l’article après l’avoir reçu.', style: muted)
        else ...[
          Row(
            key: const ValueKey('reviews-summary'),
            spacing: MmSpace.s4,
            children: [
              Column(
                children: [
                  Text(formatAverage(reviews.average ?? 0), style: text.headlineMedium?.copyWith(height: 1.1)),
                  RatingStars(rating: reviews.average ?? 0, size: 14),
                  Text('${reviews.count} avis', style: muted),
                ],
              ),
              Expanded(
                child: Column(
                  children: [for (var star = 5; star >= 1; star--) _DistributionRow(star: star, reviews: reviews)],
                ),
              ),
            ],
          ),
          if (reviews.strip.isNotEmpty) ...[const SizedBox(height: MmSpace.s3), _PhotoStrip(reviews: reviews)],
          if (reviews.withPhotos > 0 || reviews.distribution.values.where((n) => n > 0).length > 1)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                spacing: MmSpace.s2,
                children: [
                  ChoiceChip(
                    visualDensity: VisualDensity.compact,

                    label: const Text('Tous'),
                    selected: _star == null && !_withPhotos,
                    onSelected: (_) => setState(() {
                      _star = null;
                      _withPhotos = false;
                    }),
                  ),
                  if (reviews.withPhotos > 0)
                    ChoiceChip(
                      visualDensity: VisualDensity.compact,

                      key: const ValueKey('review-filter-photos'),
                      avatar: const Icon(Icons.photo_outlined, size: 16),
                      label: Text('Avec photos (${reviews.withPhotos})'),
                      selected: _withPhotos,
                      onSelected: (on) => setState(() => _withPhotos = on),
                    ),
                  for (var star = 5; star >= 1; star--)
                    if ((reviews.distribution[star] ?? 0) > 0)
                      ChoiceChip(
                        visualDensity: VisualDensity.compact,

                        key: ValueKey('review-filter-$star'),
                        avatar: const Icon(Icons.star, size: 14, color: reviewStarColor),
                        label: Text('$star (${reviews.distribution[star]})'),
                        selected: _star == star,
                        onSelected: (on) => setState(() => _star = on ? star : null),
                      ),
                ],
              ),
            ),
          const Divider(height: MmSpace.s3),
          if ((_star != null || _withPhotos) && !reviews.items.any(_keep))
            Text(
              _star == null
                  ? 'Aucun avis avec photos parmi les derniers avis.'
                  : 'Aucun avis à $_star étoile${_star! > 1 ? 's' : ''}${_withPhotos ? ' avec photos' : ''} parmi les '
                        'derniers avis.',
              style: muted,
            ),
          for (final r in reviews.items.where(_keep)) ...[
            Row(
              spacing: 10,
              children: [
                ReviewAvatar(review: r),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(r.author, style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                      Wrap(
                        spacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          RatingStars(rating: r.rating.toDouble(), size: 14),
                          Text(_date(r.createdAt), style: muted),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (r.variant != null && r.variant!.isNotEmpty) Text('Article acheté : ${r.variant}', style: muted),
            if (r.comment != null) Padding(padding: const EdgeInsets.only(top: 2), child: Text(r.comment!)),
            if (r.photos.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: MmSpace.s2),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final (i, ph) in r.photos.indexed)
                      ReviewPhotoThumb(
                        key: ValueKey('review-${r.id}-photo-$i'),
                        path: ph.path,
                        label: 'Photo ${i + 1} de l’avis de ${r.author}',
                        onTap: () => showReviewPhotosViewer(context, [
                          for (final x in r.photos) (photo: x, review: r),
                        ], initial: i),
                      ),
                  ],
                ),
              ),
            if (r.reply != null)
              Container(
                key: ValueKey('review-reply-${r.id}'),
                margin: const EdgeInsets.only(top: MmSpace.s2),
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                decoration: BoxDecoration(color: MmColors.background, borderRadius: BorderRadius.circular(12)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (replyFromBurkiBuy(r.replyBy)) ...[const MmLogo(height: 18), const SizedBox(width: 6)],
                        Flexible(
                          child: Text(
                            replyTitle(r.replyBy),
                            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                          ),
                        ),
                        if (r.repliedAt != null) Text(' · ${_date(r.repliedAt!)}', style: muted),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(r.reply!, style: const TextStyle(fontSize: 13.5)),
                  ],
                ),
              ),
            if (widget.canReply && (r.reply == null || !replyFromBurkiBuy(r.replyBy)))
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: ValueKey('seller-reply-${r.id}'),
                  onPressed: () => _reply(r),
                  icon: const Icon(Icons.reply_rounded, size: 18),
                  label: Text(r.reply == null ? 'Répondre' : 'Modifier ma réponse'),
                ),
              ),
            const SizedBox(height: MmSpace.s3),
          ],
        ],
      ],
    );
  }

  static String _date(DateTime d) => mmDateTime(d);
}

/// Bande « Photos des clients » (R2, maquette R2-M-Fiche article) : quelques vignettes, puis « +N » ; « Tout voir »
/// ouvre la visionneuse sur toutes les photos récentes.
class _PhotoStrip extends StatelessWidget {
  const _PhotoStrip({required this.reviews});

  final ProductReviews reviews;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final entries = [for (final s in reviews.strip) (photo: s.photo, review: s.review)];
    return Column(
      key: const ValueKey('review-photo-strip'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: MmSpace.s2,
      children: [
        Row(
          children: [
            Expanded(child: Text('Photos des clients', style: text.labelLarge)),
            TextButton(
              key: const ValueKey('review-photos-all'),
              onPressed: () => showReviewPhotosViewer(context, entries),
              child: const Text('Tout voir'),
            ),
          ],
        ),
        LayoutBuilder(
          builder: (context, c) {
            const gap = 8.0;
            final size = ((c.maxWidth - 3 * gap) / 4).clamp(48.0, 80.0);
            final more = reviews.photosCount - 3;
            final shown = reviews.photosCount > 4 ? 3 : entries.length.clamp(0, 4);
            return Row(
              spacing: gap,
              children: [
                for (var i = 0; i < shown; i++)
                  ReviewPhotoThumb(
                    key: ValueKey('review-strip-$i'),
                    path: entries[i].photo.path,
                    size: size,
                    label: 'Photo ${i + 1} des clients',
                    onTap: () => showReviewPhotosViewer(context, entries, initial: i),
                  ),
                if (reviews.photosCount > 4)
                  Semantics(
                    button: true,
                    label: 'Voir les $more autres photos',
                    child: InkWell(
                      key: const ValueKey('review-strip-more'),
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => showReviewPhotosViewer(context, entries, initial: 3),
                      child: Container(
                        width: size,
                        height: size,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: MmColors.ink, borderRadius: BorderRadius.circular(10)),
                        child: Text(
                          '+$more',
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 15),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _DistributionRow extends StatelessWidget {
  const _DistributionRow({required this.star, required this.reviews});

  final int star;
  final ProductReviews reviews;

  @override
  Widget build(BuildContext context) {
    final n = reviews.distribution[star] ?? 0;
    const small = TextStyle(fontSize: 12, height: 1.3, color: MmColors.inkMuted);
    return Semantics(
      label: '$star étoile${star > 1 ? 's' : ''} : $n avis',
      excludeSemantics: true,
      child: Row(
        spacing: 6,
        children: [
          SizedBox(width: 8, child: Text('$star', style: small)),
          const Icon(Icons.star, size: 11, color: reviewStarColor),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: reviews.count == 0 ? 0 : n / reviews.count,
                minHeight: 6,
                color: reviewStarColor,
                backgroundColor: MmColors.border,
              ),
            ),
          ),
          SizedBox(
            width: 24,
            child: Text('$n', textAlign: TextAlign.end, style: small),
          ),
        ],
      ),
    );
  }
}

/// Réponse du vendeur : true = envoyée, false = supprimée.
class _SellerReplySheet extends ConsumerStatefulWidget {
  const _SellerReplySheet({required this.review});

  final ReviewItem review;

  @override
  ConsumerState<_SellerReplySheet> createState() => _SellerReplySheetState();
}

class _SellerReplySheetState extends ConsumerState<_SellerReplySheet> {
  late final _text = TextEditingController(text: widget.review.reply);
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send(String value) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(reviewsRepositoryProvider).sellerReply(widget.review.id, value);
      if (mounted) Navigator.pop(context, value.trim().isNotEmpty);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = mmErrorMessage(e, 'Envoi impossible.');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Text('Répondre à ${widget.review.author}', style: Theme.of(context).textTheme.titleMedium),
          if (widget.review.comment case final c?) Text(c, style: const TextStyle(color: MmColors.inkMuted)),
          if (_error case final e?) MmBanner(kind: MmBannerKind.error, message: e),
          TextField(
            key: const ValueKey('seller-reply-text'),
            controller: _text,
            autofocus: true,
            minLines: 3,
            maxLines: 6,
            maxLength: 500,
            decoration: const InputDecoration(hintText: 'Votre réponse, visible par tous'),
            onChanged: (_) => setState(() {}),
          ),
          MmButton(
            key: const ValueKey('seller-reply-send'),
            label: 'Envoyer la réponse',
            loading: _busy,
            onPressed: _busy || _text.text.trim().isEmpty ? null : () => _send(_text.text),
          ),
          if (widget.review.reply != null)
            MmButton(
              label: 'Supprimer ma réponse',
              variant: MmButtonVariant.text,
              onPressed: _busy ? null : () => _send(''),
            ),
        ],
      ),
    ),
  );
}

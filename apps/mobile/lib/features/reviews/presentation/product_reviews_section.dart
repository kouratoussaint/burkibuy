import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/components/mm_logo.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/tokens.g.dart';
import '../data/reviews_repository.dart';
import 'review_widgets.dart';

/// Avis clients sur la fiche article (lot 7.3) : moyenne, répartition des notes, derniers avis.
class ProductReviewsSection extends ConsumerStatefulWidget {
  const ProductReviewsSection({super.key, required this.productId});

  final String productId;

  @override
  ConsumerState<ProductReviewsSection> createState() => _ProductReviewsSectionState();
}

class _ProductReviewsSectionState extends ConsumerState<ProductReviewsSection> {
  /// Filtre par note (lot 10.4) : null = tous les avis.
  int? _star;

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
            children: [
              Text(formatAverage(reviews.average ?? 0), style: text.headlineMedium),
              const SizedBox(width: MmSpace.s3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    RatingStars(rating: reviews.average ?? 0, size: 20),
                    Text('${reviews.count} avis', style: muted),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: MmSpace.s2),
          for (var star = 5; star >= 1; star--) _DistributionRow(star: star, reviews: reviews),
          const SizedBox(height: MmSpace.s2),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              spacing: MmSpace.s2,
              children: [
                ChoiceChip(
                  label: const Text('Tous'),
                  selected: _star == null,
                  showCheckmark: false,
                  onSelected: (_) => setState(() => _star = null),
                ),
                for (var star = 5; star >= 1; star--)
                  if ((reviews.distribution[star] ?? 0) > 0)
                    ChoiceChip(
                      key: ValueKey('review-filter-$star'),
                      avatar: const Icon(Icons.star, size: 14, color: reviewStarColor),
                      label: Text('$star (${reviews.distribution[star]})'),
                      selected: _star == star,
                      showCheckmark: false,
                      onSelected: (on) => setState(() => _star = on ? star : null),
                    ),
              ],
            ),
          ),
          const Divider(height: MmSpace.s5),
          if (_star != null && !reviews.items.any((r) => r.rating == _star))
            Text('Aucun avis à $_star étoile${_star! > 1 ? 's' : ''} parmi les derniers avis.', style: muted),
          for (final r in reviews.items.where((r) => _star == null || r.rating == _star)) ...[
            Row(
              children: [
                RatingStars(rating: r.rating.toDouble(), size: 14),
                const SizedBox(width: MmSpace.s2),
                Expanded(
                  child: Text(r.author, style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                ),
                Text(_date(r.createdAt), style: muted),
              ],
            ),
            if (r.variant != null && r.variant!.isNotEmpty) Text('Article acheté : ${r.variant}', style: muted),
            if (r.comment != null) Padding(padding: const EdgeInsets.only(top: 2), child: Text(r.comment!)),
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
                        const MmLogo(height: 18),
                        const SizedBox(width: 6),
                        const Text(
                          'Réponse de MON MOOD.',
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                        ),
                        if (r.repliedAt != null) Text(' · ${_date(r.repliedAt!)}', style: muted),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(r.reply!, style: const TextStyle(fontSize: 13.5)),
                  ],
                ),
              ),
            const SizedBox(height: MmSpace.s3),
          ],
        ],
      ],
    );
  }

  static String _date(DateTime d) {
    final l = d.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(l.day)}/${two(l.month)}/${l.year}';
  }
}

class _DistributionRow extends StatelessWidget {
  const _DistributionRow({required this.star, required this.reviews});

  final int star;
  final ProductReviews reviews;

  @override
  Widget build(BuildContext context) {
    final n = reviews.distribution[star] ?? 0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          SizedBox(width: 22, child: Text('$star', textAlign: TextAlign.end)),
          const Icon(Icons.star, size: 14, color: reviewStarColor),
          const SizedBox(width: MmSpace.s2),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: reviews.count == 0 ? 0 : n / reviews.count,
                minHeight: 8,
                color: reviewStarColor,
                backgroundColor: MmColors.border,
              ),
            ),
          ),
          SizedBox(width: 32, child: Text('$n', textAlign: TextAlign.end)),
        ],
      ),
    );
  }
}

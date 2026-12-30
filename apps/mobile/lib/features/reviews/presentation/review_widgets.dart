import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/supabase/providers.dart';
import '../../../design_system/tokens.g.dart';
import '../../orders/presentation/admin/console_v3_widgets.dart' show InitialsAvatar;
import '../data/reviews_repository.dart';

final reviewsRepositoryProvider = Provider<ReviewsRepository>(
  (ref) => ReviewsRepository(ref.watch(supabaseClientProvider)),
);

/// Moyennes de tous les articles (cartes) ; vide hors connexion ou en cas d'erreur.
final ratingSummariesProvider = FutureProvider<Map<String, RatingSummary>?>((ref) async {
  try {
    return await ref.watch(reviewsRepositoryProvider).summaries();
  } catch (_) {
    return null;
  }
});

final productReviewsProvider = FutureProvider.autoDispose.family<ProductReviews, String>(
  (ref, productId) => ref.watch(reviewsRepositoryProvider).forProduct(productId),
);

final reviewAvatarUrlProvider = FutureProvider.autoDispose.family<String, String>(
  (ref, path) => ref.watch(reviewsRepositoryProvider).avatarUrl(path),
  retry: (_, _) => null,
);

/// Photo du client à côté de son avis ; ses initiales s'il n'en a pas ou si l'avis est anonyme (B88).
class ReviewAvatar extends ConsumerWidget {
  const ReviewAvatar({super.key, required this.review, this.size = 36});

  final ReviewItem review;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final initials = ExcludeSemantics(
      child: InitialsAvatar(name: review.author, size: size),
    );
    final path = review.avatar;
    final url = path == null ? null : ref.watch(reviewAvatarUrlProvider(path)).value;
    if (url == null) return initials;
    return ClipOval(
      child: Image.network(
        url,
        width: size,
        height: size,
        fit: BoxFit.cover,
        cacheWidth: (size * 3).round(),
        semanticLabel: 'Photo de ${review.author}',
        errorBuilder: (_, _, _) => initials,
      ),
    );
  }
}

const reviewStarColor = Color(0xFFF59E0B);

/// Article sans avis : cinq étoiles vides.
const RatingSummary noRating = (average: 0, count: 0);

String formatAverage(double v) => v.toStringAsFixed(1).replaceAll('.', ',');

/// Étoiles (pleines, demi, vides) d'une note sur 5.
class RatingStars extends StatelessWidget {
  const RatingStars({super.key, required this.rating, this.size = 16});

  final double rating;
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    label: rating == 0 ? 'Pas encore noté' : 'Note ${formatAverage(rating)} sur 5',
    excludeSemantics: true,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 1; i <= 5; i++)
          Icon(
            rating >= i ? Icons.star : (rating >= i - 0.5 ? Icons.star_half : Icons.star_border),
            size: size,
            color: reviewStarColor,
          ),
      ],
    ),
  );
}

/// « ★ 4,3 (12) » pour les cartes et la fiche.
class RatingBadge extends StatelessWidget {
  const RatingBadge({super.key, required this.summary, this.large = false});

  final RatingSummary summary;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (large)
          RatingStars(rating: summary.average, size: 18)
        else
          const Icon(Icons.star, size: 14, color: reviewStarColor),
        const SizedBox(width: 4),
        Text(
          large
              ? summary.count == 0
                    ? 'Aucun avis'
                    : '${formatAverage(summary.average)} · ${summary.count} avis'
              : '${formatAverage(summary.average)} (${summary.count})',
          style: (large ? text.bodyMedium : text.bodySmall)?.copyWith(color: MmColors.ink),
        ),
      ],
    );
  }
}

/// Choix d'une note par étoiles (avis du client).
class StarPicker extends StatelessWidget {
  const StarPicker({super.key, required this.value, required this.onChanged});

  final int value;
  final ValueChanged<int> onChanged;

  static const _labels = ['Très décevant', 'Décevant', 'Correct', 'Bien', 'Excellent'];

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 1; i <= 5; i++)
            IconButton(
              tooltip: '$i étoile${i > 1 ? 's' : ''}',
              iconSize: 36,
              icon: Icon(i <= value ? Icons.star : Icons.star_border, color: reviewStarColor),
              onPressed: () => onChanged(i),
            ),
        ],
      ),
      Text(value == 0 ? 'Touchez une étoile' : _labels[value - 1], style: Theme.of(context).textTheme.bodyMedium),
    ],
  );
}

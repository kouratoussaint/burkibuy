import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/components/mm_v2.dart';
import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_text_field.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/tokens.g.dart';
import '../../catalog/data/catalog_repository.dart';
import '../data/reviews_repository.dart';
import 'review_widgets.dart';

final adminReviewsProvider = FutureProvider.autoDispose.family<List<AdminReview>, String?>(
  (ref, status) => ref.watch(reviewsRepositoryProvider).adminList(status: status),
);

/// Modération des avis (lot 7.3, catalog.manage) : masquer avec un motif communiqué au client, ou remettre en ligne.
class AdminReviewsPage extends ConsumerStatefulWidget {
  const AdminReviewsPage({super.key});

  static const route = '/admin/avis';

  @override
  ConsumerState<AdminReviewsPage> createState() => _AdminReviewsPageState();
}

class _AdminReviewsPageState extends ConsumerState<AdminReviewsPage> {
  String? _status;
  bool _busy = false;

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
    final text = Theme.of(context).textTheme;
    final muted = text.bodySmall?.copyWith(color: MmColors.inkMuted);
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
    return Scaffold(
      appBar: AppBar(title: const Text('Avis clients')),
      body: ListView(
        padding: const EdgeInsets.all(MmSizes.pageGutter),
        children: [
          Wrap(
            spacing: MmSpace.s2,
            children: [
              for (final (code, label) in const [(null, 'Tous'), ('visible', 'En ligne'), ('hidden', 'Masqués')])
                ChoiceChip(
                  label: Text(label),
                  selected: _status == code,
                  showCheckmark: false,
                  selectedColor: MmColors.primary,
                  labelStyle: TextStyle(color: _status == code ? MmColors.onPrimary : MmColors.ink),
                  onSelected: (_) => setState(() => _status = code),
                ),
            ],
          ),
          const SizedBox(height: MmSpace.s3),
          switch (reviews) {
            AsyncError(:final error) => MmBanner(
              kind: MmBannerKind.error,
              message: error is CatalogFailure ? error.message : 'Chargement impossible.',
            ),
            AsyncData(:final value) when value.isEmpty => const MmTile(children: [Text('Aucun avis.')]),
            AsyncData(:final value) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final r in value) ...[
                  MmTile(
                    key: ValueKey('review-${r.id}'),
                    title: r.productName,
                    children: [
                      Row(
                        children: [
                          RatingStars(rating: r.rating.toDouble(), size: 16),
                          const SizedBox(width: MmSpace.s2),
                          Expanded(child: Text('${r.author} · commande ${r.orderNumber}', style: muted)),
                        ],
                      ),
                      if (r.comment != null) Text(r.comment!),
                      if (r.hidden) Text('Masqué : ${r.hiddenReason}', style: muted),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: _busy ? null : () => _set(r, visible: r.hidden),
                          child: Text(r.hidden ? 'Remettre en ligne' : 'Masquer'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: MmSpace.s3),
                ],
              ],
            ),
            _ => const MmListSkeleton(),
          },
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

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/format/date_time.dart';
import '../../../../core/supabase/providers.dart';
import '../../../../design_system/components/mm_banner.dart';
import '../../../../design_system/components/mm_toast.dart';
import '../../../../design_system/components/mm_v2.dart';
import '../../../../design_system/tokens.g.dart';
import '../shop/shop_providers.dart';

typedef SearchTrend = ({String term, int hits, bool shown});
typedef HiddenTerm = ({String term, DateTime hiddenAt, String? hiddenBy});
typedef SearchTrends = ({List<SearchTrend> terms, List<HiddenTerm> hidden});

/// Recherches tendance de l'accueil (lot S1, M3) : lecture et « Masquer ce mot » (permission catalog.manage).
class SearchTrendsRepository {
  SearchTrendsRepository(this._client);
  final SupabaseClient _client;

  Future<SearchTrends> load() async {
    final j = Map<String, dynamic>.from(await _client.rpc<dynamic>('admin_search_trends') as Map);
    return (
      terms: [
        for (final t in (j['terms'] as List? ?? const []).cast<Map<String, dynamic>>())
          (term: t['term'] as String, hits: (t['hits'] as num).toInt(), shown: t['shown'] as bool? ?? false),
      ],
      hidden: [
        for (final h in (j['hidden'] as List? ?? const []).cast<Map<String, dynamic>>())
          (
            term: h['term'] as String,
            hiddenAt: DateTime.parse(h['hidden_at'] as String).toLocal(),
            hiddenBy: h['hidden_by'] as String?,
          ),
      ],
    );
  }

  Future<void> setHidden(String term, {required bool hidden}) =>
      _client.rpc<dynamic>('admin_set_search_term_hidden', params: {'p_term': term, 'p_hidden': hidden});
}

final searchTrendsRepositoryProvider = Provider<SearchTrendsRepository>(
  (ref) => SearchTrendsRepository(ref.watch(supabaseClientProvider)),
);

final searchTrendsProvider = FutureProvider.autoDispose<SearchTrends>(
  (ref) => ref.watch(searchTrendsRepositoryProvider).load(),
);

/// Carte « Recherches tendance » de la page Accueil de la boutique (console).
class SearchTrendsCard extends ConsumerWidget {
  const SearchTrendsCard({super.key});

  Future<void> _toggle(BuildContext context, WidgetRef ref, String term, {required bool hidden}) async {
    try {
      await ref.read(searchTrendsRepositoryProvider).setHidden(term, hidden: hidden);
      ref
        ..invalidate(searchTrendsProvider)
        ..invalidate(trendingSearchesProvider);
      if (context.mounted) {
        MmToast.show(
          context,
          hidden ? '« $term » n\'apparaît plus.' : '« $term » peut de nouveau apparaître.',
          kind: MmBannerKind.success,
        );
      }
    } catch (e) {
      if (context.mounted) MmToast.show(context, mmErrorMessage(e, 'Action impossible.'), kind: MmBannerKind.error);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trends = ref.watch(searchTrendsProvider);
    final data = trends.value;
    const muted = TextStyle(fontSize: 12, color: MmColors.inkMuted);
    return Card(
      key: const ValueKey('search-trends-card'),
      margin: const EdgeInsets.only(top: 8),
      color: MmColors.tile,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Recherches tendance', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            const Text(
              'Mots cherchés ces 7 derniers jours. Un mot n\'est compté que s\'il trouve un article en ligne, une fois '
              'par appareil et par jour ; l\'accueil le propose à partir de 3 appareils.',
              style: muted,
            ),
            const SizedBox(height: 8),
            if (trends.hasError && data == null)
              Text(mmErrorMessage(trends.error!, 'Chargement impossible.'), style: muted)
            else if (data == null)
              const LinearProgressIndicator()
            else ...[
              if (data.terms.isEmpty) const Text('Aucune recherche ces 7 derniers jours.', style: muted),
              for (final t in data.terms)
                ListTile(
                  key: ValueKey('trend-${t.term}'),
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text(t.term, style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(
                    '${t.hits} appareil${t.hits > 1 ? 's' : ''}${t.shown ? ' · proposé sur l\'accueil' : ''}',
                  ),
                  trailing: TextButton(
                    key: ValueKey('trend-hide-${t.term}'),
                    onPressed: () => _toggle(context, ref, t.term, hidden: true),
                    child: const Text('Masquer ce mot'),
                  ),
                ),
              if (data.hidden.isNotEmpty) ...[
                const SizedBox(height: 8),
                const Text('Mots masqués', style: TextStyle(fontWeight: FontWeight.w700)),
                for (final h in data.hidden)
                  ListTile(
                    key: ValueKey('hidden-${h.term}'),
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text(h.term),
                    subtitle: Text(
                      'Masqué le ${mmDateTime(h.hiddenAt)}${h.hiddenBy == null ? '' : ' par ${h.hiddenBy}'}',
                    ),
                    trailing: TextButton(
                      key: ValueKey('trend-show-${h.term}'),
                      onPressed: () => _toggle(context, ref, h.term, hidden: false),
                      child: const Text('Afficher à nouveau'),
                    ),
                  ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

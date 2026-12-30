import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/tokens.g.dart';
import '../../catalog/data/catalog_repository.dart';
import '../../catalog/presentation/shop/shop_providers.dart';
import '../data/test_data_repository.dart';

final testDataRepositoryProvider = Provider<TestDataRepository>(
  (ref) => TestDataRepository(ref.watch(supabaseClientProvider)),
);
final testDataSummaryProvider = FutureProvider.autoDispose<TestDataSummary>(
  (ref) => ref.watch(testDataRepositoryProvider).summary(),
);

String _n(int n, String one, String many) => '$n ${n > 1 ? many : one}';

/// Administration → Données de test : choisir ce qu'on efface parmi les données de démonstration.
class AdminTestDataPage extends ConsumerStatefulWidget {
  const AdminTestDataPage({super.key});

  static const route = '/admin/donnees-test';

  @override
  ConsumerState<AdminTestDataPage> createState() => _AdminTestDataPageState();
}

class _AdminTestDataPageState extends ConsumerState<AdminTestDataPage> {
  TestDataChoice _c = (orders: false, reviews: false, products: false, categories: false);
  bool _busy = false;

  Future<void> _purge() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Effacer définitivement ?'),
        content: const Text('Les données de test cochées seront effacées. Les données réelles ne sont pas touchées.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Retour')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Effacer')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      final r = await ref.read(testDataRepositoryProvider).purge(_c);
      ref
        ..invalidate(testDataSummaryProvider)
        ..invalidate(shopCatalogProvider);
      setState(() => _c = (orders: false, reviews: false, products: false, categories: false));
      if (mounted) {
        MmToast.show(
          context,
          'Effacé : ${_n(r.products, 'article', 'articles')}, ${_n(r.orders, 'commande', 'commandes')}, '
          '${_n(r.reviews, 'avis', 'avis')}, ${_n(r.categories, 'catégorie', 'catégories')}.'
          '${r.keptProducts > 0 ? ' ${_n(r.keptProducts, 'article gardé et retiré', 'articles gardés et retirés')} de la vente (vendus avec un vrai article).' : ''}'
          '${r.keptCategories > 0 ? ' ${_n(r.keptCategories, 'catégorie gardée', 'catégories gardées')} (articles restants).' : ''}'
          '${r.photosLeft > 0 ? ' ${r.photosLeft} photo(s) non retirée(s) du stockage.' : ''}',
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
    final text = Theme.of(context).textTheme;
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    if (!perms.contains('settings.manage')) {
      return Scaffold(
        appBar: AppBar(title: const Text('Données de test')),
        body: const Padding(
          padding: EdgeInsets.all(MmSizes.pageGutter),
          child: MmBanner(kind: MmBannerKind.info, message: 'Cette page demande la permission « Paramètres ».'),
        ),
      );
    }
    final summary = ref.watch(testDataSummaryProvider);
    final s = summary.value;
    final ordersLocked = _c.products && (s?.orders ?? 0) > 0;
    final any = _c.orders || _c.reviews || _c.products || _c.categories;
    Widget box(String label, String detail, bool value, ValueChanged<bool> onChanged, {bool locked = false}) =>
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          activeColor: MmColors.primary,
          checkColor: MmColors.onPrimary,
          value: value,
          title: Text(label, style: text.titleSmall),
          subtitle: Text(detail),
          onChanged: _busy || locked ? null : (v) => onChanged(v ?? false),
        );

    return Scaffold(
      appBar: AppBar(title: const Text('Données de test')),
      bottomNavigationBar: s == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(MmSizes.pageGutter),
                child: MmButton(
                  label: 'Effacer la sélection',
                  variant: MmButtonVariant.danger,
                  loading: _busy,
                  onPressed: any && !_busy ? _purge : null,
                ),
              ),
            ),
      body: ListView(
        padding: const EdgeInsets.all(MmSizes.pageGutter),
        children: [
          Text(
            'Données de démonstration ajoutées pour essayer l’application. Les articles, commandes et catégories '
            'réels ne sont jamais effacés.',
            style: text.bodyMedium?.copyWith(color: MmColors.inkMuted),
          ),
          const SizedBox(height: MmSpace.s3),
          switch (summary) {
            AsyncError(:final error) => MmBanner(
              kind: MmBannerKind.error,
              message: error is CatalogFailure ? error.message : 'Chargement impossible.',
            ),
            _ when s == null => const Center(child: CircularProgressIndicator(color: MmColors.primary)),
            _ => MmTile(
              title: 'Choisir ce qu’on efface',
              icon: Icons.cleaning_services_outlined,
              children: [
                if (s.products + s.categories + s.orders + s.reviews == 0) const Text('Aucune donnée de test.'),
                box(
                  'Commandes',
                  '${_n(s.orders, 'commande', 'commandes')} d’articles de test seulement, avec leur argent dans le solde des boutiques',
                  _c.orders,
                  (v) => setState(
                    () => _c = (orders: v, reviews: _c.reviews, products: _c.products, categories: _c.categories),
                  ),
                  locked: ordersLocked,
                ),
                box(
                  'Avis',
                  '${_n(s.reviews, 'avis', 'avis')} sur des articles de test',
                  _c.reviews,
                  (v) => setState(
                    () => _c = (orders: _c.orders, reviews: v, products: _c.products, categories: _c.categories),
                  ),
                ),
                box(
                  'Articles et photos',
                  '${_n(s.products, 'article', 'articles')}, ${_n(s.photos, 'photo', 'photos')}, couleurs, tailles et stock',
                  _c.products,
                  (v) => setState(
                    () => _c = (
                      orders: _c.orders || (v && s.orders > 0),
                      reviews: _c.reviews,
                      products: v,
                      categories: _c.categories,
                    ),
                  ),
                ),
                box(
                  'Catégories',
                  '${_n(s.categories, 'catégorie', 'catégories')} de test (gardées tant qu’elles contiennent des articles)',
                  _c.categories,
                  (v) => setState(
                    () => _c = (orders: _c.orders, reviews: _c.reviews, products: _c.products, categories: v),
                  ),
                ),
                if (ordersLocked)
                  Text(
                    'Les commandes sont cochées d’office : des articles de test y figurent.',
                    style: text.bodySmall?.copyWith(color: MmColors.inkMuted),
                  ),
              ],
            ),
          },
        ],
      ),
    );
  }
}

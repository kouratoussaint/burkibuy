import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../../design_system/tokens.g.dart';
import '../../catalog/data/catalog_repository.dart' show CatalogFailure;
import '../../catalog/presentation/admin/admin_product_editor_page.dart';
import '../../catalog/presentation/shop/shop_providers.dart' show shopCatalogProvider;
import '../../catalog/presentation/shop/shop_widgets.dart' show CatalogImage;
import '../shops.dart';
import 'shop_widgets.dart';

/// « Mes articles » (maquette V1-M-MesArticles) : état, stock, publication, motif d'un retrait.
class MyProductsPage extends ConsumerStatefulWidget {
  const MyProductsPage({super.key, this.filter = 'all'});

  static const route = '/ma-boutique/articles';
  static String routeFor(String filter) => '$route?filtre=$filter';

  final String filter;

  @override
  ConsumerState<MyProductsPage> createState() => _MyProductsPageState();
}

class _MyProductsPageState extends ConsumerState<MyProductsPage> {
  static const _filters = [
    ('all', 'Tous'),
    ('published', 'En ligne'),
    ('draft', 'Brouillons'),
    ('withdrawn', 'Retirés'),
    ('low_stock', 'Stock bas'),
    ('archived', 'Archivés'),
  ];
  late String _filter = _filters.any((f) => f.$1 == widget.filter) ? widget.filter : 'all';
  final _search = TextEditingController();
  Timer? _debounce;
  String _query = '';
  String? _publishing;

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _publish(SellerProduct p) async {
    setState(() => _publishing = p.id);
    try {
      await ref.read(shopsRepositoryProvider).publish(p.id);
      ref.invalidate(myShopProductsProvider);
      ref.read(shopCatalogProvider.notifier).refresh().ignore();
      if (mounted) MmToast.show(context, '« ${p.name} » est en vente.', kind: MmBannerKind.success);
    } on CatalogFailure catch (e) {
      if (mounted) MmToast.show(context, e.message, kind: MmBannerKind.error);
    } finally {
      if (mounted) setState(() => _publishing = null);
    }
  }

  void _open(String? id) => context.push(AdminProductEditorPage.sellerRouteFor(id));

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(myShopProductsProvider((filter: _filter, search: _query)));
    final counts = list.value;
    final shop = ref.watch(myShopProvider).value;
    final canAdd = shop != null && !shop.suspended;
    return Scaffold(
      appBar: AppBar(title: const Text('Mes articles')),
      body: RefreshIndicator(
        color: MmColors.primary,
        onRefresh: () async {
          ref.invalidate(myShopProductsProvider);
        },
        child: ListView(
          padding: const EdgeInsets.all(MmSizes.pageGutter),
          children: [
            if ((counts?.count('all') ?? 0) > 8 || _query.isNotEmpty) ...[
              TextField(
                key: const ValueKey('my-products-search'),
                controller: _search,
                decoration: const InputDecoration(hintText: 'Rechercher un article', prefixIcon: Icon(Icons.search)),
                onChanged: (v) {
                  _debounce?.cancel();
                  _debounce = Timer(const Duration(milliseconds: 400), () => setState(() => _query = v.trim()));
                },
              ),
              const SizedBox(height: MmSpace.s3),
            ],
            Wrap(
              spacing: MmSpace.s2,
              runSpacing: MmSpace.s2,
              children: [
                for (final (id, label) in _filters)
                  if (id == 'all' || id == _filter || (counts?.count(id) ?? 0) > 0)
                    ChoiceChip(
                      key: ValueKey('filter-$id'),
                      label: Text(counts == null ? label : '$label ${counts.count(id)}'),
                      selected: _filter == id,
                      showCheckmark: false,
                      selectedColor: MmColors.ink,
                      labelStyle: TextStyle(
                        color: _filter == id ? Colors.white : MmColors.ink,
                        fontWeight: FontWeight.w600,
                      ),
                      shape: const StadiumBorder(),
                      side: const BorderSide(color: MmColors.border),
                      onSelected: (_) => setState(() => _filter = id),
                    ),
              ],
            ),
            const SizedBox(height: MmSpace.s3),
            ...switch (list) {
              AsyncValue(value: final v?) when v.items.isEmpty => [
                MmEmptyState(
                  icon: Icons.checkroom_outlined,
                  title: _query.isNotEmpty || _filter != 'all' ? 'Aucun article ici' : 'Ajoutez votre premier article',
                  message: _query.isNotEmpty || _filter != 'all'
                      ? null
                      : 'Une photo, un prix, une quantité : il est en vente dès que vous le publiez.',
                ),
              ],
              AsyncValue(value: final v?) => [
                for (final p in v.items) ...[
                  _ProductCard(
                    product: p,
                    publishing: _publishing == p.id,
                    onOpen: () => _open(p.id),
                    onPublish: canAdd && _publishing == null ? () => _publish(p) : null,
                    onWrite: () =>
                        writeToBurkiBuy(context, ref, 'Bonjour BurkiBuy, mon article « ${p.name} » a été retiré.'),
                  ),
                  const SizedBox(height: 10),
                ],
              ],
              AsyncError(:final error) => [
                MmErrorState(
                  message: error is CatalogFailure ? error.message : 'Chargement impossible.',
                  onRetry: () => ref.invalidate(myShopProductsProvider),
                ),
              ],
              _ => const [MmListSkeleton(rows: 4, padding: EdgeInsets.zero)],
            },
          ],
        ),
      ),
      bottomNavigationBar: canAdd
          ? MmActionBar(
              children: [
                MmButton(
                  key: const ValueKey('add-product'),
                  label: 'Ajouter un article',
                  icon: Icons.add,
                  onPressed: () => _open(null),
                ),
              ],
            )
          : null,
    );
  }
}

class _ProductCard extends StatelessWidget {
  const _ProductCard({
    required this.product,
    required this.publishing,
    required this.onOpen,
    required this.onPublish,
    required this.onWrite,
  });

  final SellerProduct product;
  final bool publishing;
  final VoidCallback onOpen;
  final VoidCallback? onPublish;
  final VoidCallback onWrite;

  @override
  Widget build(BuildContext context) {
    final p = product;
    final withdrawn = p.state == 'withdrawn';
    final (label, kind) = switch (p.state) {
      'published' => ('En ligne', MmPillKind.ok),
      'withdrawn' => ('Retiré par BurkiBuy', MmPillKind.bad),
      'archived' => ('Archivé', MmPillKind.mute),
      _ => ('Brouillon', MmPillKind.mute),
    };
    final price = p.promoFcfa ?? p.priceFcfa;
    return Material(
      key: ValueKey('my-product-${p.id}'),
      color: MmColors.tile,
      borderRadius: BorderRadius.circular(MmRadius.lg),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: withdrawn ? null : onOpen,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: SizedBox.square(dimension: 72, child: CatalogImage(path: p.thumbPath, decodeWidth: 200)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(p.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                        Text(
                          '${price == null ? 'Sans prix' : '${mmAmount(price)} F'}, ${p.available} en stock',
                          style: const TextStyle(fontSize: 13, color: MmColors.inkMuted),
                        ),
                        const SizedBox(height: 5),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            MmStatusPill(label: label, kind: kind),
                            if (p.lowStock && !withdrawn) const MmStatusPill(label: 'Stock bas', kind: MmPillKind.warn),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (withdrawn) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: const Color(0xFFFEF2F2), borderRadius: BorderRadius.circular(8)),
                  child: Text.rich(
                    TextSpan(
                      children: [
                        const TextSpan(
                          text: 'Motif : ',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        TextSpan(
                          text:
                              '${(p.withdrawnReason ?? 'non précisé').replaceAll(RegExp(r'\.$'), '')}. Cet article ne peut '
                              'pas être remis en ligne.',
                        ),
                      ],
                    ),
                    style: const TextStyle(fontSize: 13, color: Color(0xFF991B1B)),
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton(onPressed: onWrite, child: const Text('Écrire à BurkiBuy')),
              ] else if (p.state == 'draft') ...[
                const SizedBox(height: 10),
                const Text(
                  'Visible par vous seul. Publiez-le pour le mettre en vente.',
                  style: TextStyle(fontSize: 13, color: MmColors.inkMuted),
                ),
                const SizedBox(height: 8),
                MmButton(key: ValueKey('publish-${p.id}'), label: 'Publier', loading: publishing, onPressed: onPublish),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

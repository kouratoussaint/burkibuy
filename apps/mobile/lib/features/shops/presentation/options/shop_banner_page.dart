import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/format/date_time.dart';
import '../../../../design_system/components/mm_tabs.dart';
import '../../../../design_system/components/mm_v2.dart';
import '../../../../design_system/tokens.g.dart';
import '../../../banners/banner_design.dart';
import '../../../banners/banner_editor.dart';
import '../../shop_options.dart';
import '../../shops.dart';
import '../badge_page.dart';
import '../banner_crop_page.dart';
import '../public_shop_page.dart' show ShopBanner;
import '../shop_widgets.dart';
import 'option_parts.dart';

/// Articles en ligne de la boutique, pour illustrer une bannière.
final shopBannerProductsProvider = FutureProvider.autoDispose<List<BannerProduct>>((ref) async {
  final p = await ref.watch(shopsRepositoryProvider).myProducts(filter: 'published');
  return [
    for (final x in p.items)
      if (x.thumbPath != null) (id: x.id, name: x.name, thumb: x.thumbPath, price: x.promoFcfa ?? x.priceFcfa),
  ];
});

/// Ma bannière : celle en ligne, puis les cinq modèles ou sa propre image (maquettes L4-17 et L4-18).
class ShopBannerPage extends ConsumerWidget {
  const ShopBannerPage({super.key});

  static const route = '/ma-boutique/banniere';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shop = ref.watch(myShopProvider).value;
    final products = ref.watch(shopBannerProductsProvider).value ?? const <BannerProduct>[];
    return Scaffold(
      appBar: AppBar(title: const Text('Ma bannière')),
      body: OptionBody(
        value: ref.watch(shopOptionsProvider),
        retry: () => ref.invalidate(shopOptionsProvider),
        builder: (o) {
          final design = o.banner;
          final image = shop?.bannerPath;
          if (shop == null) return const MmListSkeleton(rows: 3, thumbnail: false);
          if (shop.bannerState != 'on') {
            return MmEmptyState(
              icon: Icons.panorama_outlined,
              title: shop.bannerState == 'verified_only'
                  ? 'Réservée aux boutiques vérifiées'
                  : 'Les bannières sont coupées pour le moment',
              message: shop.bannerState == 'verified_only'
                  ? 'Demandez la vérification pour afficher une bannière.'
                  : 'La vôtre est gardée.',
              actionLabel: shop.bannerState == 'verified_only' ? 'Demander la vérification' : null,
              onAction: shop.bannerState == 'verified_only' ? () => context.push(BadgePage.route) : null,
            );
          }
          if (design == null && image == null) return _gallery(context, ref, shop, products);
          final ended = design?.endsAt?.isBefore(DateTime.now()) ?? false;
          return MmTabList(
            children: [
              if (design != null) DesignBanner(design) else ShopBanner(path: image!, shop: shop.name),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      design == null
                          ? 'Votre image'
                          : '${design.template.label}${design.endsAt == null ? '' : ', jusqu’au ${mmDateTime(design.endsAt!)}'}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  ended
                      ? const MmStatusPill(label: 'Terminée', kind: MmPillKind.mute)
                      : const MmStatusPill(label: 'En ligne', kind: MmPillKind.ok),
                ],
              ),
              Row(
                spacing: 10,
                children: [
                  if (design != null)
                    Expanded(
                      child: OutlinedButton.icon(
                        key: const ValueKey('banner-edit'),
                        icon: const Icon(Icons.edit_outlined, size: 20),
                        label: const Text('Modifier'),
                        onPressed: () => _edit(context, ref, design, products),
                      ),
                    ),
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const ValueKey('banner-remove'),
                      style: OutlinedButton.styleFrom(foregroundColor: MmColors.error),
                      icon: const Icon(Icons.delete_outline, size: 20),
                      label: const Text('Retirer'),
                      onPressed: () async {
                        if (!await confirmOption(
                              context,
                              'Retirer la bannière ?',
                              design != null && image != null
                                  ? 'Votre image reprend sa place.'
                                  : 'Votre boutique s’affiche sans bannière.',
                              'Retirer',
                            ) ||
                            !context.mounted) {
                          return;
                        }
                        await _run(
                          context,
                          ref,
                          shop,
                          () => design != null
                              ? ref.read(shopOptionsRepositoryProvider).saveBanner(null)
                              : ref.read(shopsRepositoryProvider).setBanner(shop.id, null),
                          'Bannière retirée.',
                        );
                      },
                    ),
                  ),
                ],
              ),
              OutlinedButton.icon(
                key: const ValueKey('banner-change'),
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                icon: const Icon(Icons.auto_awesome_mosaic_outlined, size: 20),
                label: const Text('Choisir un autre modèle'),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => Consumer(
                      builder: (context, ref, _) => Scaffold(
                        appBar: AppBar(title: const Text('Choisir un modèle')),
                        body: _gallery(context, ref, shop, products, close: true),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _gallery(
    BuildContext context,
    WidgetRef ref,
    MyShop shop,
    List<BannerProduct> products, {
    bool close = false,
  }) => BannerGallery(
    templates: BannerTemplate.seller,
    products: products,
    onPick: (d) async {
      final saved = await _edit(context, ref, d, products);
      if (saved && close && context.mounted) Navigator.pop(context);
    },
    onOwnImage: () async {
      final photo = await pickShopPhoto(context, ref, 'Bannière de la boutique');
      if (photo == null || !context.mounted) return;
      final cropped = await BannerCropPage.open(context, photo, name: shop.name, logoPath: shop.logoPath);
      if (cropped == null || !context.mounted) return;
      final ok = await _run(
        context,
        ref,
        shop,
        () => ref.read(shopsRepositoryProvider).setBanner(shop.id, cropped),
        'Bannière en ligne.',
      );
      if (ok && close && context.mounted) Navigator.pop(context);
    },
  );

  Future<bool> _edit(BuildContext context, WidgetRef ref, BannerDesign d, List<BannerProduct> products) async {
    final shop = ref.read(myShopProvider).value;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => BannerEditorPage(
          initial: d,
          products: products,
          onSave: (x) => ref.read(shopOptionsRepositoryProvider).saveBanner(x),
        ),
      ),
    );
    if (!(saved ?? false) || shop == null || !context.mounted) return false;
    await _run(context, ref, shop, () async {}, 'Bannière en ligne.');
    return true;
  }

  Future<bool> _run(
    BuildContext context,
    WidgetRef ref,
    MyShop shop,
    Future<void> Function() action,
    String done,
  ) async {
    final ok = await runOption(context, ref, action, done);
    ref.invalidate(shopPageProvider(shop.id));
    return ok;
  }
}

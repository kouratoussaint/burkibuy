import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/router/app_router.dart';
import '../../../../design_system/components/mm_rich_text.dart';
import '../../../../design_system/tokens.g.dart';
import '../../../banners/banner_design.dart';
import '../../domain/shop_models.dart';
import 'product_page.dart';
import 'shop_providers.dart';
import 'shop_widgets.dart';

/// Blocs de l'accueil v2 (lot 10.3, maquette V2-Accueil).

/// « Livrer à Bobo-Dioulasso ▾ » : ville de l'adresse par défaut ; un appui ouvre « Mes adresses ».
class DeliveryAddressChip extends ConsumerWidget {
  const DeliveryAddressChip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final city = ref.watch(deliveryCityProvider);
    return InkWell(
      key: const ValueKey('home-address'),
      onTap: () => context.push(Routes.addresses),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Livrer à', style: TextStyle(fontSize: 12, height: 1.2, color: MmColors.onPrimary)),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    city ?? 'Ajouter une adresse',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
                      height: 1.25,
                      fontWeight: FontWeight.w700,
                      color: MmColors.highlight,
                    ),
                  ),
                ),
                const Icon(Icons.expand_more, size: 18, color: MmColors.highlight),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Bannières de l'équipe, défilant seules toutes les 5 s (arrêt si l'animation est réduite) ; rien sans bannière.
class HomeBannerCarousel extends ConsumerStatefulWidget {
  const HomeBannerCarousel({super.key, required this.onOpen});

  final ValueChanged<HomeBanner> onOpen;

  @override
  ConsumerState<HomeBannerCarousel> createState() => _HomeBannerCarouselState();
}

class _HomeBannerCarouselState extends ConsumerState<HomeBannerCarousel> {
  final _controller = PageController(viewportFraction: .92);
  Timer? _timer;
  int _page = 0;

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _schedule(int count) {
    _timer?.cancel();
    if (count < 2 || (MediaQuery.maybeDisableAnimationsOf(context) ?? false)) return;
    _timer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!mounted || !_controller.hasClients) return;
      _controller.animateToPage((_page + 1) % count, duration: MmMotion.transition, curve: Curves.easeOut);
    });
  }

  @override
  Widget build(BuildContext context) {
    final banners = ref.watch(homeBannersProvider).value ?? const <HomeBanner>[];
    if (banners.isEmpty) return const SizedBox.shrink();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _timer == null) _schedule(banners.length);
    });
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        children: [
          AspectRatio(
            aspectRatio: 2.4,
            child: PageView.builder(
              controller: _controller,
              itemCount: banners.length,
              onPageChanged: (i) => setState(() => _page = i),
              itemBuilder: (_, i) => Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: _BannerCard(banner: banners[i], onTap: () => widget.onOpen(banners[i])),
              ),
            ),
          ),
          if (banners.length > 1)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < banners.length; i++)
                    AnimatedContainer(
                      duration: MmMotion.feedback,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      width: i == _page ? 16 : 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: i == _page ? MmColors.primary : MmColors.border,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

Color _hex(String hex) => Color(int.parse('FF${hex.substring(1)}', radix: 16));

class _BannerCard extends StatelessWidget {
  const _BannerCard({required this.banner, required this.onTap});

  final HomeBanner banner;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    if (BannerDesign.fromJson(banner.view) case final design?) {
      return DesignBanner(design, fill: true, onTap: banner.linkKind == 'none' ? null : onTap);
    }
    final bg = _hex(banner.background);
    final dark = bg.computeLuminance() < .4;
    final fg = dark ? Colors.white : MmColors.ink;
    return Semantics(
      button: banner.linkKind != 'none',
      label: [banner.title, if (banner.subtitle != null) richTextPlain(banner.subtitle!)].join('. '),
      excludeSemantics: true,
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: banner.linkKind == 'none' ? null : onTap,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (banner.imagePath != null) CatalogImage(path: banner.imagePath, decodeWidth: 900),
              if (banner.imagePath != null)
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Color(0xB3111827), Color(0x00111827)],
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      banner.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: MmFonts.heading,
                        fontWeight: FontWeight.w700,
                        fontSize: 20,
                        height: 1.15,
                        color: banner.imagePath != null ? Colors.white : fg,
                      ),
                    ),
                    if (banner.subtitle != null) ...[
                      const SizedBox(height: 4),
                      MmRichText(
                        banner.subtitle!,
                        maxLines: 2,
                        style: TextStyle(fontSize: 13, color: banner.imagePath != null ? Colors.white : fg),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Garanties de la boutique : réglées dans la console (Paramètres › Textes et messages, lot F2) ;
/// {jours_retour} reprend le délai de retour. Masquées si aucune n'est affichée.
class GuaranteesStrip extends ConsumerWidget {
  const GuaranteesStrip({super.key});

  static IconData iconFor(String code) => switch (code) {
    'cash' => Icons.payments_outlined,
    'return' => Icons.assignment_return_outlined,
    'truck' => Icons.local_shipping_outlined,
    'star' => Icons.star_outline,
    'chat' => Icons.chat_outlined,
    'gift' => Icons.card_giftcard_outlined,
    'clock' => Icons.schedule_outlined,
    _ => Icons.verified_user_outlined,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final display = shopDisplay(ref);
    final items = [
      for (final g in display.guarantees)
        if (g.enabled && g.text.trim().isNotEmpty && (g.icon != 'return' || display.returnsEnabled))
          (iconFor(g.icon), display.fill(g.text)),
    ];
    if (items.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 14, 12, 0),
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
      decoration: BoxDecoration(color: MmColors.tile, borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          for (final (icon, label) in items)
            Expanded(
              child: Column(
                children: [
                  Icon(icon, size: 22, color: MmColors.successInk),
                  const SizedBox(height: 4),
                  Text(
                    label,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: MmColors.ink),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Catégories illustrées : rond avec la photo d'un article de la catégorie, nom dessous.
class IllustratedCategories extends StatelessWidget {
  const IllustratedCategories({super.key, required this.catalog, required this.onOpen});

  final ShopCatalog catalog;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    // Avant les premiers articles, toutes les catégories sont montrées.
    final used = catalog.usedRoots;
    final cats = used.isNotEmpty ? used : catalog.categories.where((c) => c.parentId == null).toList();
    if (cats.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 82 + MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.05).scale(11.5) * 2.7,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        itemCount: cats.length,
        separatorBuilder: (_, _) => const SizedBox(width: 2),
        itemBuilder: (_, i) {
          final c = cats[i];
          final photo = catalog.photoOf(c.id);
          return SizedBox(
            width: 92,
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => onOpen(c.id),
              child: Column(
                children: [
                  ClipOval(
                    child: SizedBox.square(
                      dimension: 72,
                      child: photo == null
                          ? ColoredBox(
                              color: MmColors.tile,
                              child: Icon(categoryIcon(c), color: MmColors.primary, size: 28),
                            )
                          : ColoredBox(
                              color: MmColors.tile,
                              child: CatalogImage(path: photo, decodeWidth: 200),
                            ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    c.name,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.05),
                    style: const TextStyle(fontSize: 11.5, height: 1.3, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Articles vus récemment (téléphone).
List<ShopProduct> recentlyViewedProducts(WidgetRef ref, ShopCatalog catalog) {
  final ids = ref.watch(recentlyViewedProvider).value ?? const <String>[];
  return [for (final id in ids) ?catalog.productById(id)];
}

/// Ouvre la fiche d'un article.
void openProduct(BuildContext context, ShopProduct p) => context.push(ProductPage.routeFor(p.id));

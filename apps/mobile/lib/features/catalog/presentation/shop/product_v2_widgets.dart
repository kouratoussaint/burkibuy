import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../design_system/components/mm_banner.dart';
import '../../../../design_system/components/mm_toast.dart';
import '../../../../design_system/components/mm_v2.dart';
import '../../../../design_system/tokens.g.dart';
import '../../../legal/legal_document.dart';
import '../../../legal/legal_page.dart';
import '../../../orders/presentation/order_tracking_widgets.dart' show friendlyDay;
import '../../../profile/presentation/profile_providers.dart';
import '../../data/shop_repository.dart';
import '../../domain/catalog_helpers.dart' show slugify;
import '../../domain/shop_models.dart';
import 'image_download.dart';
import 'shop_providers.dart';
import 'shop_widgets.dart';
import '../../../payments/payment_logos.dart';
import '../../../auth/presentation/guest_widgets.dart' show requireAccount;

/// Blocs de la fiche article v2 (lot 10.4, maquette V2-Article).

/// Galerie plein écran : glisser entre les photos, pincer ou toucher deux fois pour zoomer, miniatures en bas.
class FullScreenGallery extends ConsumerStatefulWidget {
  const FullScreenGallery({super.key, required this.paths, required this.initial, required this.title, this.shop});

  final List<String> paths;
  final int initial;
  final String title;

  /// Boutique de l'article, inscrite sur les images téléchargées.
  final String? shop;

  @override
  ConsumerState<FullScreenGallery> createState() => _FullScreenGalleryState();
}

class _FullScreenGalleryState extends ConsumerState<FullScreenGallery> {
  bool _saving = false;

  late final _pages = PageController(initialPage: widget.initial);
  late int _page = widget.initial;
  final _zoom = TransformationController();

  @override
  void dispose() {
    _pages.dispose();
    _zoom.dispose();
    super.dispose();
  }

  Future<void> _askDownload() async {
    var all = false;
    if (widget.paths.length > 1) {
      final r = await showModalBottomSheet<bool>(
        context: context,
        showDragHandle: true,
        backgroundColor: MmColors.tile,
        builder: (_) => _DownloadSheet(current: widget.paths[_page], count: widget.paths.length),
      );
      if (r == null || !mounted) return;
      all = r;
    }
    setState(() => _saving = true);
    final repo = ref.read(shopRepositoryProvider);
    final paths = all ? widget.paths : [widget.paths[_page]];
    String message;
    var kind = MmBannerKind.success;
    try {
      final n = await ref.read(imageDownloaderProvider)(
        [for (final p in paths) repo.publicUrl(p)],
        mark: watermarkText(widget.shop),
        name: slugify(widget.title),
      );
      if (n == paths.length) {
        message = n == 1 ? 'Image enregistrée dans la galerie.' : '$n images enregistrées dans la galerie.';
      } else {
        kind = MmBannerKind.error;
        message = n == 0
            ? 'Téléchargement impossible. Vérifiez votre réseau et réessayez.'
            : '$n image${n > 1 ? 's' : ''} sur ${paths.length} enregistrée${n > 1 ? 's' : ''}. Vérifiez votre réseau et réessayez.';
      }
    } on GalleryDenied {
      kind = MmBannerKind.error;
      message = 'Autorisez BurkiBuy à enregistrer des photos dans les réglages du téléphone.';
    } catch (_) {
      kind = MmBannerKind.error;
      message = 'Téléchargement impossible. Réessayez.';
    }
    if (!mounted) return;
    setState(() => _saving = false);
    MmToast.show(context, message, kind: kind);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(
      backgroundColor: Colors.black,
      foregroundColor: Colors.white,
      title: Text('${_page + 1} / ${widget.paths.length}'),
      actions: [
        if (shopDisplay(ref).imageDownload)
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton.icon(
              key: const ValueKey('gallery-download'),
              style: FilledButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: MmColors.ink,
                disabledBackgroundColor: Colors.white70,
                disabledForegroundColor: MmColors.ink,
                shape: const StadiumBorder(),
              ),
              onPressed: _saving ? null : _askDownload,
              icon: const Icon(Icons.download_outlined, size: 20),
              label: Text(_saving ? 'Un instant…' : 'Télécharger'),
            ),
          ),
      ],
    ),
    body: Column(
      children: [
        Expanded(
          child: PageView.builder(
            controller: _pages,
            itemCount: widget.paths.length,
            onPageChanged: (i) => setState(() {
              _page = i;
              _zoom.value = Matrix4.identity();
            }),
            itemBuilder: (_, i) => GestureDetector(
              onDoubleTap: () => _zoom.value = _zoom.value.getMaxScaleOnAxis() > 1
                  ? Matrix4.identity()
                  : (Matrix4.identity()..scaleByDouble(2.5, 2.5, 1, 1)),
              child: InteractiveViewer(
                transformationController: i == _page ? _zoom : null,
                maxScale: 4,
                child: Semantics(
                  image: true,
                  label: '${widget.title}, photo ${i + 1}',
                  child: CatalogImage(path: widget.paths[i], fit: BoxFit.contain, decodeWidth: 1600),
                ),
              ),
            ),
          ),
        ),
        if (widget.paths.length > 1)
          SizedBox(
            height: 72,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.all(8),
              itemCount: widget.paths.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) => GestureDetector(
                onTap: () => _pages.animateToPage(i, duration: MmMotion.transition, curve: Curves.easeOut),
                child: Container(
                  width: 56,
                  decoration: BoxDecoration(
                    border: Border.all(color: i == _page ? MmColors.primary : Colors.transparent, width: 2),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: CatalogImage(path: widget.paths[i], decodeWidth: 160),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

/// « Cette image » ou « Toutes les images » (maquette L1-7). Rend vrai pour toutes.
class _DownloadSheet extends StatelessWidget {
  const _DownloadSheet({required this.current, required this.count});

  final String current;
  final int count;

  @override
  Widget build(BuildContext context) {
    Widget row(String key, Widget leading, String title, bool all) => Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        border: Border.all(color: MmColors.border),
        borderRadius: BorderRadius.circular(14),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        type: MaterialType.transparency,
        child: ListTile(
          key: ValueKey(key),
          leading: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: SizedBox.square(dimension: 48, child: leading),
          ),
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: const Text('Dans la galerie du téléphone'),
          trailing: const Icon(Icons.download_outlined, color: MmColors.primary),
          onTap: () => Navigator.pop(context, all),
        ),
      ),
    );
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Télécharger', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            row(
              'download-one',
              CatalogImage(path: current, decodeWidth: 160, fit: BoxFit.contain),
              'Cette image',
              false,
            ),
            row(
              'download-all',
              const ColoredBox(
                color: MmColors.iconTint,
                child: Icon(Icons.photo_library_outlined, color: MmColors.primary),
              ),
              'Toutes les images ($count)',
              true,
            ),
            const Text(
              'Le nom BurkiBuy et celui de la boutique restent sur les images.',
              style: TextStyle(fontSize: 13, color: MmColors.inkMuted),
            ),
          ],
        ),
      ),
    );
  }
}

/// Miniatures sous la grande photo (une par photo).
class GalleryThumbnails extends StatelessWidget {
  const GalleryThumbnails({super.key, required this.paths, required this.current, required this.onTap});

  final List<String> paths;
  final int current;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    if (paths.length < 2) return const SizedBox.shrink();
    return Container(
      color: MmColors.tile,
      height: 64,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        itemCount: paths.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (_, i) => Semantics(
          button: true,
          selected: i == current,
          label: 'Photo ${i + 1}',
          child: GestureDetector(
            onTap: () => onTap(i),
            child: Container(
              width: 48,
              decoration: BoxDecoration(
                border: Border.all(color: i == current ? MmColors.primary : MmColors.border, width: 2),
                borderRadius: BorderRadius.circular(8),
              ),
              clipBehavior: Clip.antiAlias,
              child: CatalogImage(path: paths[i], decodeWidth: 140),
            ),
          ),
        ),
      ),
    );
  }
}

/// Lien « Guide des tailles » ; ouvre le tableau dans une feuille.
class SizeGuideLink extends ConsumerWidget {
  const SizeGuideLink({super.key, required this.product, required this.catalog});

  final ShopProduct product;
  final ShopCatalog catalog;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final guide = sizeGuideFor(ref.watch(sizeGuidesProvider).value ?? const [], product, catalog);
    if (guide == null) return const SizedBox.shrink();
    return TextButton.icon(
      key: const ValueKey('size-guide'),
      style: TextButton.styleFrom(foregroundColor: MmColors.ink, padding: EdgeInsets.zero),
      icon: const Icon(Icons.straighten, size: 18),
      label: const Text('Guide des tailles', style: TextStyle(decoration: TextDecoration.underline)),
      onPressed: () => showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        backgroundColor: MmColors.tile,
        isScrollControlled: true,
        builder: (_) => SizeGuideTable(guide: guide),
      ),
    );
  }
}

class SizeGuideTable extends StatelessWidget {
  const SizeGuideTable({super.key, required this.guide});

  final SizeGuide guide;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(guide.title, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              headingRowColor: const WidgetStatePropertyAll(MmColors.surfaceMuted),
              columnSpacing: 20,
              columns: [
                for (final c in guide.columns)
                  DataColumn(
                    label: Text(c, style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
              ],
              rows: [
                for (final r in guide.rows)
                  DataRow(
                    cells: [for (var i = 0; i < guide.columns.length; i++) DataCell(Text(i < r.length ? r[i] : ''))],
                  ),
              ],
            ),
          ),
          if (guide.note != null) ...[
            const SizedBox(height: 10),
            Text(guide.note!, style: const TextStyle(fontSize: 12, color: MmColors.inkMuted)),
          ],
        ],
      ),
    ),
  );
}

/// « Plus que 3 en stock » pour la variante choisie (ou la plus basse de l'article).
class LowStockNote extends ConsumerWidget {
  const LowStockNote({super.key, required this.productId, this.variantId});

  final String productId;
  final String? variantId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final low = ref.watch(lowStockProvider(productId)).value ?? const <String, int>{};
    final n = variantId != null ? low[variantId] : (low.isEmpty ? null : low.values.reduce((a, b) => a < b ? a : b));
    if (n == null) return const SizedBox.shrink();
    return Row(
      children: [
        const Icon(Icons.local_fire_department, size: 18, color: MmColors.discount),
        const SizedBox(width: 4),
        Text(
          'Plus que $n en stock',
          style: const TextStyle(color: MmColors.discount, fontWeight: FontWeight.w700),
        ),
      ],
    );
  }
}

/// « Me prévenir du retour » : alerte posée (ou retirée) pour l'article ou la variante choisie.
class BackInStockButton extends ConsumerStatefulWidget {
  const BackInStockButton({super.key, required this.product, this.variantId});

  final ShopProduct product;
  final String? variantId;

  @override
  ConsumerState<BackInStockButton> createState() => _BackInStockButtonState();
}

class _BackInStockButtonState extends ConsumerState<BackInStockButton> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final alerts = ref.watch(myAlertsProvider).value ?? const <String>{};
    final key = ShopRepository.alertKey(widget.product.id, 'stock', widget.variantId);
    final on = alerts.contains(key);
    return FilledButton.icon(
      key: const ValueKey('back-in-stock'),
      style: FilledButton.styleFrom(
        backgroundColor: on ? MmColors.surfaceMuted : MmColors.ink,
        foregroundColor: on ? MmColors.ink : Colors.white,
        minimumSize: const Size.fromHeight(48),
      ),
      icon: Icon(on ? Icons.notifications_active : Icons.notifications_none),
      label: Text(on ? 'Vous serez prévenu · Annuler' : 'Me prévenir du retour'),
      onPressed: _busy
          ? null
          : () async {
              if (!await requireAccount(context, ref, 'Créez un compte pour être prévenu du retour en stock.')) return;
              setState(() => _busy = true);
              final repo = ref.read(shopRepositoryProvider);
              try {
                if (on) {
                  await repo.removeAlert(widget.product.id, 'stock', variantId: widget.variantId);
                } else {
                  await repo.addAlert(widget.product.id, 'stock', variantId: widget.variantId);
                }
                ref.invalidate(myAlertsProvider);
                if (context.mounted) {
                  MmToast.show(
                    context,
                    on ? 'Alerte retirée.' : 'Nous vous prévenons dès son retour en stock.',
                    kind: MmBannerKind.success,
                  );
                }
              } catch (e) {
                if (context.mounted) {
                  MmToast.show(context, mmErrorMessage(e, 'Action impossible.'), kind: MmBannerKind.error);
                }
              } finally {
                if (mounted) setState(() => _busy = false);
              }
            },
    );
  }
}

/// Livraison estimée pour la ville de l'adresse par défaut (délais réglés par la boutique).
class DeliveryEstimateRow extends ConsumerWidget {
  const DeliveryEstimateRow({super.key, this.seller, this.now});

  /// Vendeur de l'article ; vide pour un article de BurkiBuy.
  final ShopSeller? seller;

  final DateTime? now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final addresses = ref.watch(addressesProvider).value ?? const [];
    final city = addresses.isEmpty ? null : (addresses.where((a) => a.isDefault).firstOrNull ?? addresses.first).city;
    final lead = ref.watch(deliveryLeadProvider).value;
    final fee = ref.watch(cityFeeProvider).value;
    final at = now ?? DateTime.now();
    final title = lead == null
        ? 'Livraison selon votre ville'
        : city == null
        ? 'Livré en ${_hours(lead.byCity.values.isEmpty ? lead.fallback : lead.byCity.values.reduce((a, b) => a < b ? a : b))} à ${_hours(lead.fallback)}'
        : 'Livré ${friendlyDay(
            estimatedArrival(city, lead.byCity, lead.fallback, shopCity: seller?.city, now: at),
            now: at,
          )} à $city';
    return _Row(
      icon: Icons.local_shipping_outlined,
      color: MmColors.successInk,
      title: title,
      subtitle:
          '${fee == null ? 'Frais selon votre ville, affichés avant de confirmer' : 'Frais de livraison : ${mmAmount(fee)} F'}'
          '${seller == null || seller!.isPlatform || seller!.pickup ? ' · ou retrait gratuit à la boutique' : ''}',
    );
  }

  static String _hours(int h) => h % 24 == 0 ? '${h ~/ 24 * 24} h' : '$h h';
}

/// Paiement, retours et protection (renvoient aux conditions de vente) ; textes réglés dans la console
/// (Paramètres › Textes et messages, lot F2). Retours fermés : la ligne des retours disparaît.
class PurchaseProtectionRows extends ConsumerWidget {
  const PurchaseProtectionRows({super.key, this.seller});

  /// Vendeur de l'article : les espèces ne sont annoncées que s'il les accepte.
  final ShopSeller? seller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = shopDisplay(ref);
    final r = d.reassurance;
    ({String title, String subtitle})? at(int i) => i < r.length && r[i].title.trim().isNotEmpty
        ? (title: d.fill(r[i].title), subtitle: d.fill(r[i].subtitle))
        : null;
    final pay = at(0), ret = d.returnsEnabled ? at(1) : null, protect = at(2);
    return Column(
      children: [
        if (pay != null)
          _Row(
            icon: Icons.lock_outline_rounded,
            title: pay.title,
            subtitle: seller?.cod == true ? '${pay.subtitle}\nEspèces acceptées à la livraison' : pay.subtitle,
            trailing: const Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [
                MobileMoneyLogo(code: 'orange_money', size: 28),
                MobileMoneyLogo(code: 'moov_money', size: 28),
              ],
            ),
          ),
        if (ret != null)
          InkWell(
            onTap: () => context.push(LegalPage.routeFor(LegalIds.terms)),
            child: _Row(
              icon: Icons.assignment_return_outlined,
              title: ret.title,
              subtitle: ret.subtitle,
              trailing: const Icon(Icons.chevron_right, color: MmColors.inkMuted),
            ),
          ),
        if (protect != null) _Row(icon: Icons.verified_user_outlined, title: protect.title, subtitle: protect.subtitle),
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.icon, required this.title, required this.subtitle, this.trailing, this.color});

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget? trailing;
  final Color? color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 22, color: color ?? MmColors.ink),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(fontWeight: FontWeight.w600, color: color ?? MmColors.ink),
              ),
              Text(subtitle, style: const TextStyle(fontSize: 12, color: MmColors.inkMuted)),
            ],
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

/// « Vous aimerez aussi » : articles semblables en rangée.
class SimilarProductsStrip extends StatelessWidget {
  const SimilarProductsStrip({super.key, required this.products, required this.onOpen});

  final List<ShopProduct> products;
  final ValueChanged<ShopProduct> onOpen;

  @override
  Widget build(BuildContext context) {
    if (products.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(top: MmSpace.s2),
      color: MmColors.tile,
      padding: const EdgeInsets.fromLTRB(14, 14, 0, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Vous aimerez aussi', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 10),
          SizedBox(
            height: productCardExtent(MediaQuery.textScalerOf(context), 150),
            child: ListView.separated(
              key: const ValueKey('similar-products'),
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.only(right: 14),
              itemCount: products.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (_, i) => SizedBox(
                width: 150,
                child: ProductCard(product: products[i], onTap: () => onOpen(products[i]), flat: true),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Favoris : alerte de baisse de prix pour tous les favoris (lot 10.7). Une alerte retient le prix du moment ;
/// la boutique prévient quand il baisse.
class PriceAlertsSwitch extends ConsumerStatefulWidget {
  const PriceAlertsSwitch({super.key, required this.productIds});

  final List<String> productIds;

  @override
  ConsumerState<PriceAlertsSwitch> createState() => _PriceAlertsSwitchState();
}

class _PriceAlertsSwitchState extends ConsumerState<PriceAlertsSwitch> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final alerts = ref.watch(myAlertsProvider).value ?? const <String>{};
    final on =
        widget.productIds.isNotEmpty &&
        widget.productIds.every((id) => alerts.contains(ShopRepository.alertKey(id, 'price')));
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      decoration: BoxDecoration(color: MmColors.tile, borderRadius: BorderRadius.circular(14)),
      child: SwitchListTile(
        key: const ValueKey('price-alerts'),
        secondary: const Icon(Icons.trending_down, color: MmColors.discount),
        title: const Text('Alerte de baisse de prix', style: TextStyle(fontWeight: FontWeight.w600)),
        subtitle: const Text('Être prévenu quand un favori baisse de prix'),
        value: on,
        activeTrackColor: MmColors.primary,
        onChanged: _busy
            ? null
            : (v) async {
                setState(() => _busy = true);
                final repo = ref.read(shopRepositoryProvider);
                try {
                  for (final id in widget.productIds) {
                    final has = alerts.contains(ShopRepository.alertKey(id, 'price'));
                    if (v && !has) await repo.addAlert(id, 'price');
                    if (!v && has) await repo.removeAlert(id, 'price');
                  }
                } catch (e) {
                  if (context.mounted) {
                    MmToast.show(context, mmErrorMessage(e, 'Action impossible.'), kind: MmBannerKind.error);
                  }
                } finally {
                  ref.invalidate(myAlertsProvider);
                  if (mounted) setState(() => _busy = false);
                }
              },
      ),
    );
  }
}

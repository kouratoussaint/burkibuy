import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/tokens.g.dart';
import '../../catalog/presentation/shop/shop_widgets.dart' show CatalogImage;
import '../../orders/presentation/order_detail_page.dart' show externalLinkLauncherProvider, supportWhatsappProvider;
import '../shops.dart';

/// Logo de la boutique, sinon ses initiales en blanc sur vert.
class ShopLogo extends StatelessWidget {
  const ShopLogo({super.key, required this.name, this.path, this.size = 48});

  final String name;
  final String? path;
  final double size;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(size * .24),
    child: Container(
      width: size,
      height: size,
      color: MmColors.primary,
      alignment: Alignment.center,
      child: path == null
          ? Text(
              name
                  .trim()
                  .split(RegExp(r'\s+'))
                  .where((w) => w.isNotEmpty)
                  .take(2)
                  .map((w) => w[0].toUpperCase())
                  .join(),
              style: TextStyle(
                fontFamily: MmFonts.heading,
                fontWeight: FontWeight.w700,
                fontSize: size * .34,
                color: MmColors.onPrimary,
              ),
            )
          : SizedBox.expand(child: CatalogImage(path: path, decodeWidth: 200)),
    ),
  );
}

/// « Boutique vérifiée » : badge donné par BurkiBuy après contrôle des documents.
class VerifiedMark extends StatelessWidget {
  const VerifiedMark({super.key, this.label = true});

  final bool label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      const Icon(Icons.verified_outlined, size: 16, color: MmColors.primary, semanticLabel: 'Boutique vérifiée'),
      if (label) ...[
        const SizedBox(width: 5),
        const Text(
          'Boutique vérifiée',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: MmColors.primary),
        ),
      ],
    ],
  );
}

/// Deux cartes côte à côte : particulier ou entreprise.
class SellerTypeChoice extends StatelessWidget {
  const SellerTypeChoice({super.key, required this.value, required this.hints, required this.onChanged});

  final SellerType value;
  final Map<SellerType, String> hints;
  final ValueChanged<SellerType> onChanged;

  @override
  Widget build(BuildContext context) => IntrinsicHeight(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        for (final t in SellerType.values)
          Expanded(
            child: Semantics(
              button: true,
              selected: t == value,
              child: Material(
                color: t == value ? MmColors.iconTint : MmColors.tile,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(MmRadius.lg),
                  side: BorderSide(color: t == value ? MmColors.primary : MmColors.border, width: t == value ? 1.5 : 1),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  key: ValueKey('seller-${t.name}'),
                  onTap: () => onChanged(t),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          t == SellerType.individual ? Icons.person_outline : Icons.business_outlined,
                          color: MmColors.primary,
                        ),
                        const SizedBox(height: 6),
                        Text(t.label, style: const TextStyle(fontWeight: FontWeight.w700)),
                        Text(hints[t] ?? '', style: const TextStyle(fontSize: 12.5, color: MmColors.inkMuted)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

/// Ligne « icône + explication » (cadenas, portefeuille…).
class ShopNote extends StatelessWidget {
  const ShopNote({super.key, required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 1),
        child: Icon(icon, size: 17, color: MmColors.inkMuted),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Text(text, style: const TextStyle(fontSize: 13, height: 1.4, color: MmColors.inkMuted)),
      ),
    ],
  );
}

/// Appareil photo ou galerie, puis la photo choisie.
Future<PickedPhoto?> pickShopPhoto(BuildContext context, WidgetRef ref, String title) async {
  final source = await showModalBottomSheet<ImageSource>(
    context: context,
    showDragHandle: true,
    backgroundColor: MmColors.tile,
    builder: (c) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(MmSizes.pageGutter, 0, MmSizes.pageGutter, MmSpace.s4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: Theme.of(c).textTheme.titleLarge),
            const SizedBox(height: MmSpace.s4),
            MmButton(
              label: 'Prendre une photo',
              icon: Icons.photo_camera_outlined,
              onPressed: () => Navigator.pop(c, ImageSource.camera),
            ),
            const SizedBox(height: MmSpace.s2),
            MmButton(
              label: 'Choisir dans la galerie',
              icon: Icons.photo_library_outlined,
              variant: MmButtonVariant.secondary,
              onPressed: () => Navigator.pop(c, ImageSource.gallery),
            ),
          ],
        ),
      ),
    ),
  );
  if (source == null) return null;
  try {
    return await ref.read(shopPhotoPickerProvider)(source);
  } catch (_) {
    if (context.mounted) {
      MmToast.show(context, 'Photo indisponible : autorisez l’appareil photo ou la galerie.', kind: MmBannerKind.error);
    }
    return null;
  }
}

/// Ouvre WhatsApp vers BurkiBuy avec un message prérempli.
Future<void> writeToBurkiBuy(BuildContext context, WidgetRef ref, String message) async {
  String? n;
  try {
    n = await ref.read(supportWhatsappProvider.future);
  } catch (_) {}
  final ok =
      n != null &&
      await ref.read(externalLinkLauncherProvider)(Uri.https('wa.me', '/${n.replaceAll('+', '')}', {'text': message}));
  if (!ok && context.mounted) {
    MmToast.show(
      context,
      'WhatsApp indisponible. Voyez « Centre d’aide » dans votre compte.',
      kind: MmBannerKind.warning,
    );
  }
}

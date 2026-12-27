import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../../design_system/tokens.g.dart';
import '../shops.dart';
import 'my_shop_page.dart';
import 'shop_form_page.dart';
import 'shop_widgets.dart';

/// Mon compte : « Vendez sur BurkiBuy » pour qui n'a pas de boutique (maquette V1-M-Compte), sinon « Ma boutique ».
/// Rien pendant le chargement, hors connexion, ou quand BurkiBuy a fermé les ouvertures.
class SellCard extends ConsumerWidget {
  const SellCard({super.key, this.offer = true});

  /// Montre « Vendez sur BurkiBuy » à qui n'a pas de boutique ; sans cela, rien (Compte, design mixte du 27/12/2026).
  final bool offer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mine = ref.watch(myShopProvider);
    if (!mine.hasValue) return const SizedBox.shrink();
    final shop = mine.value;
    if (shop == null && !offer) return const SizedBox.shrink();
    if (shop == null) {
      final info = ref.watch(marketplaceInfoProvider).value;
      if (info == null || !info.openEnabled) return const SizedBox.shrink();
    }
    return Padding(
      padding: offer ? const EdgeInsets.fromLTRB(10, 8, 10, 0) : const EdgeInsets.fromLTRB(14, 10, 14, 0),
      child: Material(
        color: MmColors.tile,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: MmColors.primary),
        ),
        clipBehavior: Clip.antiAlias,
        child: shop == null
            ? Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 52,
                          height: 52,
                          decoration: BoxDecoration(color: MmColors.iconTint, borderRadius: BorderRadius.circular(12)),
                          child: const Icon(Icons.storefront_outlined, color: MmColors.primary, size: 28),
                        ),
                        const SizedBox(width: 12),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Vendez sur BurkiBuy',
                                style: TextStyle(
                                  fontFamily: MmFonts.heading,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 16,
                                ),
                              ),
                              Text(
                                'Ouvrez votre boutique et proposez vos articles dans toutes les villes livrées.',
                                style: TextStyle(fontSize: 13, color: MmColors.inkMuted),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    MmButton(
                      key: const ValueKey('open-shop'),
                      label: 'Ouvrir ma boutique',
                      onPressed: () => context.push(ShopFormPage.route),
                    ),
                  ],
                ),
              )
            : ListTile(
                key: const ValueKey('account-shop'),
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                leading: ShopLogo(name: shop.name, path: shop.logoPath, size: 44),
                title: const Text('Ma boutique', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(shop.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    MmStatusPill(
                      label: shop.suspended ? 'Suspendue' : 'Ouverte',
                      kind: shop.suspended ? MmPillKind.bad : MmPillKind.ok,
                    ),
                    const Icon(Icons.chevron_right, color: MmColors.inkMuted),
                  ],
                ),
                onTap: () => context.push(MyShopPage.route),
              ),
      ),
    );
  }
}

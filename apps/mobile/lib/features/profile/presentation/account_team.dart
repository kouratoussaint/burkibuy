import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/router/app_router.dart';
import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_tone.dart' show MmIcons;
import '../../admin/data/console_repository.dart';
import '../../admin/presentation/console_home_page.dart' show consoleTasks;
import '../../admin/presentation/team_settings_page.dart';
import '../../catalog/data/catalog_repository.dart' show platformShopId;
import '../../shops/admin/admin_shops_pages.dart' show AdminShopPage;
import '../../shops/presentation/my_shop_page.dart';
import '../../shops/seller_orders.dart';
import '../../shops/shops.dart';
import 'widgets/account_rows.dart';

/// Raccourci de travail d'un membre de l'équipe ; il suit ses droits, pas le nom de son rôle.
enum TeamShortcut { orders, proofs, payouts, deliveries }

/// L'administrateur (qui gère l'équipe) n'a que la console, avec le total à traiter. Même ordre que l'écran
/// d'ouverture de la console : gérer les commandes, sinon livrer, sinon encaisser.
List<TeamShortcut> teamShortcutsFor(Set<String> perms) {
  if (perms.contains('users.manage')) return const [];
  final cashier =
      !perms.contains('orders.manage') && !perms.contains('deliveries.manage') && perms.contains('payments.record');
  return [
    if (perms.contains('orders.manage'))
      TeamShortcut.orders
    else if (perms.contains('deliveries.manage'))
      TeamShortcut.deliveries,
    if (cashier) TeamShortcut.proofs,
    if (perms.contains('shops.payouts')) TeamShortcut.payouts,
  ];
}

/// Vendeur : « Ma boutique » en premier (la boutique officielle pour un administrateur qui n'en a pas), avec les commandes à confirmer (maquette CB-2).
class AccountShopBlock extends ConsumerWidget {
  const AccountShopBlock({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mine = ref.watch(myShopProvider);
    final shop = mine.value;
    if (shop == null) {
      // Administrateur sans boutique à lui : la boutique officielle, dans la console (31/12/2026).
      final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
      if (mine.isLoading || !perms.contains('users.manage')) return const SizedBox.shrink();
      return AccountBlock(
        rows: [
          AccountRow(
            Icons.storefront_outlined,
            'Ma boutique',
            key: const ValueKey('account-official-shop'),
            value: 'BurkiBuy',
            onTap: () => context.push(AdminShopPage.routeFor(platformShopId)),
          ),
        ],
      );
    }
    return AccountBlock(
      rows: [
        AccountRow(
          Icons.storefront_outlined,
          'Ma boutique',
          key: const ValueKey('account-shop'),
          value: shop.suspended ? 'Suspendue' : shop.name,
          warn: shop.suspended,
          count: ref.watch(sellerOrdersProvider).value?.count(SellerTab.toConfirm) ?? 0,
          onTap: () => context.push(MyShopPage.route),
        ),
      ],
    );
  }
}

/// Équipe de BurkiBuy (maquettes CB-3 à CB-6) : le travail du rôle, la console, puis la page d'ouverture et les alertes.
class AccountTeamBlock extends ConsumerWidget {
  const AccountTeamBlock({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    if (perms.isEmpty) return const SizedBox.shrink();
    final o = ref.watch(consoleOverviewProvider).value;
    final header = ref.watch(consoleHeaderProvider).value;
    final roles = header?.roles.join(', ') ?? '';
    final shortcuts = teamShortcutsFor(perms);
    int n(String k) => o?.count(k) ?? 0;
    // Administrateur seulement : ailleurs, le raccourci porte déjà le nombre.
    final total = o == null || !perms.contains('users.manage')
        ? 0
        : consoleTasks(o, header?.returnsOpen).fold(0, (a, t) => a + t.n);
    return AccountBlock(
      title: roles.isEmpty ? 'Équipe BurkiBuy' : 'Équipe BurkiBuy, ${roles[0].toLowerCase()}${roles.substring(1)}',
      rows: [
        for (final s in shortcuts)
          switch (s) {
            TeamShortcut.orders => AccountRow(
              Icons.inventory_2_outlined,
              'Commandes à traiter',
              key: const ValueKey('team-orders'),
              count: n('to_confirm') + n('sellers_to_confirm'),
              onTap: () => context.push('/admin/commandes?statut=received'),
            ),
            TeamShortcut.deliveries => AccountRow(
              Icons.local_shipping_outlined,
              'Livraisons à faire',
              key: const ValueKey('team-deliveries'),
              count: n('my_deliveries'),
              onTap: () => context.push('/admin/livraisons'),
            ),
            TeamShortcut.proofs => AccountRow(
              MmIcons.proofs,
              'Captures à vérifier',
              key: const ValueKey('team-proofs'),
              count: n('proofs'),
              onTap: () => context.push('/admin/captures'),
            ),
            TeamShortcut.payouts => AccountRow(
              Icons.payments_outlined,
              'Retraits à payer',
              key: const ValueKey('team-payouts'),
              count: n('payouts_to_send'),
              onTap: () => context.push('/admin/retraits'),
            ),
          },
        AccountRow(
          Icons.admin_panel_settings_outlined,
          'Console d’administration',
          key: const ValueKey('account-staff'),
          count: total,
          onTap: () => context.push(Routes.admin),
        ),
        AccountRow(
          Icons.tune_rounded,
          'Page d’ouverture et alertes',
          key: const ValueKey('account-team-settings'),
          onTap: () => context.push(TeamSettingsPage.route),
        ),
      ],
    );
  }
}

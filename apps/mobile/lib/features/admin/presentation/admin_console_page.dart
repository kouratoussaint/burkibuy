import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../catalog/presentation/shop/shop_providers.dart' show shopDisplay;

import '../../../core/router/app_router.dart';
import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_tone.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../../design_system/tokens.g.dart';
import '../../catalog/presentation/admin/admin_catalog_page.dart';
import '../data/console_repository.dart';
import 'console_home_page.dart';
import 'team_settings_page.dart';
import '../../orders/presentation/admin/admin_deliveries_page.dart';
import '../../orders/presentation/admin/admin_orders_page.dart';
import '../../profile/presentation/profile_providers.dart';
import '../domain/admin_console.dart';
import '../domain/admin_modules.dart';

/// Console Android de l'équipe (lot 10.1b, maquettes D30) : Accueil · Commandes · Livraisons · Articles · Plus.
/// Les onglets suivent les permissions renvoyées par le serveur ; chaque rôle arrive sur son écran utile (D29).
/// Retour : vers l'onglet d'ouverture, puis vers la boutique.
class AdminConsolePage extends ConsumerStatefulWidget {
  const AdminConsolePage({super.key});

  @override
  ConsumerState<AdminConsolePage> createState() => _AdminConsolePageState();
}

class _AdminConsolePageState extends ConsumerState<AdminConsolePage> {
  ConsoleTab? _tab;
  ConsoleTab? _landingTab;
  final _visited = <ConsoleTab>{};

  void _land(Set<String> permissions) {
    if (_tab != null) return;
    final landing = consoleLandingFor(permissions);
    final tab = switch (landing) {
      LandOnTab(:final tab) => tab,
      LandOnScreen(:final tab) => tab,
    };
    _tab = tab;
    _landingTab = tab;
    _visited.add(tab);
    if (landing case LandOnScreen(:final route)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) context.push(route);
      });
    }
  }

  Widget _body(ConsoleTab tab) => switch (tab) {
    ConsoleTab.home => const ConsoleHomePage(),
    ConsoleTab.orders => const AdminOrdersPage(),
    ConsoleTab.deliveries => const AdminDeliveriesPage(),
    ConsoleTab.products => const AdminCatalogPage(),
    ConsoleTab.more => const ConsoleMorePage(),
  };

  @override
  Widget build(BuildContext context) {
    final permissions = ref.watch(myPermissionsProvider);
    return permissions.when(
      loading: () => const Scaffold(
        body: Center(child: CircularProgressIndicator(color: MmColors.primary)),
      ),
      error: (_, _) => Scaffold(
        appBar: AppBar(title: const Text('Administration')),
        body: MmEmptyState(
          icon: Icons.wifi_off_rounded,
          title: 'Impossible de charger vos droits',
          message: 'Vérifiez la connexion, puis réessayez.',
          actionLabel: 'Réessayer',
          onAction: () => ref.invalidate(myPermissionsProvider),
        ),
      ),
      data: (perms) {
        final tabs = visibleConsoleTabs(perms);
        if (tabs.length == 1 && consoleMenuFor(perms).isEmpty) {
          return Scaffold(
            appBar: AppBar(title: const Text('Administration')),
            body: const MmEmptyState(
              icon: Icons.lock_outline,
              title: 'Aucun rôle d\'administration',
              message: 'Demandez à un administrateur de vous attribuer un rôle.',
            ),
          );
        }
        _land(perms);
        if (!tabs.contains(_tab)) _tab = tabs.first;
        final current = _tab!;
        _visited.add(current);
        return PopScope(
          canPop: current == _landingTab,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) setState(() => _tab = _landingTab);
          },
          child: Scaffold(
            body: Stack(
              children: [
                for (final t in tabs)
                  if (_visited.contains(t))
                    Offstage(
                      offstage: t != current,
                      child: TickerMode(
                        enabled: t == current,
                        // Navigateur propre à l'onglet : pas de flèche de retour sur un onglet, les écrans ouverts
                        // depuis l'onglet passent par le routeur principal.
                        child: Navigator(
                          key: ValueKey('console-${t.name}'),
                          onGenerateRoute: (_) => MaterialPageRoute<void>(builder: (_) => _body(t)),
                        ),
                      ),
                    ),
              ],
            ),
            // Une barre demande au moins deux onglets : un compte limité au menu « Plus » n'en a pas.
            bottomNavigationBar: tabs.length < 2
                ? null
                : MmBottomNav(
                    items: [for (final t in tabs) _withBadge(_navItem(t), _badgeFor(t))],
                    selectedIndex: tabs.indexOf(current),
                    onSelected: (i) => setState(() => _tab = tabs[i]),
                  ),
          ),
        );
      },
    );
  }

  /// Pastilles : commandes à confirmer, livraisons (les siennes, sinon sans livreur), captures (menu Plus).
  int _badgeFor(ConsoleTab t) {
    final o = ref.watch(consoleOverviewProvider).value;
    if (o == null) return 0;
    return switch (t) {
      ConsoleTab.orders => o.count('to_confirm') ?? 0,
      ConsoleTab.deliveries => o.count('my_deliveries') ?? o.count('unassigned') ?? 0,
      ConsoleTab.more => o.count('proofs') ?? 0,
      _ => 0,
    };
  }

  static MmNavItem _withBadge(MmNavItem i, int badge) =>
      (icon: i.icon, selected: i.selected, label: i.label, badge: badge);

  MmNavItem _navItem(ConsoleTab t) => switch (t) {
    ConsoleTab.home => (icon: Icons.home_outlined, selected: Icons.home_rounded, label: t.label, badge: 0),
    ConsoleTab.orders => (icon: Icons.inventory_2_outlined, selected: Icons.inventory_2, label: t.label, badge: 0),
    ConsoleTab.deliveries => (
      icon: Icons.local_shipping_outlined,
      selected: Icons.local_shipping,
      label: t.label,
      badge: 0,
    ),
    ConsoleTab.products => (icon: Icons.shopping_bag_outlined, selected: Icons.shopping_bag, label: t.label, badge: 0),
    ConsoleTab.more => (icon: Icons.menu_rounded, selected: Icons.menu_open_rounded, label: t.label, badge: 0),
  };
}

/// Icône et sens de chaque tuile du menu « Plus » (lot C2, planche Repères du lot C1) : vert = argent et terminé,
/// ambre = en attente, bleu = information, rouge = problème, gris = neutre. Une notion, une icône.
const _menuIcons = <String, (IconData, MmTone)>{
  '/admin/tableau-de-bord': (Icons.bar_chart_rounded, MmTone.info),
  '/admin/depenses': (Icons.receipt_outlined, MmTone.mute),
  '/admin/captures': (MmIcons.proofs, MmTone.wait),
  '/admin/paiements': (MmIcons.cashedPlatform, MmTone.ok),
  '/admin/retours': (Icons.assignment_return_outlined, MmTone.wait),
  '/admin/clients': (Icons.people_outline, MmTone.info),
  '/admin/vendeurs': (MmIcons.shops, MmTone.ok),
  '/admin/retraits': (MmIcons.forSellers, MmTone.wait),
  '/admin/signalements': (Icons.outlined_flag, MmTone.bad),
  '/admin/badges': (Icons.verified_outlined, MmTone.wait),
  '/admin/avis': (Icons.star_outline_rounded, MmTone.wait),
  '/admin/marques': (Icons.sell_outlined, MmTone.mute),
  consoleStockRoute: (MmIcons.lowStock, MmTone.wait),
  '/admin/fournisseurs': (Icons.local_shipping_outlined, MmTone.mute),
  '/admin/guides-tailles': (Icons.straighten, MmTone.mute),
  '/admin/accueil-boutique': (Icons.visibility_outlined, MmTone.info),
  '/admin/promotions': (Icons.local_offer_outlined, MmTone.wait),
  '/admin/notifications': (Icons.notifications_none_rounded, MmTone.info),
  '/admin/faq': (Icons.help_outline, MmTone.info),
  '/admin/utilisateurs': (Icons.manage_accounts_outlined, MmTone.mute),
  '/admin/parametres': (Icons.settings_outlined, MmTone.mute),
  '/admin/textes-juridiques': (Icons.description_outlined, MmTone.mute),
  '/admin/journal': (Icons.manage_search, MmTone.mute),
  '/admin/donnees-test': (Icons.science_outlined, MmTone.mute),
};

/// Onglet « Plus » en tuiles (maquette ADM3-Plus) : en-tête sombre avec le rôle, modules groupés selon le rôle,
/// pastilles de compteurs, retour à la boutique.
class ConsoleMorePage extends ConsumerWidget {
  const ConsoleMorePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    final groups = consoleMenuFor(perms);
    final profile = ref.watch(profileProvider).value;
    final email = ref.watch(currentUserEmailProvider);
    final header = ref.watch(consoleHeaderProvider).value;
    final overview = ref.watch(consoleOverviewProvider).value;
    final profileName = [profile?.lastName, profile?.firstName].whereType<String>().join(' ').trim();
    final name = profileName.isNotEmpty ? profileName : (header?.name ?? '');
    final initials = name.isEmpty
        ? 'MM'
        : name.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).take(2).map((w) => w[0].toUpperCase()).join();
    final badges = <String, int?>{
      '/admin/captures': overview?.count('proofs'),
      '/admin/retours': header?.returnsOpen,
      '/admin/signalements': header?.reportsOpen,
      '/admin/badges': header?.badgesPending,
      '/admin/marques': header?.brandsPending,
      '/admin/retraits': header?.payoutsPending,
      consoleStockRoute: overview?.count('low_stock'),
    };
    return Scaffold(
      backgroundColor: MmColors.background,
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          // « Sans délai (tests) » : signalé en haut de la console tant qu'il est actif (29/12/2026).
          if (shopDisplay(ref).noReturnDelay)
            Container(
              key: const ValueKey('no-delay-alert'),
              color: const Color(0xFFFEF3C7),
              padding: EdgeInsets.fromLTRB(16, MediaQuery.paddingOf(context).top + 10, 16, 10),
              child: const Row(
                spacing: 10,
                children: [
                  Icon(Icons.warning_amber_rounded, color: Color(0xFF92400E)),
                  Expanded(
                    child: Text(
                      'Sans délai de retour (tests) : l’argent des vendeurs est disponible tout de suite et aucun retour n’est possible.',
                      style: TextStyle(color: Color(0xFF92400E), fontWeight: FontWeight.w600, fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),
          Container(
            color: mmConsoleDark,
            padding: EdgeInsets.fromLTRB(
              16,
              (shopDisplay(ref).noReturnDelay ? 0 : MediaQuery.paddingOf(context).top) + 16,
              16,
              18,
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 26,
                  backgroundColor: MmColors.primary,
                  child: Text(
                    initials,
                    style: const TextStyle(color: MmColors.onPrimary, fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name.isEmpty ? 'Équipe BurkiBuy' : name,
                        style: const TextStyle(
                          color: Colors.white,
                          fontFamily: MmFonts.heading,
                          fontWeight: FontWeight.w600,
                          fontSize: 16,
                        ),
                      ),
                      if (header != null && header.roles.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Wrap(
                            spacing: 4,
                            runSpacing: 4,
                            children: [
                              for (final r in header.roles)
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: MmColors.brandYellow,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    r,
                                    key: ValueKey('role-$r'),
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: MmColors.ink,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      if (email.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Text(email, style: const TextStyle(color: Color(0xFFD1D5DB), fontSize: 12)),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          for (final (title, modules) in groups) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
              child: Text(
                title.toUpperCase(),
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  letterSpacing: .6,
                  color: MmColors.inkMuted,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: LayoutBuilder(
                builder: (context, c) {
                  const gap = 8.0;
                  final w = (c.maxWidth - gap * 2) / 3;
                  return Wrap(
                    spacing: gap,
                    runSpacing: gap,
                    children: [
                      for (final m in modules)
                        SizedBox(
                          width: w,
                          child: _ModuleTile(module: m, badge: badges[m.route]),
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
          const SizedBox(height: 18),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Material(
              color: MmColors.tile,
              borderRadius: BorderRadius.circular(14),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  _Row(
                    key: const ValueKey('my-team-settings'),
                    icon: Icons.tune_rounded,
                    label: 'Mes réglages',
                    onTap: () => context.push(TeamSettingsPage.route),
                  ),
                  _Row(
                    icon: Icons.storefront_outlined,
                    label: 'Retour à la boutique',
                    onTap: () => context.go(Routes.home),
                  ),
                ],
              ),
            ),
          ),
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'Le menu n\'affiche que ce que votre rôle permet.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: MmColors.inkMuted),
            ),
          ),
        ],
      ),
    );
  }
}

/// Tuile du menu « Plus » : bulle d'icône colorée, libellé court, pastille de compteur.
class _ModuleTile extends StatelessWidget {
  const _ModuleTile({required this.module, this.badge});

  final AdminModule module;
  final int? badge;

  @override
  Widget build(BuildContext context) {
    final (icon, tone) = _menuIcons[module.route] ?? (Icons.apps, MmTone.mute);
    final label = consoleTileLabels[module.route] ?? module.label;
    return Tooltip(
      message: consoleMenuHints[module.route] ?? label,
      child: Material(
        color: MmColors.tile,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          key: ValueKey('menu-${module.route}'),
          borderRadius: BorderRadius.circular(14),
          onTap: () => context.push(module.route),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 14, 6, 12),
            child: Column(
              children: [
                Badge(
                  isLabelVisible: (badge ?? 0) > 0,
                  label: Text('${badge ?? 0}'),
                  backgroundColor: MmColors.brandYellow,
                  textColor: MmColors.ink,
                  child: MmToneIcon(icon, tone: tone, size: 48),
                ),
                const SizedBox(height: 8),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, height: 1.2),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({super.key, required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    minTileHeight: 56,
    contentPadding: const EdgeInsets.symmetric(horizontal: 12),
    leading: Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(color: MmColors.iconTint, borderRadius: BorderRadius.circular(10)),
      child: Icon(icon, size: 20, color: MmColors.ink),
    ),
    title: Text(label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
    trailing: const Icon(Icons.chevron_right, color: MmColors.inkMuted),
    onTap: onTap,
  );
}

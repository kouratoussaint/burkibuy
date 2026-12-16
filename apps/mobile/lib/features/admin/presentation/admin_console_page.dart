import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/features.dart';
import '../../../core/router/app_router.dart';
import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../../design_system/tokens.g.dart';
import '../../catalog/presentation/admin/admin_catalog_page.dart';
import '../data/console_repository.dart';
import 'console_home_page.dart';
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
        if (tabs.length == 1 && consoleMenuFor(perms, personalization: personalizationEnabled(ref)).isEmpty) {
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
    ConsoleTab.home => (icon: Icons.insights_outlined, selected: Icons.insights, label: t.label, badge: 0),
    ConsoleTab.orders => (icon: Icons.inventory_2_outlined, selected: Icons.inventory_2, label: t.label, badge: 0),
    ConsoleTab.deliveries => (
      icon: Icons.local_shipping_outlined,
      selected: Icons.local_shipping,
      label: t.label,
      badge: 0,
    ),
    ConsoleTab.products => (icon: Icons.checkroom_outlined, selected: Icons.checkroom, label: t.label, badge: 0),
    ConsoleTab.more => (icon: Icons.menu_rounded, selected: Icons.menu_open_rounded, label: t.label, badge: 0),
  };
}

const _menuIcons = <String, IconData>{
  '/admin/captures': Icons.receipt_long_outlined,
  '/admin/retours': Icons.assignment_return_outlined,
  '/admin/faq': Icons.help_outline,
  '/admin/tableau-de-bord': Icons.insights_outlined,
  '/admin/paiements': Icons.account_balance_wallet_outlined,
  '/admin/paiement-mobile': Icons.phone_android,
  '/admin/clients': Icons.people_outline,
  '/admin/avis': Icons.star_outline_rounded,
  '/admin/guides-tailles': Icons.straighten,
  '/admin/tarification': Icons.sell_outlined,
  '/admin/personnalisation': Icons.brush_outlined,
  '/admin/notifications': Icons.notifications_none_rounded,
  '/admin/accueil-boutique': Icons.view_carousel_outlined,
  '/admin/utilisateurs': Icons.manage_accounts_outlined,
  '/admin/parametres': Icons.settings_outlined,
  '/admin/donnees-test': Icons.science_outlined,
};

/// Onglet « Plus » (maquette ADM-M-Plus) : en-tête de l'équipe, modules groupés selon le rôle, retour à la
/// boutique.
class ConsoleMorePage extends ConsumerWidget {
  const ConsoleMorePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    final groups = consoleMenuFor(perms, personalization: personalizationEnabled(ref));
    final profile = ref.watch(profileProvider).value;
    final email = ref.watch(currentUserEmailProvider);
    final name = [profile?.firstName, profile?.lastName].whereType<String>().join(' ').trim();
    final initials = name.isEmpty
        ? 'MM'
        : name.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).take(2).map((w) => w[0].toUpperCase()).join();
    return Scaffold(
      backgroundColor: MmColors.background,
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          Container(
            color: MmColors.navDark,
            padding: EdgeInsets.fromLTRB(16, MediaQuery.paddingOf(context).top + 16, 16, 18),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 24,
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
                        name.isEmpty ? 'Équipe MON MOOD.' : name,
                        style: const TextStyle(
                          color: Colors.white,
                          fontFamily: MmFonts.heading,
                          fontWeight: FontWeight.w600,
                          fontSize: 16,
                        ),
                      ),
                      if (email.isNotEmpty) Text(email, style: const TextStyle(color: Color(0xFFD1D5DB), fontSize: 12)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          for (final (title, modules) in groups) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 6),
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
            _Group(children: [for (final m in modules) _ModuleRow(module: m)]),
          ],
          const SizedBox(height: 18),
          _Group(
            children: [
              _Row(
                icon: Icons.storefront_outlined,
                label: 'Retour à la boutique',
                onTap: () => context.go(Routes.home),
              ),
            ],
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

class _Group extends StatelessWidget {
  const _Group({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12),
    child: Material(
      color: MmColors.tile,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const Divider(height: 1, indent: 60, color: MmColors.border),
            children[i],
          ],
        ],
      ),
    ),
  );
}

class _ModuleRow extends StatelessWidget {
  const _ModuleRow({required this.module});

  final AdminModule module;

  @override
  Widget build(BuildContext context) => _Row(
    icon: _menuIcons[module.route] ?? Icons.chevron_right,
    label: module.label,
    hint: consoleMenuHints[module.route],
    onTap: () => context.push(module.route),
  );
}

class _Row extends StatelessWidget {
  const _Row({required this.icon, required this.label, required this.onTap, this.hint});

  final IconData icon;
  final String label;
  final String? hint;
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
    subtitle: hint == null ? null : Text(hint!, style: const TextStyle(fontSize: 12, color: MmColors.inkMuted)),
    trailing: const Icon(Icons.chevron_right, color: MmColors.inkMuted),
    onTap: onTap,
  );
}
